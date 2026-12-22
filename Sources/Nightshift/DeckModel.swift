import Accelerate
import AppKit
import Combine
import CoreAudio
import Foundation

enum DeckID: Int {
    case a = 0, b = 1
}

/// What the UI shows for one deck (polled from the engine at 20 Hz)
struct DeckStatus: Equatable {
    var following = false
    var motorRunning = false
    var spinning = false
    var hasContent = false
    var sourcePaused = false   // Deck A: the captured app is paused
    var lag: Double = 0        // Deck A: seconds behind live
    var position: Double = 0   // Deck B: seconds into the sample
    var length: Double = 0     // Deck B: sample length in seconds
    var peak: Float = 0
    /// Deck A: hot cues that are set. Deck B: slots that hold a clip.
    var cues = [Bool](repeating: false, count: Deck.cueCount)
    var playhead: Double = 0   // Absolute frame, for decks reading the buffer
    var loadedSlot = 0         // Deck B: 0 = the built-in sample, 1…4 = that pad's clip
}

@MainActor
final class DeckModel: ObservableObject {
    @Published var sources: [AudioSource] = []
    @Published var activeSourceID: String?
    @Published var activeName = ""
    @Published var activeIcon: NSImage?
    /// Album artwork of the track the captured player is on, when it can be had (Spotify, Apple Music)
    @Published private(set) var artwork: NSImage?
    /// The artwork that was showing when Deck B's sample was grabbed
    @Published private(set) var sampleArtwork: NSImage?
    /// "Title — Artist" of the player's current track, and of the track Deck B's clip came from
    @Published private(set) var title: String?
    @Published private(set) var sampleTitle: String?
    /// A song as far as the player told us: its cover and "Title — Artist"
    struct Song { var art: NSImage?; var title: String? }
    @Published var status = "Pick an app that is playing music"
    @Published private(set) var isRunning = false

    // Mixer
    @Published var crossfader: Double = 0.5 { didSet { engine?.crossfader = Float(crossfader) } }
    /// Where a held cut key has put the crossfader, if one is held
    @Published private(set) var crossfaderOverride: Double?
    @Published var scratchCurve = true { didSet { engine?.scratchCurve = scratchCurve } }
    @Published var echoMix: Double = 0 { didSet { engine?.echoMix = Float(echoMix) } }
    @Published var echoFeedback: Double = 0.45 { didSet { engine?.echoFeedback = Float(echoFeedback) } }
    @Published var echoTimeMs: Double = 375 { didSet { pushEchoTime() } }
    /// MIX with a known tempo: the echo's TIME knob picks a fraction of a beat instead of milliseconds
    static let echoBeats: [(Double, String)] = [(0.125, "⅛"), (0.25, "¼"), (0.5, "½"), (0.75, "¾"), (1, "1"), (2, "2")]
    @Published private(set) var echoBeatLabel: String?
    /// The tempo the echo follows: that of the playing deck's song, at its pitch
    private var echoBPM: Double?
    @Published var gainA: Double = 1 { didSet { pushGain(0) } }
    @Published var gainB: Double = 1 { didSet { pushGain(1) } }
    /// Where a held volume key (W / S for A, ↑ / ↓ for B) has put a deck's fader; the slider stays where it is
    @Published private(set) var gainOverride: [Double?] = [nil, nil]
    private var gainKeys: [[(code: UInt16, direction: Int, level: Double)]] = [[], []]
    private var lastGainPress: [(direction: Int, time: Double)?] = [nil, nil]
    /// The volume keys' steps: unity is 1, the top 1.5
    static let gainLevels: [Double] = [0, 0.25, 0.5, 0.75, 1, 1.25, 1.5]

    private func pushGain(_ k: Int) {
        let g = gainOverride[k] ?? (k == 0 ? gainA : gainB)
        if k == 0 { engine?.a.gain = Float(g) } else { engine?.b.gain = Float(g) }
    }

    static func gainStep(from rest: Double, direction: Int) -> Double {
        direction > 0 ? gainLevels.first { $0 > rest + 0.01 } ?? 1.5 : gainLevels.last { $0 < rest - 0.01 } ?? 0
    }

    /// W / S (Deck A) and ↑ / ↓ (Deck B), like the crossfader keys: held, the fader takes one step that way and
    /// comes back on release; pressed again quickly, all the way (silent, or the top); both held, unity.
    /// With Shift: move the fader itself one step.
    private func gainKey(code: UInt16, down: Bool, shift: Bool, isRepeat: Bool) {
        let k = code == 13 || code == 1 ? 0 : 1
        let direction = code == 13 || code == 126 ? 1 : -1
        if down {
            guard !isRepeat else { return }
            if shift {
                let next = Self.gainStep(from: k == 0 ? gainA : gainB, direction: direction)
                if k == 0 { gainA = next } else { gainB = next }
                return
            }
            let now = ProcessInfo.processInfo.systemUptime
            let again = lastGainPress[k].map { $0.direction == direction && now - $0.time < 0.25 } ?? false
            lastGainPress[k] = (direction, now)
            let rest = k == 0 ? gainA : gainB
            let level = again ? (direction > 0 ? 1.5 : 0) : Self.gainStep(from: rest, direction: direction)
            gainKeys[k].removeAll { $0.code == code }
            gainKeys[k].append((code, direction, level))
        } else {
            gainKeys[k].removeAll { $0.code == code }
        }
        let both = gainKeys[k].contains { $0.direction < 0 } && gainKeys[k].contains { $0.direction > 0 }
        gainOverride[k] = both ? 1 : gainKeys[k].last?.level
        pushGain(k)
    }
    @Published var filterA: Double = 0 { didSet { engine?.a.filter = Float(filterA) } }
    @Published var filterB: Double = 0 { didSet { engine?.b.filter = Float(filterB) } }
    // Three-band EQ per deck: -1 (cut) … 0 (flat) … +1 (+6 dB)
    @Published var eqLowA: Double = 0 { didSet { engine?.a.eqLow = Float(eqLowA) } }
    @Published var eqMidA: Double = 0 { didSet { engine?.a.eqMid = Float(eqMidA) } }
    @Published var eqHighA: Double = 0 { didSet { engine?.a.eqHigh = Float(eqHighA) } }
    @Published var eqLowB: Double = 0 { didSet { engine?.b.eqLow = Float(eqLowB) } }
    @Published var eqMidB: Double = 0 { didSet { engine?.b.eqMid = Float(eqMidB) } }
    @Published var eqHighB: Double = 0 { didSet { engine?.b.eqHigh = Float(eqHighB) } }

    // Kill keys, in the order low, mid, high
    @Published var killA = [false, false, false] { didSet { pushKills() } }
    @Published var killB = [false, false, false] { didSet { pushKills() } }
    // Slip, and Reverse while its key is held
    @Published var slipA = false { didSet { engine?.a.slip = slipA } }
    @Published var slipB = false { didSet { engine?.b.slip = slipB } }
    @Published private(set) var reverseA = false
    @Published private(set) var reverseB = false

    // MIX: both decks play from the buffer, behind the player, so one song can be mixed into the next
    /// MIX is where the app starts: the decks take turns playing songs from the buffer
    @Published var mixMode = true { didSet { pushMix() } }
    /// MIX: when a song ends without a mix, the deck waiting at the next one starts by itself. Off, a deck at
    /// the end of its song just stops, like a real turntable. Kept between launches.
    @Published var autoHandoff = UserDefaults.standard.object(forKey: "autoHandoff") as? Bool ?? true {
        didSet { UserDefaults.standard.set(autoHandoff, forKey: "autoHandoff") }
    }
    /// The console's metal, chosen in the settings
    @Published var theme = Theme(rawValue: UserDefaults.standard.string(forKey: "theme") ?? "") ?? .black
    func choose(_ theme: Theme) {
        self.theme = theme
        UserDefaults.standard.set(theme.rawValue, forKey: "theme")
    }
    /// MIX: while Deck A waits for the delay, a drum beat at the song's tempo builds up to the moment it starts.
    /// Kept between launches.
    @Published var warmUpBeat = UserDefaults.standard.object(forKey: "warmUpBeat") as? Bool ?? true {
        didSet { UserDefaults.standard.set(warmUpBeat, forKey: "warmUpBeat"); engine?.warmUpSounds = warmUpBeat }
    }
    private var grooveArmed = false
    /// The opening the warm-up beat was last matched to: where it starts, and how much of it had been heard
    private var grooveMatched: (start: Double, frames: Double)?
    /// Opens the settings window at a page (? opens the shortcuts). The app sets it
    var openSettings: (SettingsPage) -> Void = { _ in }
    /// Fills a menu with what the menu bar icon's has, for the dots at the top right. The app sets it
    var fillMenu: (NSMenu) -> Void = { _ in }
    /// The part of the deck a tip is about: it stays lit while the rest dims
    @Published var hint: Hint?
    /// A source was chosen by hand. The app puts a word about the audio permission before the very first one
    lazy var pick: (AudioSource) -> Void = { [weak self] in self?.start($0) }
    /// Starts the tips again. The app sets it
    var showTips: () -> Void = {}
    /// Sound has come in from the captured app, so macOS lets us hear it
    var hearsSource: Bool { (engine?.a.writeIndex ?? 0) > 4_800 }
    /// Pitch in percent, -8 … +8 (applies in MIX)
    @Published var pitchA: Double = 0 { didSet { pushMix(); flashPitch(0); if !syncing { syncLock[0] = false } } }
    @Published var pitchB: Double = 0 { didSet { pushMix(); flashPitch(1); if !syncing { syncLock[1] = false } } }
    /// MIX: SYNC holds this deck's tempo to the other deck's until the pitch is turned by hand
    @Published private(set) var syncLock = [false, false]
    private var syncing = false
    /// How far back Deck A goes when MIX starts
    static let mixLagSeconds: Double = 60
    /// What the MIX readouts show (refreshed with the deck status)
    struct MixInfo: Equatable {
        var delay: Double = 0                    // Seconds the deck you hear is behind the player
        var building: Double?                    // Seconds still to be heard before the whole delay is there
        var remaining: [Double?] = [nil, nil]    // Per deck: seconds to the end of its song, when known
        var progress: [Double?] = [nil, nil]     // Per deck: how far through its song, 0…1, when both ends are known
        var nextReady = [false, false]           // Per deck: parked at the start of the next song
        var empty = [false, true]                // Per deck: no song (nothing has arrived for it yet)
        var bpm: [Double?] = [nil, nil]          // Per deck: its song's tempo at the deck's pitch, once analysed
        var bpmSure = [false, false]             // Per deck: the beat stood out clearly enough to trust it
        var showPitch = [false, false]           // Per deck: the pitch is being changed; show it instead of the BPM
        var loopReady = [false, false]           // Per deck: its song has a beat grid to loop on
        var looping = [false, false]             // Per deck: a loop is on
        var loopBeat: [Double?] = [nil, nil]     // Per deck, while looping: how far through the loop, 0…1
        var syncReady = [false, false]           // Per deck: both songs' tempos are known, so SYNC can work
    }
    @Published private(set) var mix = MixInfo()
    /// Where songs change in Deck A's buffer (absolute frames), oldest first
    private var markers: [Double] = []
    /// The cover of the song that starts at each marker, and of the song before the first one
    private var markerArt: [Double: Song] = [:]
    private var baseArt: Song?
    private var previousSong = Song()
    /// MIX: each deck wears the cover of the song at its own position, not the player's current one
    @Published private(set) var mixArtwork: [NSImage?] = [nil, nil]
    @Published private(set) var mixTitles: [String?] = [nil, nil]
    /// MIX: the warm-up record on Deck B, while Deck A waits and until the drums have died away
    @Published private(set) var warmUp: WarmUpRecord?
    /// Deck B was wanted for its song during this wait, so the warm-up record doesn't come back
    private var warmUpTaken = false
    private var seenGapCount = 0
    /// MIX: which decks have a song (playing one, or parked at the start of one), where a deck was parked,
    /// and the deck that is ahead: the one playing, or the further on of two playing
    private var hasSong = [true, false]
    private var parkedAt: [Double?] = [nil, nil]
    /// MIX: where each deck's own song starts (−∞: the song before the first marker; nil: not known yet). A deck
    /// stops at the next marker after this, whatever it does in between (slip, scratch, pitch), and shows this song.
    private var songStart: [Double?] = [nil, nil]
    /// MIX: the song a deck had when it stopped at its end, so the next one after it is still known
    private var endedSong: [Double?] = [nil, nil]
    /// MIX: the tempo of each song in the buffer, by where it starts, with the ×2 / ÷2 chosen for it
    private struct SongTempo {
        var estimate: Tempo.Estimate
        var beatFrame: Double     // An absolute frame in Deck A's buffer where a beat falls
        var analysedFrames: Int   // How much of the song it was worked out from
        var factor = 1.0
    }
    private var tempos: [Double: SongTempo] = [:]
    private var analysing = false
    private var pitchShownUntil = [Date.distantPast, Date.distantPast]
    private var seenSongEnds = [0, 0]
    private var leader = 0
    private var seenHandoffs = [0, 0]
    private var glideTimer: Timer?

    // Sample deck
    @Published var grabSeconds: Double = 2
    @Published var loopB = true { didSet { engine?.b.loop = loopB } }
    /// Deck B's pads play the built-in drums instead of choosing clips
    @Published var drumMode = false { didSet { engine?.drumMode = drumMode; if !drumMode { setRoll(false) } } }
    /// DRUM: the pads' pitch in semitones (TUNE)
    @Published var drumTune: Double = 0 { didSet { engine?.drumTune = Float(drumTune) } }
    /// DRUM: BEAT plays kick, off-beat hats and claps on 2 and 4, on Deck A's beat
    @Published var beatOn = false { didSet { engine?.beatOn = beatOn } }
    /// DRUM: ROLL held, and how often it repeats the last pad, in sixteenths (4 = 1/4, 2 = 1/8, 1 = 1/16)
    @Published private(set) var rollHeld = false
    @Published var rollDivision = 2 { didSet { engine?.rollDivision = rollDivision } }
    static let rollDivisions: [(label: String, sixteenths: Int)] = [("1/4", 4), ("1/8", 2), ("1/16", 1)]
    /// DRUM: the one-bar LOOP: 0 off, 1 armed, 2 recording its first bar, 3 playing; and whether it has a pattern
    @Published private(set) var drumLoopState = 0
    @Published private(set) var drumLoopFilled = false
    /// SCRATCH: each deck's pitch in percent. Deck A only goes faster than live while behind it, to catch up:
    /// once it is back on live the pitch goes back to 0.
    @Published var scratchPitch: [Double] = [0, 0] { didSet { pushMix(); for k in 0..<2 where scratchPitch[k] != oldValue[k] { flashPitch(k) } } }
    private var seenPadHits = [Int](repeating: 0, count: Deck.cueCount)

    // Gesture feel
    /// Milliseconds of audio per point of finger travel on the trackpad
    @Published var sensitivity = UserDefaults.standard.object(forKey: "sensitivity") as? Double ?? 3.0 {
        didSet { UserDefaults.standard.set(sensitivity, forKey: "sensitivity") }
    }
    @Published var reverseDirection = UserDefaults.standard.bool(forKey: "reverseDirection") {
        didSet { UserDefaults.standard.set(reverseDirection, forKey: "reverseDirection") }
    }

    // State (refreshed at 20 Hz)
    @Published private(set) var a = DeckStatus()
    @Published private(set) var b = DeckStatus()
    @Published private(set) var masterPeak: Float = 0
    @Published private(set) var buffered: Double = 0
    /// The same, not rounded, for drawing the position arc smoothly against a deck's exact lag
    @Published private(set) var heldSeconds: Double = 0
    /// MIX: the bend held on each deck with − or +, in percent (0 when neither is held)
    @Published private(set) var bendPercent: [Double] = [0, 0]
    @Published private(set) var touchingA = false
    @Published private(set) var touchingB = false
    /// Deck B's pads that were just hit in drum mode, for a short flash
    @Published private(set) var drumFlash = [Bool](repeating: false, count: Deck.slotCount)
    static let drumNames = ["KICK", "SNR", "HAT", "CLAP"]
    /// The deck under the pointer; deck-specific keys (Space, B, M) act on it
    @Published var hoverDeck: DeckID = .b
    /// Keep the panel open when the pointer leaves
    @Published var pinned = false

    private(set) var engine: ScratchEngine?
    private var session: TapSession?
    private var timer: Timer?
    private var activePID: pid_t = 0
    private var pollCount = 0
    private var rejectedProcesses: Set<AudioObjectID> = []
    private let watcher = SystemAudioWatcher()
    private var followWork: DispatchWorkItem?
    /// The artwork that was showing when each of Deck B's clips was grabbed
    private var slotArtwork = [NSImage?](repeating: nil, count: Deck.slotCount + 2)
    private var grabArtwork: NSImage?
    private var slotTitle = [String?](repeating: nil, count: Deck.slotCount + 2)
    private var grabTitle: String?
    private var seenGrabCount = 0
    private var outputWork: DispatchWorkItem?
    private lazy var artworkProvider: ArtworkProvider = {
        let p = ArtworkProvider()
        p.onChange = { [weak self] image, title in
            guard let self else { return }
            self.previousSong = Song(art: self.artwork, title: self.title)
            self.artwork = image
            self.title = title
        }
        p.onTrackChange = { [weak self] in self?.trackChanged() }
        return p
    }()

    var isTouching: Bool { touchingA || touchingB }

    func status(_ id: DeckID) -> DeckStatus { id == .a ? a : b }
    func isTouching(_ id: DeckID) -> Bool { id == .a ? touchingA : touchingB }
    private func deck(_ id: DeckID) -> Deck? { id == .a ? engine?.a : engine?.b }

    func refreshSources() {
        sources = AudioSources.list()
    }

    func start(_ source: AudioSource) {
        stop()
        do {
            let s = try TapSession(processObjectIDs: source.objectIDs)
            apply(to: s.engine)
            try s.start()
            session = s
            engine = s.engine
            isRunning = true
            activeSourceID = source.id
            activeName = source.name
            activeIcon = source.icon
            activePID = source.pid
            rejectedProcesses = []
            status = "Capturing \(source.name) (\(Int(s.sampleRate)) Hz, \(s.bufferFrames)-frame buffer, about \(Int(s.latencyMilliseconds.rounded())) ms to the output). No sound? See the permission steps in the README."
            timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 20, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.poll() }
            }
            artworkProvider.start(bundleID: source.id)
            // React to new audio processes and output-device changes as they happen; a burst of them is handled once
            watcher.start(
                onProcessesChanged: { [weak self] in
                    MainActor.assumeIsolated {
                        guard let self else { return }
                        self.followWork?.cancel()
                        let work = DispatchWorkItem { MainActor.assumeIsolated { self.followSourceProcesses() } }
                        self.followWork = work
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: work)
                    }
                },
                onOutputChanged: { [weak self] in
                    MainActor.assumeIsolated {
                        guard let self else { return }
                        self.outputWork?.cancel()
                        let work = DispatchWorkItem { MainActor.assumeIsolated { self.followOutputDevice() } }
                        self.outputWork = work
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: work)
                    }
                })
        } catch {
            status = "Failed to start: \(error.localizedDescription)"
            session = nil
            engine = nil
            isRunning = false
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        watcher.stop()
        followWork?.cancel()
        outputWork?.cancel()
        session?.stop()
        session = nil
        engine = nil
        isRunning = false
        activeSourceID = nil
        activeName = ""
        activeIcon = nil
        artworkProvider.stop()
        artwork = nil
        sampleArtwork = nil
        title = nil
        sampleTitle = nil
        slotArtwork = [NSImage?](repeating: nil, count: Deck.slotCount + 2)
        slotTitle = [String?](repeating: nil, count: Deck.slotCount + 2)
        seenGrabCount = 0
        touchingA = false
        touchingB = false
        reverseA = false
        reverseB = false
        reverseKeyDeck = nil
        cutKeys = []
        markers = []
        markerArt = [:]
        baseArt = nil
        previousSong = Song()
        mixArtwork = [nil, nil]
        mixTitles = [nil, nil]
        warmUp = nil
        seenGapCount = 0
        mix = MixInfo()
        crossfaderOverride = nil
        a = DeckStatus()
        b = DeckStatus()
        masterPeak = 0
        buffered = 0
        heldSeconds = 0
        if status.hasPrefix("Capturing") { status = "Stopped. The app's own sound is restored." }
    }

    /// Push every UI-held parameter into a freshly created engine
    private func apply(to e: ScratchEngine) {
        e.crossfader = Float(crossfader)
        e.scratchCurve = scratchCurve
        e.echoMix = Float(echoMix)
        e.echoFeedback = Float(echoFeedback)
        e.echoTime = echoTimeMs / 1000
        echoBPM = nil
        e.a.gain = Float(gainOverride[0] ?? gainA)
        e.b.gain = Float(gainOverride[1] ?? gainB)
        e.a.filter = Float(filterA)
        e.b.filter = Float(filterB)
        e.a.eqLow = Float(eqLowA); e.a.eqMid = Float(eqMidA); e.a.eqHigh = Float(eqHighA)
        e.b.eqLow = Float(eqLowB); e.b.eqMid = Float(eqMidB); e.b.eqHigh = Float(eqHighB)
        e.b.loop = loopB
        e.drumMode = drumMode
        e.mixLagSeconds = Self.mixLagSeconds
        e.mixMode = mixMode
        e.a.pitch = (mixMode ? pitchA : scratchPitch[0]) / 100
        e.b.pitch = (mixMode ? pitchB : scratchPitch[1]) / 100
        e.drumTune = Float(drumTune)
        e.warmUpSounds = warmUpBeat
        e.beatOn = beatOn
        e.rollDivision = rollDivision
        resetMix(e)
        waveDone = 0
        wavePeaks = []
        e.a.slip = slipA
        e.b.slip = slipB
        push(killA, to: e.a)
        push(killB, to: e.b)
    }

    /// MIX starts over: Deck A has the song that is playing, Deck B waits for the next one
    private func resetMix(_ e: ScratchEngine?) {
        hasSong = [true, false]
        warmUp = nil
        warmUpTaken = false
        parkedAt = [nil, nil]
        songStart = [nil, nil]
        endedSong = [nil, nil]
        leader = 0
        seenSongEnds = [e?.a.songEnds ?? 0, e?.b.songEnds ?? 0]
        seenHandoffs = [e?.a.handoffs ?? 0, e?.b.handoffs ?? 0]
    }

    /// Move the crossfader over to `target` in about 0.4 s, for a hand-off that happens with it on the old deck's side
    private func glideCrossfader(to target: Double) {
        glideTimer?.invalidate()
        let start = crossfader, began = Date()
        glideTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 60, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self else { timer.invalidate(); return }
                let t = min(1, Date().timeIntervalSince(began) / 0.4)
                self.crossfader = start + (target - start) * t
                if t >= 1 { timer.invalidate(); self.glideTimer = nil }
            }
        }
    }

    private func pushMix() {
        if mixMode != (engine?.mixMode ?? false) || engine == nil { resetMix(engine) }
        guard let e = engine else { return }
        let switched = e.mixMode != mixMode
        e.mixMode = mixMode
        e.a.pitch = (mixMode ? pitchA : scratchPitch[0]) / 100
        e.b.pitch = (mixMode ? pitchB : scratchPitch[1]) / 100
        if switched {
            e.a.bend = 0; e.b.bend = 0
            if bendPercent != [0, 0] { bendPercent = [0, 0] }
        }
        if !mixMode {
            e.a.stopAt = .infinity; e.b.stopAt = .infinity
            e.a.handoff = false; e.b.handoff = false
            e.a.loopOn = false; e.b.loopOn = false
            syncLock = [false, false]
        }
    }

    private func push(_ kills: [Bool], to d: Deck) {
        d.killLow = kills[0]; d.killMid = kills[1]; d.killHigh = kills[2]
    }

    private func pushKills() {
        guard let e = engine else { return }
        push(killA, to: e.a)
        push(killB, to: e.b)
    }

    private func poll() {
        guard let e = engine else { return }
        updateWave(e)
        // Once a second: if the captured app has quit, there is nothing left to capture
        pollCount += 1
        if pollCount % 20 == 0, activePID > 0, activeSourceID != "preview",
           NSRunningApplication(processIdentifier: activePID)?.isTerminated ?? true {
            let name = activeName
            stop()
            status = "\(name) quit, so capturing stopped. Pick a source to start again."
            return
        }
        if pollCount % 40 == 0 { followSourceProcesses() }
        let na = snapshot(e.a), nb = snapshot(e.b)
        if na != a { a = na }
        if nb != b { b = nb }
        // A grab has landed: the clip keeps the cover that was showing. The record wears the loaded clip's cover.
        if e.grabCount != seenGrabCount {
            seenGrabCount = e.grabCount
            slotArtwork[nb.loadedSlot] = grabArtwork
            slotTitle[nb.loadedSlot] = grabTitle
        }
        let cover = nb.loadedSlot > 0 && nb.loadedSlot <= Deck.slotCount && !mixMode ? slotArtwork[nb.loadedSlot] : nil
        followGaps(e)
        refreshMix(e)
        if cover !== sampleArtwork { sampleArtwork = cover }
        let source = nb.loadedSlot == Deck.drumSlot ? "Drum" : (nb.loadedSlot > 0 ? slotTitle[nb.loadedSlot] : nil)
        if source != sampleTitle { sampleTitle = source }
        if e.peak != masterPeak { masterPeak = e.peak }
        for k in 0..<Deck.cueCount where e.padHits[k] != seenPadHits[k] {
            seenPadHits[k] = e.padHits[k]
            if drumMode && !mixMode { flashDrum(k) }
        }
        if e.loopState != drumLoopState { drumLoopState = e.loopState }
        let filled = (0..<16).contains { e.loopPattern[$0] != 0 }
        if filled != drumLoopFilled { drumLoopFilled = filled }
        if e.a.bufferedSeconds != heldSeconds { heldSeconds = e.a.bufferedSeconds }
        let buf = e.a.bufferedSeconds.rounded()
        if buf != buffered { buffered = buf }
    }

    /// The process objects that belong to the captured app right now
    private func currentSourceProcesses() -> [AudioObjectID]? {
        guard let id = activeSourceID else { return nil }
        let ids = AudioSources.list().first(where: { $0.id == id })?.objectIDs ?? []
        return ids.isEmpty ? nil : ids
    }

    /// If the captured app is now playing through different processes (a new browser tab, a restarted audio
    /// helper), point the running tap at them. Called when the system's process list changes, and every two
    /// seconds as a fallback. Normally nothing is rebuilt, so the buffer and sample stay.
    private func followSourceProcesses() {
        guard let session, let current = currentSourceProcesses() else { return }
        let wanted = Set(current)
        guard wanted != Set(session.processObjectIDs), wanted != rejectedProcesses else { return }
        do {
            try session.updateProcesses(current)
            status = "Following \(activeName) to its new audio process."
        } catch {
            // The tap would not take the new list: build a new one around the same engine. Don't retry this set.
            rejectedProcesses = wanted
            rebuildSession()
        }
    }

    /// Headphones plugged in, AirPods connected: move to the new default output device
    private func followOutputDevice() {
        guard let session, let uid = try? CA.defaultOutputDeviceUID(), uid != session.outputUID else { return }
        rebuildSession()
    }

    /// Replace the tap and output device but keep the engine, so Deck A's history, the hot cues and Deck B's
    /// sample survive. The engine is only replaced if the new device runs at a different sample rate.
    private func rebuildSession() {
        guard let old = session else { return }
        let ids = currentSourceProcesses() ?? old.processObjectIDs
        let oldEngine = old.engine
        let name = activeName
        old.stop()
        do {
            let s = try TapSession(processObjectIDs: ids, reusing: oldEngine)
            if s.engine !== oldEngine { apply(to: s.engine) }
            try s.start()
            session = s
            engine = s.engine
            status = s.engine === oldEngine
                ? "Reconnected to \(name)."
                : "Reconnected to \(name) at \(Int(s.sampleRate)) Hz. The buffer and sample were reset for the new sample rate."
        } catch {
            stop()
            status = "Lost \(name): \(error.localizedDescription) Pick it again to recapture."
        }
    }

    private func snapshot(_ d: Deck) -> DeckStatus {
        var s = DeckStatus()
        s.following = d.following
        s.playhead = d.playhead
        s.motorRunning = d.motorRunning
        s.spinning = d.spinning
        s.hasContent = d.hasContent
        s.sourcePaused = d.sourcePaused
        s.lag = (d.lagSeconds * 100).rounded() / 100
        s.position = (d.positionSeconds * 100).rounded() / 100
        s.length = (d.lengthSeconds * 100).rounded() / 100
        s.peak = d.peak
        if d.readsRing {
            for c in 0..<Deck.cueCount { s.cues[c] = d.cuePosition[c] >= 0 }
        } else {
            for c in 0..<Deck.slotCount { s.cues[c] = d.slotLength[c + 1] >= 16 }
            s.loadedSlot = d.loadedSlot
        }
        return s
    }

    /// Frames the record has turned through, for drawing the rotation
    func rotationFrames(_ id: DeckID) -> Double { deck(id)?.rotationFrames ?? 0 }
    /// Turns of a record so far, at 33⅓ rpm: 1.8 s each
    func turns(_ id: DeckID) -> Double { rotationFrames(id) / (sampleRate * 1.8) }

    /// Whether something is being done to a deck's sound that shows on its cover
    func hasEffect(_ id: DeckID) -> Bool {
        isRunning && (isTouching(id) || status(id).spinning || abs(id == .a ? filterA : filterB) >= CoverEffects.detent
            || (echoMix > 0 && Double(status(id).peak) > CoverEffects.silence))
    }

    /// What the moving mosaics on its cover are drawn from
    func effectScene(_ id: DeckID) -> CoverEffects.Scene {
        guard let e = engine, let d = deck(id) else { return .init() }
        return .init(turned: turns(id), speed: d.velocity, touching: isTouching(id), spinning: d.spinning, peak: Double(d.peak),
                     filter: Double(d.filter), beat: d.filter == 0 ? nil : beatPhase(id),
                     echoMix: echoMix, echoFeedback: echoFeedback, echoTime: e.echoTime)
    }

    // MARK: Waveforms
    /// The loudness of everything in Deck A's buffer, one peak per 1/150 s, kept up to date off the audio thread
    /// as audio arrives; the mixer draws both decks' waveforms from it
    static let waveBinsPerSecond = 150.0
    private(set) var wavePeaks: [Float] = []
    private(set) var waveBinFrames = 320
    private var waveDone: Int64 = 0

    private func updateWave(_ e: ScratchEngine) {
        let binFrames = max(1, Int(e.sampleRate / Self.waveBinsPerSecond))
        let bins = e.a.capacity / binFrames
        if wavePeaks.count != bins || waveBinFrames != binFrames {
            wavePeaks = [Float](repeating: 0, count: bins)
            waveBinFrames = binFrames
            waveDone = 0
        }
        let written = e.a.writeIndex
        var from = max(waveDone, written - Int64(bins * binFrames) + Int64(binFrames))
        from -= from % Int64(binFrames)
        let whole = (written - from) / Int64(binFrames)
        guard whole > 0 else { return }
        let audio = e.heardMono(from: from, count: Int(whole) * binFrames)
        audio.withUnsafeBufferPointer { p in
            for b in 0..<Int(whole) {
                var peak: Float = 0
                vDSP_maxmgv(p.baseAddress! + b * binFrames, 1, &peak, vDSP_Length(binFrames))
                wavePeaks[Int((from / Int64(binFrames) + Int64(b)) % Int64(bins))] = peak
            }
        }
        waveDone = from + whole * Int64(binFrames)
    }

    /// What the mixer needs to draw one deck's waveform right now
    struct WaveLane {
        var position: Double         // Buffer frame under the playhead
        var speed: Double            // Frames per frame of time: 1 + pitch (so tempo-matched decks scroll alike)
        var oldest: Double, newest: Double
        var hasSong: Bool
        var grid: (origin: Double, period: Double)?
        var loop: (start: Double, length: Double)?
        /// Deck B playing a clip or the drums: what its channel has put out lately, with "now" under the playhead
        var history = false
    }

    func waveLane(_ id: DeckID) -> WaveLane? {
        guard let e = engine, let d = deck(id) else { return nil }
        if !d.readsRing && id == .b {
            let now = Double(e.historyCount * e.historyBinFrames)
            return WaveLane(position: now, speed: 1,
                            oldest: max(0, now - Double((ScratchEngine.historyBins - 1) * e.historyBinFrames)), newest: now,
                            hasSong: true, grid: nil, loop: nil, history: true)
        }
        let k = id.rawValue
        let pitch = (mixMode ? (k == 0 ? pitchA : pitchB) : scratchPitch[k]) + bendPercent[k]
        let written = Double(e.a.writeIndex)
        return WaveLane(position: position(d), speed: 1 + pitch / 100,
                        oldest: max(0, written - Double(e.a.capacity) + Double(waveBinFrames)), newest: written,
                        hasSong: !mixMode || hasSong[k], grid: beatGrid(k),
                        loop: d.loopOn ? (d.loopStart, d.loopLength) : nil)
    }
    var sampleRate: Double { engine?.sampleRate ?? 48_000 }

    /// The peaks a lane is drawn from, and the frames in each
    func wavePeaks(for lane: WaveLane) -> (peaks: [Float], bin: Double) {
        guard lane.history, let e = engine else { return (wavePeaks, Double(waveBinFrames)) }
        return (Array(UnsafeBufferPointer(start: e.history, count: ScratchEngine.historyBins)), Double(e.historyBinFrames))
    }

    /// The loudest peak within 15 seconds either side of a lane's playhead: the waveform is drawn relative to it, so
    /// a player turned down (its own volume comes before the tap) still draws a full-height waveform, as DJ software does
    func waveReference(_ lane: WaveLane) -> Float {
        // Deck B's clips and drums: drawn on the same scale as Deck A's song, so its fader shows
        if lane.history { return waveLane(.a).map { waveReference($0) } ?? 1 }
        guard !wavePeaks.isEmpty else { return 1 }
        let bin = Double(waveBinFrames), reach = 15 * sampleRate
        let lo = max(lane.oldest, lane.position - reach), hi = min(lane.newest, lane.position + reach)
        guard hi > lo else { return 1 }
        var top: Float = 0
        var b = Int(lo / bin)
        let last = Int(hi / bin)
        while b <= last { top = max(top, wavePeaks[b % wavePeaks.count]); b += 1 }
        return max(top, 0.01)   // Below this it is near silence: leave it small rather than blow up the noise
    }

    // MARK: Gestures
    func setTouch(_ id: DeckID, _ on: Bool) {
        if id == .a {
            guard on != touchingA else { return }
            touchingA = on
        } else {
            guard on != touchingB else { return }
            touchingB = on
        }
        deck(id)?.touching = on
        if id == .b && on { takeDeckB() }
    }

    /// points: distance the finger moved "forward", in points
    func scratch(_ id: DeckID, points: Double) {
        guard let e = engine, let d = deck(id) else { return }
        let dir = reverseDirection ? -1.0 : 1.0
        d.gestureAccum += dir * points * sensitivity / 1000 * e.sampleRate
    }

    // MARK: Transport
    func toggleMotor(_ id: DeckID) {
        guard let d = deck(id) else { return }
        // In MIX a deck without a song has nothing to play until the next song has arrived
        if mixMode && mix.empty[id.rawValue] && !d.motorRunning { return }
        d.motorOn = !d.motorRunning
        d.motorEpoch += 1
    }

    func backToLive() {
        guard let d = engine?.a else { return }
        d.liveRequests += 1
        if !d.motorRunning {
            d.motorOn = true
            d.motorEpoch += 1
        }
    }

    func backspin(_ id: DeckID) {
        deck(id)?.backspinRequests += 1
        if id == .b { takeDeckB() }
    }

    /// MIX: Deck B's song is wanted, so the warm-up record comes off at once. Without a song the deck keeps it
    private func takeDeckB() {
        guard mixMode, hasSong[1] else { return }
        warmUpTaken = true
        warmUp = nil
    }

    private func refreshWarmUp(_ e: ScratchEngine) {
        let waiting = e.mixBuilding > 0 && !e.a.motorRunning
        if !waiting && warmUp == nil { warmUpTaken = false }
        if e.b.motorRunning { warmUpTaken = true }
        let scene = WarmUpRecord.Scene(waiting: waiting && warmUpBeat,
                                       onTime: warmUpBeat && e.a.motorRunning && !e.a.following && e.a.lagSeconds > e.mixLagSeconds - 0.2,
                                       tailing: warmUpBeat && e.grooveTailing, taken: warmUpTaken)
        let next = WarmUpRecord.next(warmUp, scene, at: Date())
        if next != warmUp { warmUp = next }
    }

    func cut(_ id: DeckID, _ held: Bool) { deck(id)?.cutHeld = held }

    func isSlipOn(_ id: DeckID) -> Bool { id == .a ? slipA : slipB }
    func toggleSlip(_ id: DeckID) {
        if id == .a { slipA.toggle() } else { slipB.toggle() }
    }

    func isReversing(_ id: DeckID) -> Bool { id == .a ? reverseA : reverseB }
    /// Held = the record plays backward. With Slip on this is Censor: letting go drops back in where the record would have been.
    func setReverse(_ id: DeckID, _ held: Bool) {
        guard let d = deck(id) else { return }
        if id == .a { reverseA = held } else { reverseB = held }
        d.reverse = held
    }

    /// A pad. Deck A: set the hot cue if it is empty, jump to it otherwise. Deck B: load that pad's clip, or
    /// grab into the pad if it is empty; in drum mode, hit its drum. `clear` empties it.
    func cue(_ id: DeckID, _ index: Int, clear: Bool) {
        guard let e = engine, let d = deck(id), (0..<Deck.cueCount).contains(index) else { return }
        if id == .b && mixMode {
            // In MIX Deck B's pads are hot cues, as on Deck A
        } else if id == .b && drumMode {
            if clear { return }   // Nothing to clear on a drum
        } else if id == .b && !clear {
            // An empty pad grabs
            e.grabSeconds = grabSeconds
            grabArtwork = artwork
            grabTitle = title
        }
        if clear { d.cueClear[index] += 1 } else { d.cueTrigger[index] += 1 }
        if id == .b { takeDeckB() }
    }

    private func flashDrum(_ k: Int) {
        drumFlash[k] = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.09) { [weak self] in
            MainActor.assumeIsolated { self?.drumFlash[k] = false }
        }
    }

    /// DRUM, LOOP: arm (recording starts at the next bar), stop, or play the pattern again; `clear` forgets it
    func drumLoop(clear: Bool) {
        guard let e = engine else { return }
        if clear { e.loopClears += 1 } else { e.loopRequests += 1 }
    }

    /// DRUM, ROLL: while held, the last pad repeats on the beat
    func setRoll(_ on: Bool) {
        if rollHeld != on { rollHeld = on }
        engine?.rollHeld = on
    }

    /// Copy the last `grabSeconds` heard on Deck A onto Deck B
    func grab() {
        guard let e = engine else { return }
        e.grabSeconds = grabSeconds
        e.grabRequests += 1
        grabArtwork = artwork
        grabTitle = title
    }

    // MARK: MIX

    /// While the pitch is being turned, the readout shows it for a moment instead of the BPM
    private func flashPitch(_ k: Int) {
        pitchShownUntil[k] = Date().addingTimeInterval(1.2)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.25) { [weak self] in
            MainActor.assumeIsolated { if let e = self?.engine { self?.refreshMix(e) } }
        }
        if !syncing, let e = engine { refreshMix(e) }
    }

    /// Click on the BPM: the song's tempo doubled, then halved, then as detected (for a half- or double-time read)
    func cycleTempoFactor(_ id: DeckID) {
        guard let start = songStart[id.rawValue], var t = tempos[start] else { return }
        t.factor = t.factor == 1 ? 2 : (t.factor == 2 ? 0.5 : 1)
        tempos[start] = t
        if let e = engine { refreshMix(e) }
    }

    /// Work out the tempo of each deck's song from what is in the buffer, in the background: as soon as 10 s of
    /// it are there, then again as more arrives, up to its first 90 s
    private func analyseTempos(_ e: ScratchEngine) {
        guard !analysing else { return }
        let sr = e.sampleRate
        let written = Double(e.a.writeIndex), oldest = max(0, written - Double(e.a.capacity) + sr)
        for k in 0..<2 where hasSong[k] {
            guard let start = songStart[k] else { continue }
            let from = max(start, oldest)
            let end = markers.first(where: { $0 > start }) ?? written
            let length = min(end, written, from + 90 * sr) - from
            guard length >= 6 * sr else { continue }
            // A first read as soon as 6 s are in, then again every 4 s of new audio up to 30 s, every 8 s after
            let step = (tempos[start]?.analysedFrames ?? 0) < Int(30 * sr) ? 4 * sr : 8 * sr
            if let done = tempos[start], Double(done.analysedFrames) >= length - step || done.analysedFrames >= Int(85 * sr) { continue }
            let audio = e.heardMono(from: Int64(from), count: Int(length))
            analysing = true
            DispatchQueue.global(qos: .utility).async { [weak self] in
                let estimate = Tempo.estimate(audio, sampleRate: sr)
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        guard let self else { return }
                        self.analysing = false
                        guard let estimate else { return }
                        let factor = self.tempos[start]?.factor ?? 1
                        self.tempos[start] = SongTempo(estimate: estimate, beatFrame: from + estimate.firstBeat * sr,
                                                       analysedFrames: audio.count, factor: factor)
                        if let e = self.engine { self.refreshMix(e) }
                    }
                }
            }
            return   // One at a time
        }
    }

    /// Loop length per deck, in beats (½, 1, 2, 4 or 8)
    @Published private(set) var loopBeats: [Double] = [4, 4]
    static let loopSizes: [Double] = [0.5, 1, 2, 4, 8]

    /// The beat grid of a deck's song, when it is known well enough to loop on: a beat's frame and frames per beat
    private func beatGrid(_ k: Int) -> (origin: Double, period: Double)? {
        guard mixMode || k == 0, let e = engine, hasSong[k], let start = songStart[k], let t = tempos[start], t.estimate.confident else { return nil }
        return (t.beatFrame, e.sampleRate * 60 / (t.estimate.bpm * t.factor))
    }

    /// LOOP (O): loop the current length from the nearest beat; again to let go. The song then carries on from
    /// the loop, so the time spent looping is added to the delay; with SLIP on it drops back to where it would have been.
    func toggleLoop(_ id: DeckID) {
        guard let d = deck(id) else { return }
        if d.loopOn { d.loopOn = false; if let e = engine { refreshMix(e) }; return }
        guard let grid = beatGrid(id.rawValue) else { return }
        let length = loopBeats[id.rawValue] * grid.period
        let step = min(1, loopBeats[id.rawValue]) * grid.period   // Half-beat loops start on half beats
        var start = grid.origin + ((position(d) - grid.origin) / step).rounded() * step
        // Never across the end of the deck's song
        if d.stopAt.isFinite && start + length > d.stopAt {
            start = grid.origin + ((d.stopAt - length - grid.origin) / step).rounded(.down) * step
        }
        d.loopStart = start
        d.loopLength = length
        d.loopOn = true
        if let e = engine { refreshMix(e) }
    }

    /// [ and ], or scrolling on LOOP: half or double the loop length (it keeps its start while it is on)
    func changeLoop(_ id: DeckID, by steps: Int) {
        let sizes = Self.loopSizes
        let i = sizes.firstIndex(of: loopBeats[id.rawValue]) ?? 3
        let j = min(sizes.count - 1, max(0, i + steps))
        guard j != i else { return }
        loopBeats[id.rawValue] = sizes[j]
        if let d = deck(id), d.loopOn, let grid = beatGrid(id.rawValue) {
            var length = sizes[j] * grid.period
            if d.stopAt.isFinite { length = min(length, d.stopAt - d.loopStart) }
            d.loopLength = length
        }
        if let e = engine { refreshMix(e) }
    }

    /// The pitch (percent) that brings a song of `own` BPM to `target` BPM, taking the reading that needs the least
    /// change among the target, half and double it (a half-time read of the other song). Nil if beyond ±8%.
    nonisolated static func syncPitch(own: Double, target: Double) -> Double? {
        guard own > 0, target > 0 else { return nil }
        let best = [target, target / 2, target * 2].min { abs(log($0 / own)) < abs(log($1 / own)) }!
        let pitch = (best / own - 1) * 100
        return abs(pitch) <= 8.0001 ? min(8, max(-8, pitch)) : nil
    }

    /// SYNC (Y): this deck's tempo to the other deck's, held there until the pitch is turned by hand; if both are
    /// playing, this deck also moves (by less than half a beat) so its beats fall with the other deck's
    func sync(_ id: DeckID) {
        let k = id.rawValue, o = 1 - k
        if syncLock[k] { syncLock[k] = false; if let e = engine { refreshMix(e) }; return }
        guard let mine = beatGrid(k), let theirs = beatGrid(o), let own = songBPM(k), let other = songBPM(o) else { return }
        let target = other * (1 + ((o == 0 ? pitchA : pitchB)) / 100)
        guard let pitch = Self.syncPitch(own: own, target: target) else {
            status = String(format: "Too far apart to sync: %.1f and %.1f BPM need more than ±8%%", own, target)
            return
        }
        setPitchFromSync(k, pitch)
        syncLock[k] = true
        if let e = engine, let d = deck(id), let other = deck(o == 0 ? .a : .b), d.motorRunning, other.motorRunning {
            let phase = { (pos: Double, g: (origin: Double, period: Double)) -> Double in
                let x = (pos - g.origin) / g.period
                return x - x.rounded(.down)
            }
            var shift = phase(position(other), theirs) - phase(position(d), mine)
            if shift >= 0.5 { shift -= 1 }
            if shift < -0.5 { shift += 1 }
            if abs(shift) > 0.01 {
                d.seekTarget = position(d) + shift * mine.period
                d.seekRequests += 1
            }
            refreshMix(e)
        } else if let e = engine { refreshMix(e) }
    }

    /// While Deck A waits for the delay and its song's beat is known: move its waiting spot onto a beat, and have
    /// the engine play the warm-up beat up to the moment it starts there
    private func armWarmUp(_ e: ScratchEngine) {
        let waiting = e.mixBuilding > 0 && !e.a.motorRunning
        guard waiting, warmUpBeat, let grid = beatGrid(0) else {
            if e.grooveOn && !(e.grooveTailing && warmUpBeat) { e.grooveOn = false }   // Its tail under the song ends by itself
            if !waiting { grooveArmed = false; grooveMatched = nil }
            return
        }
        let at = e.a.playhead
        let beat = grid.origin + ((at - grid.origin) / grid.period - 0.001).rounded(.up) * grid.period
        if abs(beat - at) > 2 {
            e.a.seekTarget = beat
            e.a.seekRequests += 1
        }
        e.grooveBeat = grid.period
        e.grooveDrop = beat + e.mixLagSeconds * e.sampleRate
        if !grooveArmed { e.grooveFrom = Double(e.a.writeIndex); grooveArmed = true }
        matchWarmUp(e, start: beat, beat: grid.period)
        e.grooveOn = true
    }

    /// Set the warm-up beat's level from the song's opening (the first 8 bars Deck A will play, as much of them
    /// as has been heard): about 4 dB under how loud it sounds, so the song comes in as a lift, whether it opens
    /// quietly or partway into a loud stretch. If the
    /// opening has a strong low end (its own kick or bass), the beat's kick leaves at the drop instead of
    /// carrying on under it. Measured again as more of the opening comes in, at most twice a second.
    private func matchWarmUp(_ e: ScratchEngine, start: Double, beat: Double) {
        let end = min(Double(e.a.writeIndex), start + 32 * beat)
        let frames = end - start
        guard frames >= 4 * beat else { return }   // Not a bar yet: keep the level it has
        if let m = grooveMatched, abs(m.start - start) < 2, m.frames >= frames || pollCount % 10 != 0 { return }
        grooveMatched = (start, frames)
        guard let opening = Self.openingLoudness(e.heardMono(from: Int64(start), count: Int(frames)), sampleRate: e.sampleRate) else { return }
        let drums = e.grooveBarLoudness(beat: beat)
        guard drums > 0 else { return }
        e.grooveLevel = min(Self.grooveMax, max(0.03, Self.grooveUnder * opening.loudness / drums))
        e.grooveKickTail = opening.lowShare < Self.ownLowEnd
    }

    /// Above this share of its loudness below ~120 Hz, a song's opening has a low end of its own
    nonisolated static let ownLowEnd: Float = 0.4

    /// The RMS of some audio, and how much of it is below ~120 Hz (0…1)
    /// The warm-up beat sounds this much quieter than the song's opening (−4 dB), and plays at most this loud
    nonisolated static let grooveUnder: Float = 0.63
    nonisolated static let grooveMax: Float = 2

    /// How loud some audio sounds (see `Loudness`), and how much of its plain RMS is below ~120 Hz (0…1)
    nonisolated static func openingLoudness(_ x: [Float], sampleRate: Double) -> (loudness: Float, lowShare: Float)? {
        guard !x.isEmpty else { return nil }
        let k = Float(1 - exp(-2 * Double.pi * 120 / sampleRate))
        var all: Float = 0, low: Float = 0, y1: Float = 0, y2: Float = 0
        for v in x {
            y1 += k * (v - y1); y2 += k * (y1 - y2)   // Two one-pole low-passes
            all += v * v; low += y2 * y2
        }
        guard all > 0 else { return nil }
        return (Loudness.rms(x, sampleRate: sampleRate), sqrt(low / all))
    }

    /// The beat grid of a deck's song (for the self-tests)
    func beatGridForTests(_ k: Int) -> (origin: Double, period: Double)? { beatGrid(k) }

    /// Where in its beat a deck is, 0…1
    func beatPhase(_ id: DeckID) -> Double? {
        guard let g = beatGrid(id.rawValue), let d = deck(id) else { return nil }
        let x = (position(d) - g.origin) / g.period
        return x - x.rounded(.down)
    }

    private func songBPM(_ k: Int) -> Double? {
        guard let start = songStart[k], let t = tempos[start], t.estimate.confident else { return nil }
        return t.estimate.bpm * t.factor
    }

    private func setPitchFromSync(_ k: Int, _ pitch: Double) {
        let rounded = (pitch * 100).rounded() / 100
        syncing = true
        if k == 0 { if pitchA != rounded { pitchA = rounded } } else if pitchB != rounded { pitchB = rounded }
        syncing = false
    }

    /// Echo TIME as a fraction of a beat while the playing song's tempo is known, otherwise milliseconds
    private func pushEchoTime() {
        guard let e = engine else { return }
        if let bpm = echoBPM {
            let i = min(Self.echoBeats.count - 1, max(0, Int((echoTimeMs - 60) / 940 * Double(Self.echoBeats.count))))
            e.echoTime = Self.echoBeats[i].0 * 60 / bpm
            if echoBeatLabel != Self.echoBeats[i].1 { echoBeatLabel = Self.echoBeats[i].1 }
        } else {
            e.echoTime = echoTimeMs / 1000
            if echoBeatLabel != nil { echoBeatLabel = nil }
        }
    }

    /// Hold − or + to run a deck a little slower or faster for a moment (0 = let go)
    func setBend(_ id: DeckID, _ direction: Int) {
        deck(id)?.bend = Double(direction) * 0.04
        if bendPercent[id.rawValue] != Double(direction) * 4 { bendPercent[id.rawValue] = Double(direction) * 4 }
        if direction == 0 { flashPitch(id.rawValue) } else if let e = engine { refreshMix(e) }
    }

    private func position(_ d: Deck) -> Double { d.following ? Double(d.writeIndex) : d.playhead }

    /// The deck that is not ahead, to the start of the next song after the one that is (N, or NEXT)
    func nextSong() {
        guard mixMode, let e = engine else { return }
        let decks = [e.a, e.b], idle = 1 - leader
        guard !decks[idle].motorRunning else { return }
        let from = songStart[leader] ?? endedSong[leader] ?? songStartAt(position(decks[leader]))
        guard let target = markers.first(where: { $0 > from }) else { return }
        park(decks[idle], idle, at: target)
        if idle == 1 { takeDeckB() }
    }

    private func park(_ d: Deck, _ index: Int, at marker: Double) {
        d.loopOn = false
        hasSong[index] = true
        parkedAt[index] = marker
        songStart[index] = marker
        d.seekTarget = marker - 0.02 * d.sampleRate
        d.seekRequests += 1
    }

    /// The player says the song changed. The poll is up to two seconds late, so the change is placed at the
    /// most recent gap in the sound if there was one, otherwise a second back.
    private func trackChanged() {
        guard let e = engine else { return }
        let now = Double(e.a.writeIndex)
        var at = now - e.sampleRate
        for k in stride(from: e.gapCount - 1, through: max(0, e.gapCount - ScratchEngine.gapSlots), by: -1) {
            let end = Double(e.gapEnd[k % ScratchEngine.gapSlots])
            if end <= now && end > now - 4 * e.sampleRate { at = end; break }
        }
        if markers.isEmpty && baseArt == nil { baseArt = previousSong }
        if addMarker(at, e) { markerArt[at] = Song(art: artwork, title: title) }
    }

    /// Without word from the player (browsers), a second or more of silence counts as a song change
    private func followGaps(_ e: ScratchEngine) {
        guard e.gapCount != seenGapCount else { return }
        let hasTrackInfo = activeSourceID.flatMap { ArtworkProvider.Player(bundleID: $0) } != nil
        for k in max(seenGapCount, e.gapCount - ScratchEngine.gapSlots)..<e.gapCount where !hasTrackInfo {
            if e.gapLength[k % ScratchEngine.gapSlots] >= Int(e.sampleRate) {
                addMarker(Double(e.gapEnd[k % ScratchEngine.gapSlots]), e)
            }
        }
        seenGapCount = e.gapCount
    }

    @discardableResult
    private func addMarker(_ at: Double, _ e: ScratchEngine) -> Bool {
        if markers.contains(where: { abs($0 - at) < 3 * e.sampleRate }) { return false }
        markers.append(at)
        markers.sort()
        return true
    }

    /// Where the song at a position in the buffer starts (−∞ before the first marker)
    private func songStartAt(_ position: Double) -> Double {
        markers.last(where: { $0 <= position + 0.1 * sampleRate }) ?? -.infinity
    }

    /// The song that starts at `start`, as far as it is known
    private func song(startingAt start: Double) -> Song? {
        if let first = markers.first, start >= first { return markerArt[start] }
        return markers.isEmpty ? (baseArt ?? Song(art: artwork, title: title)) : baseArt
    }

    /// The song playing at a position in the buffer, as far as it is known
    private func song(at position: Double) -> Song? {
        // A little tolerance: a parked deck waits just before the song's first sound
        guard let start = markers.last(where: { $0 <= position + 0.1 * sampleRate }) else {
            return markers.isEmpty ? (baseArt ?? Song(art: artwork, title: title)) : baseArt
        }
        return markerArt[start]
    }

    private func refreshMix(_ e: ScratchEngine) {
        let oldest = Double(e.a.writeIndex) - Double(e.a.capacity)
        // Songs that have left the buffer: the newest of them becomes the song before the first marker
        while let first = markers.first, first < oldest, markers.count > 1, markers[1] < oldest {
            markers.removeFirst()
            markerArt[first] = nil
        }
        if let first = markers.first, first < oldest {
            baseArt = markerArt[first] ?? baseArt
            markers.removeFirst()
            markerArt[first] = nil
        }
        guard mixMode else {
            refreshScratch(e)
            return
        }
        let sr = e.sampleRate
        let decks = [e.a, e.b]
        // A deck that stopped at the end of its song has none any more; a playing deck has one. A deck's song is
        // the one it was given (parked at), or the one where it started; one locked to live has the live one.
        for k in 0..<2 {
            if decks[k].songEnds != seenSongEnds[k] {
                seenSongEnds[k] = decks[k].songEnds
                hasSong[k] = false
                parkedAt[k] = nil
                endedSong[k] = songStart[k]
                songStart[k] = nil
                decks[k].loopOn = false
            }
            if decks[k].motorRunning { hasSong[k] = true; parkedAt[k] = nil }
            if hasSong[k] { endedSong[k] = nil }
            if hasSong[k] && (songStart[k] == nil || decks[k].following) { songStart[k] = songStartAt(position(decks[k])) }
            if !hasSong[k] { songStart[k] = nil }
        }
        // A deck that started by itself at the other's song end: it is PLAYing now, and the crossfader follows it
        for k in 0..<2 where decks[k].handoffs != seenHandoffs[k] {
            seenHandoffs[k] = decks[k].handoffs
            decks[k].motorOn = true
            let old = crossfader
            if k == 1 ? old < 0.5 : old > 0.5 { glideCrossfader(to: 1 - old) }
            if let start = songStart[k], let title = song(startingAt: start)?.title {
                status = "Deck \(k == 0 ? "A" : "B") took over: \(title)"
            }
        }
        // The deck ahead: the one playing, or the further on of two playing (A when neither plays)
        let playingIdx = (0..<2).filter { decks[$0].motorRunning && hasSong[$0] }
        if playingIdx.count == 1 { leader = playingIdx[0] }
        if playingIdx.count == 2 { leader = (songStart[0] ?? 0, position(decks[0])) >= (songStart[1] ?? 0, position(decks[1])) ? 0 : 1 }
        let idle = 1 - leader
        let leadSong = songStart[leader] ?? endedSong[leader] ?? songStartAt(position(decks[leader]))
        // The decks take turns, one song each: the other deck waits at the start of the song after the one ahead
        if !decks[idle].motorRunning {
            // Parked at the song the one ahead has (LIVE, or moved there), or an earlier one: not next any more
            if let at = parkedAt[idle], at <= leadSong {
                hasSong[idle] = false
                parkedAt[idle] = nil
                songStart[idle] = nil
            }
            // Stopped partway through a song before the one ahead's (stopped by hand after a mix): done with it
            if hasSong[idle], parkedAt[idle] == nil, let own = songStart[idle], own < leadSong {
                hasSong[idle] = false
                songStart[idle] = nil
            }
            if !hasSong[idle], let next = markers.first(where: { $0 > leadSong }) {
                park(decks[idle], idle, at: next)
            }
        }
        // Each deck stops at the end of its own song, so a song never plays on into the next one; if the other
        // deck is waiting at the next song, it starts that same moment (the hand-off)
        var ends: [Double?] = [nil, nil]
        for k in 0..<2 {
            let d = decks[k]
            if hasSong[k], let start = songStart[k] { ends[k] = markers.first(where: { $0 > start }) }
            let stop = ends[k] ?? .infinity
            if d.stopAt != stop { d.stopAt = stop }
            let ready = !d.motorRunning && parkedAt[k].map { abs(position(d) - $0) < 0.5 * sr } == true
            if d.handoff != (ready && autoHandoff) { d.handoff = ready && autoHandoff }
        }

        // Each deck shows its own song; one without a song shows nothing
        let songs = (0..<2).map { k in hasSong[k] ? songStart[k].flatMap { song(startingAt: $0) } : nil }
        let covers = songs.map { $0?.art }, titles = songs.map { $0?.title }
        if covers[0] !== mixArtwork[0] || covers[1] !== mixArtwork[1] { mixArtwork = covers }
        if titles != mixTitles { mixTitles = titles }
        var info = MixInfo()
        for (k, d) in decks.enumerated() {
            info.empty[k] = !hasSong[k]
            guard hasSong[k] else { continue }
            let at = position(d)
            if let end = ends[k] { info.remaining[k] = (max(0, end - at) / sr).rounded(.down) }
            if let end = ends[k], let start = songStart[k], start.isFinite, end > start {
                info.progress[k] = (at - start) / (end - start)
            }
            if let parked = parkedAt[k], !d.motorRunning, abs(at - parked) < 0.5 * sr { info.nextReady[k] = true }
            if let start = songStart[k], let t = tempos[start] {
                let pitch = (k == 0 ? pitchA : pitchB) + bendPercent[k]
                info.bpm[k] = t.estimate.bpm * t.factor * (1 + pitch / 100)
                info.bpmSure[k] = t.estimate.confident
            }
            info.showPitch[k] = bendPercent[k] != 0 || Date() < pitchShownUntil[k]
            info.loopReady[k] = beatGrid(k) != nil
            info.syncReady[k] = beatGrid(k) != nil && beatGrid(1 - k) != nil
            if d.loopOn {
                info.looping[k] = true
                if d.loopLength > 0 {
                    let x = (at - d.loopStart) / d.loopLength
                    info.loopBeat[k] = min(1, max(0, x))
                }
            }
        }
        // Tempos of songs no deck has and that have left the buffer are forgotten
        for key in tempos.keys where key.isFinite && !markers.contains(key) && !songStart.contains(key) { tempos[key] = nil }
        if pollCount % 20 == 0 { analyseTempos(e) }
        // The echo follows the tempo of the deck ahead, when it is known
        let lead = leader
        var follow: Double?
        if let start = songStart[lead], let t = tempos[start], t.estimate.confident, hasSong[lead] {
            follow = t.estimate.bpm * t.factor * (1 + ((lead == 0 ? pitchA : pitchB) + bendPercent[lead]) / 100)
        }
        if follow != echoBPM { echoBPM = follow; pushEchoTime() }
        armWarmUp(e)
        refreshWarmUp(e)
        // A locked deck follows the other deck's tempo; it lets go when either tempo is no longer known
        for k in 0..<2 where syncLock[k] {
            let o = 1 - k
            guard let own = songBPM(k), let other = songBPM(o),
                  let pitch = Self.syncPitch(own: own, target: other * (1 + (o == 0 ? pitchA : pitchB) / 100)) else {
                syncLock[k] = false
                continue
            }
            setPitchFromSync(k, pitch)
        }
        // The delay that counts is that of the deck you hear: the playing one closest to live
        let playing = decks.filter { $0.motorRunning && $0.readsRing }
        info.delay = ((playing.map(\.lagSeconds).min() ?? e.a.lagSeconds) * 10).rounded() / 10
        if e.mixBuilding > 0 { info.building = e.mixBuilding }   // Not rounded: the arc fills smoothly
        if info != mix { mix = info }
    }

    /// SCRATCH: Deck A's song is the one at its position, and its tempo is worked out as in MIX, for the BPM
    /// readout, the beat ticks and the drum machine. A deck pitched up to catch up drops back to 0 once on live.
    private func refreshScratch(_ e: ScratchEngine) {
        hasSong = [true, false]
        songStart = [songStartAt(position(e.a)), nil]
        if e.a.following && scratchPitch[0] > 0 && bendPercent[0] == 0 { scratchPitch[0] = 0 }
        var info = MixInfo()
        info.empty = [false, true]
        if let start = songStart[0], let t = tempos[start] {
            info.bpm[0] = t.estimate.bpm * t.factor * (1 + (scratchPitch[0] + bendPercent[0]) / 100)
            info.bpmSure[0] = t.estimate.confident
        }
        for k in 0..<2 { info.showPitch[k] = bendPercent[k] != 0 || Date() < pitchShownUntil[k] }
        for key in tempos.keys where key.isFinite && !markers.contains(key) && !songStart.contains(key) { tempos[key] = nil }
        if pollCount % 20 == 0 { analyseTempos(e) }
        if let grid = beatGrid(0) {
            if e.drumBeat != grid.period { e.drumBeat = grid.period }
            if e.drumOrigin != grid.origin { e.drumOrigin = grid.origin }
        } else if e.drumBeat != 0 {
            e.drumBeat = 0
        }
        if echoBPM != nil { echoBPM = nil; pushEchoTime() }
        if info != mix { mix = info }
    }

    // MARK: Keyboard
    private var cutKeyDeck: DeckID?
    private var reverseKeyDeck: DeckID?
    /// Cut keys that are down, oldest first, each with its direction and the crossfader position it asks for
    private var cutKeys: [(code: UInt16, direction: Int, position: Double)] = []
    private var lastCutPress: (direction: Int, time: TimeInterval)?

    /// Where a cut key takes the crossfader, counted in sound rather than distance. On the cut curve only the
    /// ends change anything, so one step is "just past the next cut-in": from the left end, right opens Deck B
    /// while Deck A keeps playing; from anywhere else, right goes to the right end and cuts Deck A.
    /// A quick second press goes straight to the end.
    nonisolated static func cutTarget(rest: Double, direction: Int, toEnd: Bool) -> Double {
        if direction > 0 { return !toEnd && rest < 0.1 ? 0.12 : 1 }
        return !toEnd && rest > 0.9 ? 0.88 : 0
    }

    /// Where Shift + a cut key moves the slider for good: one of the two ends or the middle
    nonisolated static func restStep(rest: Double, direction: Int) -> Double {
        if direction > 0 { return rest < 0.1 ? 0.5 : 1 }
        return rest > 0.9 ? 0.5 : 0
    }

    /// ← / A and → / D. Held: the crossfader takes one step that way and snaps back on release. Both held: the
    /// middle. Pressed again quickly: all the way to that end. With Shift: move the slider itself one step.
    private func cutKey(code: UInt16, down: Bool, shift: Bool, isRepeat: Bool) {
        let direction = code == 124 || code == 2 ? 1 : -1
        if down {
            guard !isRepeat else { return }
            if shift {
                crossfader = Self.restStep(rest: crossfader, direction: direction)
                return
            }
            let now = ProcessInfo.processInfo.systemUptime
            let again = lastCutPress.map { $0.direction == direction && now - $0.time < 0.25 } ?? false
            lastCutPress = (direction, now)
            cutKeys.removeAll { $0.code == code }
            cutKeys.append((code, direction, Self.cutTarget(rest: crossfader, direction: direction, toEnd: again)))
        } else {
            cutKeys.removeAll { $0.code == code }
        }
        let both = cutKeys.contains { $0.direction < 0 } && cutKeys.contains { $0.direction > 0 }
        crossfaderOverride = both ? 0.5 : cutKeys.last?.position
        engine?.crossfaderOverride = Float(crossfaderOverride ?? -1)
    }

    /// Returns true when the key was handled. Key codes are layout-independent positions (ANSI names).
    func handleKey(code: UInt16, down: Bool, shift: Bool, isRepeat: Bool) -> Bool {
        let cueKeys: [UInt16] = [18, 19, 20, 21, 23, 22, 26, 28]   // 1 2 3 4 5 6 7 8
        if code == 49 {   // Space: hold to cut the deck under the pointer
            if down {
                if !isRepeat { cutKeyDeck = hoverDeck; cut(hoverDeck, true) }
            } else if let d = cutKeyDeck {
                cut(d, false)
                cutKeyDeck = nil
            }
            return true
        }
        if [13, 1, 126, 125].contains(code) {   // W S ↑ ↓: the decks' volume faders
            gainKey(code: code, down: down, shift: shift, isRepeat: isRepeat)
            return true
        }
        if [123, 124, 0, 2].contains(code) {   // ← → A D: cut keys
            cutKey(code: code, down: down, shift: shift, isRepeat: isRepeat)
            return true
        }
        if code == 15 {   // R: hold to play the deck under the pointer backward
            if down {
                if !isRepeat { reverseKeyDeck = hoverDeck; setReverse(hoverDeck, true) }
            } else if let d = reverseKeyDeck {
                setReverse(d, false)
                reverseKeyDeck = nil
            }
            return true
        }
        guard down else { return false }
        if code == 44 && shift {   // ?
            if !isRepeat { openSettings(.shortcuts) }
            return true
        }
        if let i = cueKeys.firstIndex(of: code) {
            if !isRepeat { cue(i < 4 ? .a : .b, i % 4, clear: shift) }
            return true
        }
        switch code {
        case 11: if !isRepeat { backspin(hoverDeck) }      // B
        case 46: if !isRepeat { toggleMotor(hoverDeck) }   // M
        case 37, 36: if !isRepeat { backToLive() }         // L, Return
        case 5: if !isRepeat { grab() }                    // G
        case 14: if !isRepeat { toggleSlip(hoverDeck) }    // E
        case 40: if !isRepeat && !mixMode { drumMode.toggle() }   // K
        case 45: if !isRepeat && mixMode { nextSong() }          // N
        case 31: if !isRepeat && mixMode { toggleLoop(hoverDeck) }   // O
        case 16: if !isRepeat && mixMode { sync(hoverDeck) }         // Y
        case 33: if mixMode { changeLoop(hoverDeck, by: -1) }       // [
        case 30: if mixMode { changeLoop(hoverDeck, by: 1) }        // ]
        default: return false
        }
        return true
    }

    // MARK: Previews
    /// An engine with no capture session behind it, fed a second of synthetic audio, for UI snapshots
    private var previewPhase = 0.0
    /// Feed the preview engine `blocks` of a tone (or silence), then refresh as the timer would. For the self-test.
    func renderPreview(blocks: Int, silent: Bool = false) {
        guard let e = engine else { return }
        let n = 512
        var input = [Float](repeating: 0, count: n)
        var outL = [Float](repeating: 0, count: n), outR = outL
        for _ in 0..<blocks {
            for i in 0..<n { input[i] = silent ? 0 : Float(sin(previewPhase) * 0.5); previewPhase += 2 * .pi * 220 / 48_000 }
            e.renderOffline(input: &input, frames: n, outputL: &outL, outputR: &outR)
        }
        poll()
    }

    /// Feeds given audio through the engine (self-tests), looking at it every 4 blocks as the app does
    func feedPreview(_ samples: [Float]) {
        guard let e = engine else { return }
        let n = 512
        var input = [Float](repeating: 0, count: n)
        var outL = [Float](repeating: 0, count: n), outR = outL
        var i = 0, blocks = 0
        while i + n <= samples.count {
            for j in 0..<n { input[j] = samples[i + j] }
            e.renderOffline(input: &input, frames: n, outputL: &outL, outputR: &outR)
            i += n; blocks += 1
            if blocks % 4 == 0 { poll() }
        }
        poll()
    }

    /// `songs`: two songs for the README's picture, playing a minute behind; without them, a few seconds of made-up ones
    /// MIX with `heard` seconds of a song in, for the hourglass
    func loadWaitingPreview(heard: Double) {
        let e = ScratchEngine(sampleRate: 48_000, seconds: 70)
        apply(to: e)
        engine = e
        isRunning = true
        activeSourceID = "preview"
        activeName = "Music"
        status = "Capturing Music (48000 Hz)."
        renderPreview(blocks: Int(heard * 48_000 / 512))
        baseArt = Song(art: nil, title: "First Song — Some Artist")
        poll()
    }

    func loadPreview(mix: Bool = false, seconds: Double = 10, songs: [Song]? = nil) {
        mixMode = false   // The previews start in SCRATCH; the MIX one switches over once it has two songs
        let e = ScratchEngine(sampleRate: 48_000, seconds: seconds)
        apply(to: e)
        engine = e
        isRunning = true
        activeSourceID = "preview"
        activeName = "Music"
        status = "Capturing Music (48000 Hz)."
        let n = 512
        var input = [Float](repeating: 0, count: n)
        var outL = [Float](repeating: 0, count: n), outR = outL
        var phase = 0.0
        // The MIX preview plays two made-up drum loops, so its waveforms and tempos look like music
        let first = songs == nil ? 470 : 9_000, gap = 120, second = songs == nil ? 200 : 3_000   // In blocks
        let opening = Double((first * n) / 48_000 + 1)
        let drums = mix ? SelfTest.drumLoop(bpm: 124, seconds: opening, sampleRate: 48_000) + SelfTest.drumLoop(bpm: 126, seconds: Double(second * n / 48_000 + 2), sampleRate: 48_000, firstBeat: 0.05) : []
        var drumAt = 0
        func run(blocks: Int, silent: Bool = false) {
            for _ in 0..<blocks {
                for i in 0..<n {
                    if !drums.isEmpty && !silent {
                        input[i] = drums[drumAt % drums.count]
                        drumAt += 1
                        if drumAt == first * n { drumAt = Int(opening) * 48_000 }   // The second song starts after the gap
                    } else {
                        input[i] = silent ? 0 : Float(sin(phase) * 0.5); phase += 2 * .pi * 220 / 48_000
                    }
                }
                e.renderOffline(input: &input, frames: n, outputL: &outL, outputR: &outR)
            }
        }
        if mix {
            // Two "songs" with a gap between them, then MIX with a short delay
            run(blocks: first)
            run(blocks: gap, silent: true)
            run(blocks: second)
            e.mixLagSeconds = songs == nil ? 4 : 60
            mixMode = true
            pitchA = 1.6
            pitchB = -0.8
            run(blocks: 2)
            poll()
            run(blocks: 4)
            e.a.cueTrigger[0] += 1
            run(blocks: 2)
            // Made-up song names, as a player would report them
            baseArt = songs?[0] ?? Song(art: nil, title: "First Song — Some Artist")
            if let first = markers.first { markerArt[first] = songs?[1] ?? Song(art: nil, title: "Second Song — Another Artist") }
            // Made-up tempos too (the preview's audio is a plain tone), and the BPM rather than the pitch just set
            tempos[-.infinity] = SongTempo(estimate: Tempo.Estimate(bpm: 124, firstBeat: 0, strength: 9), beatFrame: 0, analysedFrames: 0)
            if let first = markers.first {
                tempos[first] = SongTempo(estimate: Tempo.Estimate(bpm: 126, firstBeat: 0, strength: 9), beatFrame: first, analysedFrames: 0)
            }
            pitchShownUntil = [.distantPast, .distantPast]
            poll()
            toggleLoop(.a)   // Deck A looping, to show it
            run(blocks: 30)
            poll()
            return
        }
        run(blocks: 60)
        e.a.cueTrigger[0] += 1
        run(blocks: 30)
        e.a.cueTrigger[2] += 1
        e.grabRequests += 1
        run(blocks: 20)
        e.a.cueTrigger[0] += 1   // Jump back, so Deck A shows a lag
        run(blocks: 10)
        killA[0] = true
        slipB = true
        poll()
    }
}
