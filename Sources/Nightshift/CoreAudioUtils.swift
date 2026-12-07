import AppKit
import CoreAudio
import Darwin

struct CoreAudioError: LocalizedError {
    let what: String
    let status: OSStatus
    var errorDescription: String? { "\(what) failed (OSStatus \(status))" }
}

@inline(__always)
func caCheck(_ status: OSStatus, _ what: String) throws {
    if status != noErr { throw CoreAudioError(what: what, status: status) }
}

enum CA {
    static let system = AudioObjectID(kAudioObjectSystemObject)

    static func address(_ selector: AudioObjectPropertySelector,
                        scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    static func get<T>(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector,
                       scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal,
                       default value: T) throws -> T {
        var addr = address(selector, scope: scope)
        var result = value
        var size = UInt32(MemoryLayout<T>.size)
        let status = withUnsafeMutablePointer(to: &result) { ptr in
            AudioObjectGetPropertyData(object, &addr, 0, nil, &size, ptr)
        }
        try caCheck(status, "Reading property \(selector)")
        return result
    }

    static func string(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String? {
        var addr = address(selector)
        var ref: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        let status = withUnsafeMutablePointer(to: &ref) { ptr in
            AudioObjectGetPropertyData(object, &addr, 0, nil, &size, ptr)
        }
        guard status == noErr, let ref else { return nil }
        return ref.takeRetainedValue() as String
    }

    static func objectList(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) throws -> [AudioObjectID] {
        var addr = address(selector)
        var size: UInt32 = 0
        try caCheck(AudioObjectGetPropertyDataSize(object, &addr, 0, nil, &size), "Reading the list size")
        let count = Int(size) / MemoryLayout<AudioObjectID>.size
        if count == 0 { return [] }
        var ids = [AudioObjectID](repeating: 0, count: count)
        try caCheck(AudioObjectGetPropertyData(object, &addr, 0, nil, &size, &ids), "Reading the list")
        return ids
    }

    static func defaultOutputDeviceUID() throws -> String {
        let dev: AudioDeviceID = try get(system, kAudioHardwarePropertyDefaultOutputDevice, default: AudioDeviceID(0))
        guard dev != 0, let uid = string(dev, kAudioDevicePropertyDeviceUID) else {
            throw CoreAudioError(what: "Finding the default output device", status: -1)
        }
        return uid
    }
}

/// An app that can produce audio (possibly several processes, e.g. Chrome's audio comes from a helper process)
struct AudioSource: Identifiable, Hashable {
    let id: String
    let name: String
    let pid: pid_t
    var objectIDs: [AudioObjectID]
    var isPlaying: Bool

    var icon: NSImage? { NSRunningApplication(processIdentifier: pid)?.icon }
}

enum AudioSources {
    static func list() -> [AudioSource] {
        let objects = (try? CA.objectList(CA.system, kAudioHardwarePropertyProcessObjectList)) ?? []
        let myPID = getpid()
        var groups: [String: AudioSource] = [:]

        for obj in objects {
            guard let pid = try? CA.get(obj, kAudioProcessPropertyPID, default: pid_t(-1)),
                  pid > 0, pid != myPID else { continue }
            let bundle = CA.string(obj, kAudioProcessPropertyBundleID) ?? ""
            let running = ((try? CA.get(obj, kAudioProcessPropertyIsRunningOutput, default: UInt32(0))) ?? 0) != 0
            let owner = owningApp(pid: pid, bundleID: bundle)

            // Hide system processes that belong to no foreground app and aren't producing audio
            if owner == nil && !running { continue }

            let key = owner?.bundleIdentifier ?? (bundle.isEmpty ? "pid-\(pid)" : bundle)
            let name = owner?.localizedName ?? (bundle.isEmpty ? "PID \(pid)" : bundle)
            if var g = groups[key] {
                g.objectIDs.append(obj)
                g.isPlaying = g.isPlaying || running
                groups[key] = g
            } else {
                groups[key] = AudioSource(id: key, name: name, pid: owner?.processIdentifier ?? pid,
                                          objectIDs: [obj], isPlaying: running)
            }
        }
        return groups.values.sorted {
            if $0.isPlaying != $1.isPlaying { return $0.isPlaying }
            return $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }

    /// Find the foreground app that owns this audio process: check the process itself, then walk up its parents, then match by bundle id prefix
    static func owningApp(pid: pid_t, bundleID: String) -> NSRunningApplication? {
        var current: pid_t? = pid
        var depth = 0
        while let p = current, depth < 6 {
            if let app = NSRunningApplication(processIdentifier: p), app.activationPolicy == .regular {
                return app
            }
            current = parentPID(of: p)
            depth += 1
        }
        let apps = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }
        let lower = bundleID.lowercased()
        if !lower.isEmpty {
            let matches = apps.filter {
                guard let b = $0.bundleIdentifier?.lowercased() else { return false }
                return lower.hasPrefix(b)
            }
            if let best = matches.max(by: { ($0.bundleIdentifier?.count ?? 0) < ($1.bundleIdentifier?.count ?? 0) }) {
                return best
            }
        }
        // Safari's audio comes from separate WebKit processes
        if lower.hasPrefix("com.apple.webkit") {
            return apps.first { $0.bundleIdentifier == "com.apple.Safari" }
        }
        return nil
    }

    static func parentPID(of pid: pid_t) -> pid_t? {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        guard sysctl(&mib, 4, &info, &size, nil, 0) == 0, size > 0 else { return nil }
        let ppid = info.kp_eproc.e_ppid
        return ppid > 1 ? ppid : nil
    }
}

/// Tells the app when the system's set of audio processes or its default output device changes.
/// Callbacks arrive on the main queue.
final class SystemAudioWatcher {
    private var blocks: [(AudioObjectPropertyAddress, AudioObjectPropertyListenerBlock)] = []

    func start(onProcessesChanged: @escaping () -> Void, onOutputChanged: @escaping () -> Void) {
        stop()
        add(kAudioHardwarePropertyProcessObjectList, onProcessesChanged)
        add(kAudioHardwarePropertyDefaultOutputDevice, onOutputChanged)
    }

    private func add(_ selector: AudioObjectPropertySelector, _ handler: @escaping () -> Void) {
        var addr = CA.address(selector)
        let block: AudioObjectPropertyListenerBlock = { _, _ in handler() }
        if AudioObjectAddPropertyListenerBlock(CA.system, &addr, DispatchQueue.main, block) == noErr {
            blocks.append((addr, block))
        }
    }

    func stop() {
        for (address, block) in blocks {
            var addr = address
            AudioObjectRemovePropertyListenerBlock(CA.system, &addr, DispatchQueue.main, block)
        }
        blocks = []
    }

    deinit { stop() }
}
