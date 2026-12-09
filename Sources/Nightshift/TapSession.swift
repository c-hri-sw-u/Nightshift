import CoreAudio
import Foundation

/// Captures the given processes' audio with a Core Audio process tap (muting the original),
/// then combines the tap and the default output device into a private aggregate device.
/// One IOProc reads the tap and writes the processed audio, so there is a single clock and minimal latency.
final class TapSession {
    let engine: ScratchEngine
    let sampleRate: Double

    /// The processes currently mixed into the tap
    private(set) var processObjectIDs: [AudioObjectID]
    private let tapDescription: CATapDescription
    private var tapID = AudioObjectID(kAudioObjectUnknown)
    private var aggregateID = AudioObjectID(kAudioObjectUnknown)
    private var procID: AudioDeviceIOProcID?
    private var running = false

    /// The output device this session plays through
    let outputUID: String

    /// `reusing`: an engine from a previous session to keep (its buffer, hot cues and sample), if the sample rate still matches
    init(processObjectIDs: [AudioObjectID], bufferSeconds: Double = 240, reusing previous: ScratchEngine? = nil) throws {
        // 1. Create the tap: mix the target processes down to stereo and mute their original output while we read it
        let desc = CATapDescription(stereoMixdownOfProcesses: processObjectIDs)
        desc.uuid = UUID()
        desc.name = "Nightshift Tap"
        desc.isPrivate = true
        desc.muteBehavior = .mutedWhenTapped
        var tap = AudioObjectID(kAudioObjectUnknown)
        try caCheck(AudioHardwareCreateProcessTap(desc, &tap), "Creating the process tap")

        // 2. Aggregate device = default output device + tap
        var agg = AudioObjectID(kAudioObjectUnknown)
        var output = ""
        do {
            let outputUID = try CA.defaultOutputDeviceUID()
            output = outputUID
            let aggregateUID = "com.chriswu.nightshift.aggregate.\(UUID().uuidString)"
            let dict: [String: Any] = [
                kAudioAggregateDeviceNameKey: "Nightshift",
                kAudioAggregateDeviceUIDKey: aggregateUID,
                kAudioAggregateDeviceMainSubDeviceKey: outputUID,
                kAudioAggregateDeviceIsPrivateKey: true,
                kAudioAggregateDeviceIsStackedKey: false,
                kAudioAggregateDeviceTapAutoStartKey: true,
                kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: outputUID]],
                kAudioAggregateDeviceTapListKey: [[
                    kAudioSubTapDriftCompensationKey: true,
                    kAudioSubTapUIDKey: desc.uuid.uuidString,
                ]],
            ]
            try caCheck(AudioHardwareCreateAggregateDevice(dict as CFDictionary, &agg), "Creating the aggregate device")
        } catch {
            AudioHardwareDestroyProcessTap(tap)
            throw error
        }

        let rate = (try? CA.get(agg, kAudioDevicePropertyNominalSampleRate, default: Float64(0))) ?? 0
        tapID = tap
        tapDescription = desc
        self.processObjectIDs = processObjectIDs
        aggregateID = agg
        sampleRate = rate > 0 ? rate : 48_000
        outputUID = output
        if let previous, previous.sampleRate == sampleRate {
            engine = previous
        } else {
            engine = ScratchEngine(sampleRate: sampleRate, seconds: bufferSeconds)
        }
    }

    /// Frames per IO callback, and the output device's own delay after that, as reported once started
    private(set) var bufferFrames = 0
    private(set) var outputLatencyFrames = 0
    /// Roughly how long after a press the sound leaves the Mac: up to one buffer of waiting, one buffer of
    /// playing out, plus what the output device adds. Wireless headphones add much more that they don't report.
    var latencyMilliseconds: Double {
        Double(bufferFrames * 2 + outputLatencyFrames) / sampleRate * 1000
    }

    /// Ask for a small IO buffer: the default (usually 512 frames) is fine for listening but makes pads and
    /// scratching feel late. Best effort; the device keeps its own size if it refuses.
    private func shrinkBuffer() {
        func read<T>(_ selector: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope, into value: inout T) -> Bool {
            var address = AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
            var size = UInt32(MemoryLayout<T>.size)
            let id = aggregateID
            return withUnsafeMutableBytes(of: &value) { bytes in
                AudioObjectGetPropertyData(id, &address, 0, nil, &size, bytes.baseAddress!) == noErr
            }
        }
        var range = AudioValueRange(mMinimum: 0, mMaximum: 0)
        let hasRange = read(kAudioDevicePropertyBufferFrameSizeRange, kAudioObjectPropertyScopeGlobal, into: &range)
        for wanted: UInt32 in [128, 256] {
            if hasRange && (Double(wanted) < range.mMinimum || Double(wanted) > range.mMaximum) { continue }
            var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyBufferFrameSize,
                                                     mScope: kAudioObjectPropertyScopeGlobal,
                                                     mElement: kAudioObjectPropertyElementMain)
            var value = wanted
            if AudioObjectSetPropertyData(aggregateID, &address, 0, nil, UInt32(MemoryLayout<UInt32>.size), &value) == noErr { break }
        }
        var frames: UInt32 = 0
        if read(kAudioDevicePropertyBufferFrameSize, kAudioObjectPropertyScopeGlobal, into: &frames) { bufferFrames = Int(frames) }
        var latency: UInt32 = 0, safety: UInt32 = 0
        _ = read(kAudioDevicePropertyLatency, kAudioObjectPropertyScopeOutput, into: &latency)
        _ = read(kAudioDevicePropertySafetyOffset, kAudioObjectPropertyScopeOutput, into: &safety)
        outputLatencyFrames = Int(latency + safety)
    }

    func start() throws {
        guard !running else { return }
        shrinkBuffer()
        let engine = self.engine
        var proc: AudioDeviceIOProcID?
        // nil queue: call back directly on the HAL's real-time IO thread
        let status = AudioDeviceCreateIOProcIDWithBlock(&proc, aggregateID, nil) { _, inInput, _, outOutput, _ in
            let input = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: inInput))
            let output = UnsafeMutableAudioBufferListPointer(outOutput)
            engine.render(input: input, output: output)
        }
        try caCheck(status, "Creating the IOProc")
        procID = proc
        try caCheck(AudioDeviceStart(aggregateID, proc), "Starting audio")
        running = true
    }

    /// Change which processes the running tap captures, without recreating it: the ring buffer, the sample deck
    /// and everything else carry on. Used when the app starts playing through a new process (a new browser tab,
    /// a restarted audio helper).
    func updateProcesses(_ ids: [AudioObjectID]) throws {
        guard tapID != kAudioObjectUnknown, !ids.isEmpty, Set(ids) != Set(processObjectIDs) else { return }
        tapDescription.processes = ids
        var addr = CA.address(kAudioTapPropertyDescription)
        var ref = tapDescription
        let status = withUnsafeMutablePointer(to: &ref) { ptr in
            AudioObjectSetPropertyData(tapID, &addr, 0, nil, UInt32(MemoryLayout<CATapDescription>.size), ptr)
        }
        try caCheck(status, "Updating the tap's processes")
        processObjectIDs = ids
    }

    func stop() { teardown() }

    deinit { teardown() }

    private func teardown() {
        if aggregateID != kAudioObjectUnknown {
            if let procID {
                if running { AudioDeviceStop(aggregateID, procID) }
                AudioDeviceDestroyIOProcID(aggregateID, procID)
            }
            AudioHardwareDestroyAggregateDevice(aggregateID)
        }
        if tapID != kAudioObjectUnknown {
            AudioHardwareDestroyProcessTap(tapID)
        }
        procID = nil
        running = false
        aggregateID = AudioObjectID(kAudioObjectUnknown)
        tapID = AudioObjectID(kAudioObjectUnknown)
    }
}
