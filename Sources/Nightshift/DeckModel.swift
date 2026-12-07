import AppKit
import Combine
import Foundation

@MainActor
final class DeckModel: ObservableObject {
    @Published var sources: [AudioSource] = []
    @Published var activeSourceID: String?
    @Published var activeName = ""
    @Published var status = "Pick an app that is playing music"

    // Controls
    @Published var crossfader: Double = 1 { didSet { engine?.crossfader = Float(crossfader) } }
    @Published var scratchCurve = true { didSet { engine?.scratchCurve = scratchCurve } }
    @Published var filter: Double = 0 { didSet { engine?.filter = Float(filter) } }
    @Published var echoMix: Double = 0 { didSet { engine?.echoMix = Float(echoMix) } }
    @Published var echoFeedback: Double = 0.45 { didSet { engine?.echoFeedback = Float(echoFeedback) } }
    @Published var echoTimeMs: Double = 375 { didSet { engine?.echoTime = echoTimeMs / 1000 } }
    /// Milliseconds of audio per point of finger travel on the trackpad
    @Published var sensitivity: Double = 3.0
    @Published var reverseDirection = false

    // State (refreshed at 20 Hz)
    @Published var lag: Double = 0
    @Published var buffered: Double = 0
    @Published var following = true
    @Published var motorOn = true
    @Published var touching = false
    @Published var hasCue = false
    @Published var peak: Float = 0

    private(set) var engine: ScratchEngine?
    private var session: TapSession?
    private var timer: Timer?

    var isRunning: Bool { session != nil }

    func refreshSources() {
        sources = AudioSources.list()
    }

    func start(_ source: AudioSource) {
        stop()
        do {
            let s = try TapSession(processObjectIDs: source.objectIDs)
            let e = s.engine
            e.crossfader = Float(crossfader)
            e.scratchCurve = scratchCurve
            e.filter = Float(filter)
            e.echoMix = Float(echoMix)
            e.echoFeedback = Float(echoFeedback)
            e.echoTime = echoTimeMs / 1000
            try s.start()
            session = s
            engine = e
            activeSourceID = source.id
            activeName = source.name
            motorOn = true
            status = "Capturing \(source.name) (\(Int(s.sampleRate)) Hz). No sound? See the permission steps in the README."
            timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 20, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.poll() }
            }
        } catch {
            status = "Failed to start: \(error.localizedDescription)"
            session = nil
            engine = nil
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        session?.stop()
        session = nil
        engine = nil
        activeSourceID = nil
        activeName = ""
        touching = false
        if status.hasPrefix("Capturing") { status = "Stopped. The app's own sound is restored." }
    }

    private func poll() {
        guard let e = engine else { return }
        lag = e.lagSeconds
        buffered = e.bufferedSeconds
        following = e.following
        hasCue = e.cuePosition >= 0
        peak = e.peak
    }

    /// Platter position in frames, used to draw the rotation
    var platterFrames: Double {
        guard let e = engine else { return 0 }
        return e.following ? Double(e.writeIndex) : e.playhead
    }
    var sampleRate: Double { engine?.sampleRate ?? 48_000 }

    // MARK: Gestures
    func setTouch(_ on: Bool) {
        guard on != touching else { return }
        touching = on
        engine?.touching = on
    }

    /// points: distance the finger moved "forward", in points
    func scratch(points: Double) {
        guard let e = engine else { return }
        let dir = reverseDirection ? -1.0 : 1.0
        e.gestureAccum += dir * points * sensitivity / 1000 * e.sampleRate
    }

    func backToLive() { engine?.liveRequests += 1; if !(engine?.motorOn ?? true) { toggleMotor() } }
    func setCue() { engine?.cueSetRequests += 1 }
    func jumpToCue() { engine?.cueJumpRequests += 1 }
    func cut(_ held: Bool) { engine?.cutHeld = held }
    func toggleMotor() {
        motorOn.toggle()
        engine?.motorOn = motorOn
    }
}
