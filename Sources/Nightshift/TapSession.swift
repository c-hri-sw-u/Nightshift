import CoreAudio
import Foundation

/// Captures the given processes' audio with a Core Audio process tap (muting the original),
/// then combines the tap and the default output device into a private aggregate device.
/// One IOProc reads the tap and writes the processed audio, so there is a single clock and minimal latency.
final class TapSession {
    let engine: ScratchEngine
    let sampleRate: Double

    private var tapID = AudioObjectID(kAudioObjectUnknown)
    private var aggregateID = AudioObjectID(kAudioObjectUnknown)
    private var procID: AudioDeviceIOProcID?
    private var running = false

    init(processObjectIDs: [AudioObjectID], bufferSeconds: Double = 60) throws {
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
        do {
            let outputUID = try CA.defaultOutputDeviceUID()
            let aggregateUID = "local.nightshift.aggregate.\(UUID().uuidString)"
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
        aggregateID = agg
        sampleRate = rate > 0 ? rate : 48_000
        engine = ScratchEngine(sampleRate: sampleRate, seconds: bufferSeconds)
    }

    func start() throws {
        guard !running else { return }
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
