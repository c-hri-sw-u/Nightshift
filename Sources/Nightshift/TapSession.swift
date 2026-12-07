import CoreAudio
import Foundation

/// 用 Core Audio process tap 抓取指定进程的声音（并把原声静音），
/// 再把 tap 和默认输出设备拼成一个私有聚合设备。
/// 在同一个 IOProc 里读入 tap 的声音、写出处理后的声音，所以只有一个时钟、延迟最低。
final class TapSession {
    let engine: ScratchEngine
    let sampleRate: Double

    private var tapID = AudioObjectID(kAudioObjectUnknown)
    private var aggregateID = AudioObjectID(kAudioObjectUnknown)
    private var procID: AudioDeviceIOProcID?
    private var running = false

    init(processObjectIDs: [AudioObjectID], bufferSeconds: Double = 60) throws {
        // 1. 创建 tap：把目标进程混成立体声，并在我们读取时把它原来的输出静音
        let desc = CATapDescription(stereoMixdownOfProcesses: processObjectIDs)
        desc.uuid = UUID()
        desc.name = "Nightshift Tap"
        desc.isPrivate = true
        desc.muteBehavior = .mutedWhenTapped
        var tap = AudioObjectID(kAudioObjectUnknown)
        try caCheck(AudioHardwareCreateProcessTap(desc, &tap), "创建 process tap")

        // 2. 聚合设备 = 默认输出设备 + tap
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
            try caCheck(AudioHardwareCreateAggregateDevice(dict as CFDictionary, &agg), "创建聚合设备")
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
        // queue 传 nil：直接在 HAL 的实时 IO 线程上回调
        let status = AudioDeviceCreateIOProcIDWithBlock(&proc, aggregateID, nil) { _, inInput, _, outOutput, _ in
            let input = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: inInput))
            let output = UnsafeMutableAudioBufferListPointer(outOutput)
            engine.render(input: input, output: output)
        }
        try caCheck(status, "创建 IOProc")
        procID = proc
        try caCheck(AudioDeviceStart(aggregateID, proc), "启动音频")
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
