import AppKit

/// Offline checks of the audio engine: `Nightshift --self-test`.
/// Feeds a sine wave through the engine in 512-frame blocks, with no audio hardware or permissions involved.
enum SelfTest {
    static func run() -> Bool {
        let sr = 48_000.0
        let n = 512
        let e = ScratchEngine(sampleRate: sr, seconds: 5)
        var input = [Float](repeating: 0, count: n)
        var outL = [Float](repeating: 0, count: n), outR = outL
        var phase = 0.0
        var freq = 440.0
        var framesRun = 0
        var previous: Float = 0
        var maxStep: Float = 0   // Largest jump between neighbouring output samples
        var allFinite = true
        var maxAbs: Float = 0
        var failures = 0

        /// Runs `seconds` of audio and returns the peak of the last block
        @discardableResult
        func run(_ seconds: Double, amplitude: Double = 0.5) -> Float {
            var last: Float = 0
            for _ in 0..<max(1, Int(seconds * sr / Double(n))) {
                for i in 0..<n { input[i] = Float(sin(phase) * amplitude); phase += 2 * .pi * freq / sr }
                e.renderOffline(input: &input, frames: n, outputL: &outL, outputR: &outR)
                last = 0
                framesRun += n
                for i in 0..<n {
                    maxStep = max(maxStep, abs(outL[i] - previous))
                    previous = outL[i]
                    if !outL[i].isFinite || !outR[i].isFinite { allFinite = false }
                    last = max(last, max(abs(outL[i]), abs(outR[i])))
                }
                maxAbs = max(maxAbs, last)
            }
            return last
        }
        func check(_ name: String, _ ok: Bool, _ detail: String = "") {
            print("\(ok ? "ok  " : "FAIL") \(name)\(detail.isEmpty ? "" : "  [\(detail)]")")
            if !ok { failures += 1 }
        }
        func near(_ x: Float, _ target: Float, _ tol: Float = 0.06) -> Bool { abs(x - target) <= tol }

        check("built-in sample is loaded on Deck B", e.b.length > 1000, "\(e.b.length) frames")

        var p = run(1.0)
        check("Deck A passes live audio through", near(p, 0.5) && e.a.following, "peak \(p)")

        // Hold the record still: it must go silent
        e.a.touching = true
        p = run(0.3)
        check("holding the record silences Deck A", p < 0.01 && !e.a.following, "peak \(p)")

        // Push it forward, then drag it backward: both must be audible
        e.a.gestureAccum -= 0.1 * sr
        run(0.02)
        let back = run(0.01)
        check("dragging backward is audible", back > 0.05, "peak \(back)")
        e.a.touching = false
        p = run(1.0)
        let lag = e.a.lagSeconds
        check("released record plays on behind live", near(p, 0.5) && lag > 0.2 && lag < 0.6, "peak \(p), lag \(lag)")

        e.a.liveRequests += 1
        run(0.1)
        check("Back to Live locks on again", e.a.following && e.a.lagSeconds == 0)

        // The app pauses while Deck A is live: silence passes through, the buffer stops filling
        var written = e.a.writeIndex
        p = run(1.0, amplitude: 0)
        check("a paused source is detected", e.a.sourcePaused && p < 0.01)
        check("the buffer does not fill with silence", e.a.writeIndex == written && e.a.following,
              "\(e.a.writeIndex - written) frames written")
        p = run(0.05)
        check("a live deck is back the moment the source resumes", !e.a.sourcePaused && near(p, 0.5), "peak \(p)")

        // The app pauses while Deck A is playing from the buffer: the record stops, then carries on
        e.a.cueTrigger[3] += 1
        run(0.4)
        e.a.cueTrigger[3] += 1
        run(0.1)
        let lagBefore = e.a.lagSeconds
        written = e.a.writeIndex
        p = run(1.5, amplitude: 0)
        check("a record behind live pauses with the source", p < 0.01 && e.a.velocity == 0 && !e.a.following,
              "peak \(p), velocity \(e.a.velocity)")
        // It can still be scratched while paused
        e.a.touching = true
        run(0.05, amplitude: 0)
        e.a.gestureAccum -= 0.1 * sr
        let scratch = run(0.02, amplitude: 0)
        e.a.touching = false
        check("a paused record can still be scratched", scratch > 0.05, "peak \(scratch)")
        run(0.5, amplitude: 0)
        p = run(0.5)
        check("it carries on from where it stopped when the source resumes",
              near(p, 0.5) && !e.a.following && abs(e.a.lagSeconds - lagBefore) < 0.35,
              "peak \(p), lag \(lagBefore) → \(e.a.lagSeconds)")
        e.a.cueClear[3] += 1
        e.a.liveRequests += 1
        run(0.1)

        // EQ: cutting every band takes a 440 Hz tone well down; boosting brings it up; flat leaves it alone
        e.a.eqLow = -1; e.a.eqMid = -1; e.a.eqHigh = -1
        p = run(0.3)
        check("EQ cut on all bands silences most of the signal", p < 0.08, "peak \(p)")
        e.a.eqLow = 1; e.a.eqMid = 1; e.a.eqHigh = 1
        p = run(0.3)
        check("EQ boost raises the level", p > 0.6, "peak \(p)")
        e.a.eqLow = 0; e.a.eqMid = 0; e.a.eqHigh = 0
        p = run(0.3)
        check("flat EQ leaves the signal alone", near(p, 0.5), "peak \(p)")

        // Hot cue: set, wait, jump
        e.a.cueTrigger[0] += 1
        run(0.5)
        check("hot cue 1 is set", e.a.cuePosition[0] >= 0)
        e.a.cueTrigger[0] += 1
        run(0.05)
        check("hot cue 1 jumps back", !e.a.following && abs(e.a.lagSeconds - 0.5) < 0.05, "lag \(e.a.lagSeconds)")
        e.a.cueClear[0] += 1
        run(0.05)
        check("hot cue 1 clears", e.a.cuePosition[0] < 0)
        e.a.liveRequests += 1
        run(0.1)

        // Backspin: fast reverse, then a halt until the motor is pressed
        e.a.backspinRequests += 1
        run(0.05)
        check("backspin runs in reverse", e.a.spinning && e.a.velocity < -2, "velocity \(e.a.velocity)")
        p = run(1.5)
        check("backspin ends halted and silent", e.a.halted && !e.a.spinning && p < 0.01, "peak \(p)")
        e.a.motorOn = true
        e.a.motorEpoch += 1
        p = run(0.5)
        check("motor restarts after a backspin", !e.a.halted && near(p, 0.5), "peak \(p)")
        e.a.liveRequests += 1
        run(0.1)

        // Deck B: grab, play, cut
        e.grabSeconds = 1
        e.grabRequests += 1
        run(0.05)
        check("Grab copies one second onto Deck B", e.grabCount == 1 && e.b.length == Int(sr), "\(e.b.length) frames")
        e.crossfader = 1
        p = run(0.2)
        check("stopped Deck B is silent", p < 0.01, "peak \(p)")
        e.b.motorOn = true
        e.b.motorEpoch += 1
        p = run(0.5)
        check("Deck B plays the grabbed sample", near(p, 0.5, 0.1), "peak \(p)")
        p = run(3.0)
        check("Deck B keeps looping", p > 0.2 && e.b.playhead < Double(e.b.length) + 1, "peak \(p)")
        e.b.cutHeld = true
        p = run(0.1)
        check("cut silences Deck B", p < 0.01, "peak \(p)")
        e.b.cutHeld = false

        // Kill keys: each takes its band out by at least 40 dB, and gives it back
        e.crossfader = 0
        for (name, f) in [("LOW", 60.0), ("MID", 1_000.0), ("HI", 12_000.0)] {
            freq = f
            run(0.1)
            if name == "LOW" { e.a.killLow = true } else if name == "MID" { e.a.killMid = true } else { e.a.killHigh = true }
            p = run(0.3)
            check("\(name) kill takes the band out", p < 0.005, "peak \(p) at \(Int(f)) Hz")
            e.a.killLow = false; e.a.killMid = false; e.a.killHigh = false
            p = run(0.3)
            check("\(name) comes back when the kill is released", near(p, 0.5), "peak \(p)")
        }
        freq = 440
        run(0.1)

        // Slip on the live deck: a scratch ends back on live, without a click
        e.a.slip = true
        e.a.touching = true
        run(0.05)
        e.a.gestureAccum -= 0.1 * sr
        run(0.3)
        check("slip: a scratched record leaves live as usual", !e.a.following && e.a.slipping)
        maxStep = 0
        e.a.touching = false
        p = run(0.2)
        check("slip: releasing the record drops back to live", e.a.following && !e.a.slipping && near(p, 0.5), "peak \(p)")
        check("slip: the return does not click", maxStep < 0.08, "largest step \(maxStep)")

        // Censor = reverse with slip on
        e.a.reverse = true
        p = run(0.3)
        check("reverse plays the record backward", !e.a.following && near(Float(e.a.velocity), -1, 0.02) && p > 0.2,
              "velocity \(e.a.velocity), peak \(p)")
        maxStep = 0
        e.a.reverse = false
        p = run(0.2)
        check("censor: letting go returns to live", e.a.following && near(p, 0.5), "peak \(p)")
        check("censor: the return does not click", maxStep < 0.08, "largest step \(maxStep)")

        // A backspin with slip on drops back in by itself
        e.a.backspinRequests += 1
        run(1.5)
        check("slip: a backspin ends back on live", e.a.following && !e.a.halted)

        // Reverse without slip: the record carries on from wherever it got to
        e.a.slip = false
        e.a.reverse = true
        run(0.3)
        e.a.reverse = false
        p = run(0.3)
        check("reverse without slip carries on from where it ended",
              !e.a.following && e.a.lagSeconds > 0.45 && e.a.lagSeconds < 0.7 && near(p, 0.5), "lag \(e.a.lagSeconds)")
        e.a.liveRequests += 1
        run(0.1)

        // Slip on the sample deck: the shadow keeps time through the loop
        e.crossfader = 1
        e.b.slip = true
        run(0.1)
        func circular(_ x: Double) -> Double {
            let len = Double(e.b.length)
            let r = x.truncatingRemainder(dividingBy: len)
            let w = r < 0 ? r + len : r
            return min(w, len - w)
        }
        var start = e.b.playhead
        framesRun = 0
        e.b.touching = true
        run(0.05)
        e.b.gestureAccum -= 0.05 * sr
        run(0.3)
        e.b.touching = false
        run(0.1)
        var off = circular(e.b.playhead - start - Double(framesRun))
        check("slip: Deck B returns to where it would have been after a scratch", off < 8, "off by \(off) frames")
        start = e.b.playhead
        framesRun = 0
        e.b.reverse = true
        run(0.3)
        let reversed = e.b.velocity
        e.b.reverse = false
        run(0.1)
        off = circular(e.b.playhead - start - Double(framesRun))
        check("censor: Deck B returns to where it would have been", reversed < -0.95 && off < 8, "off by \(off) frames")
        e.b.slip = false

        // Cut keys: a held key takes the crossfader over, letting go gives it back
        e.crossfader = 0
        p = run(0.1, amplitude: 0)
        check("crossfader on A hides Deck B", p < 0.01, "peak \(p)")
        e.crossfaderOverride = 1
        p = run(0.05, amplitude: 0)
        check("a cut key opens Deck B", near(p, 0.5, 0.1), "peak \(p)")
        e.crossfaderOverride = -1
        p = run(0.05, amplitude: 0)
        check("letting go returns to the slider", p < 0.01 && e.crossfader == 0, "peak \(p)")
        maxStep = 0
        for i in 0..<40 { e.crossfaderOverride = i % 2 == 0 ? 1 : 0; run(0.001, amplitude: 0) }
        e.crossfaderOverride = -1
        p = run(0.05, amplitude: 0)
        check("fast alternating cuts leave nothing stuck and do not click", p < 0.01 && maxStep < 0.08, "peak \(p), largest step \(maxStep)")
        e.crossfader = 1
        run(0.3)

        // Cut-key steps, counted in sound
        check("from the left end, right opens Deck B and keeps Deck A", DeckModel.cutTarget(rest: 0, direction: 1, toEnd: false) == 0.12)
        check("from the middle, right cuts Deck A", DeckModel.cutTarget(rest: 0.5, direction: 1, toEnd: false) == 1)
        check("from the middle, left cuts Deck B", DeckModel.cutTarget(rest: 0.5, direction: -1, toEnd: false) == 0)
        check("from the right end, left opens Deck A and keeps Deck B", DeckModel.cutTarget(rest: 1, direction: -1, toEnd: false) == 0.88)
        check("a quick second press goes to the end", DeckModel.cutTarget(rest: 0, direction: 1, toEnd: true) == 1)
        check("Shift steps the slider end → middle → end",
              DeckModel.restStep(rest: 0, direction: 1) == 0.5 && DeckModel.restStep(rest: 0.5, direction: 1) == 1
              && DeckModel.restStep(rest: 1, direction: -1) == 0.5 && DeckModel.restStep(rest: 0.5, direction: -1) == 0)

        // Deck B's pads hold clips
        check("the first grab went into slot 1", e.b.loadedSlot == 1 && e.b.slotLength[1] == Int(sr))
        e.grabSeconds = 0.5
        e.grabRequests += 1
        run(0.05)
        check("the next grab fills slot 2 and loads it", e.b.loadedSlot == 2 && e.b.length == Int(sr / 2) && e.b.slotLength[1] == Int(sr))
        maxStep = 0
        e.b.cueTrigger[0] += 1
        p = run(0.2)
        check("tapping pad 1 puts its clip back on the deck", e.b.loadedSlot == 1 && e.b.length == Int(sr) && p > 0.2, "peak \(p)")
        check("changing clips does not click", maxStep < 0.08, "largest step \(maxStep)")
        // Drum mode: a pad sounds at once, on its own, and leaves the deck and the stored clips alone
        e.drumMode = true
        e.b.motorOn = false   // The clip stopped, so only the drums sound
        run(1.5, amplitude: 0)
        e.b.cueTrigger[3] += 1
        p = run(0.001, amplitude: 0)
        check("a pad plays its drum within one block", p > 0.05 && e.activeDrums == 1, "peak \(p)")
        e.b.cueTrigger[2] += 1
        e.b.cueTrigger[3] += 1
        run(0.001, amplitude: 0)
        check("drum hits layer", e.activeDrums == 3, "\(e.activeDrums) voices")
        for _ in 0..<12 { e.b.cueTrigger[2] += 1; run(0.001, amplitude: 0) }
        check("more hits than voices steal the oldest", e.activeDrums == ScratchEngine.drumVoices, "\(e.activeDrums) voices")
        p = run(1.0, amplitude: 0)
        check("drums ring out to silence", e.activeDrums == 0 && p < 0.001, "peak \(p)")
        // The pads go through Deck B's channel: its fader and the crossfader
        let historyBefore = e.historyCount
        e.b.cueTrigger[0] += 1
        p = run(0.2, amplitude: 0)
        let drawn = (0..<ScratchEngine.historyBins).map { e.history[$0] }.max() ?? 0
        check("a pad hit shows in Deck B's lane of the mixer", e.historyCount > historyBefore && drawn > 0.05, "peak \(drawn)")
        e.b.gain = 0
        run(0.05, amplitude: 0)
        e.b.cueTrigger[0] += 1
        p = run(0.2, amplitude: 0)
        check("Deck B's fader down: the pads are silent", p < 0.001, "peak \(p)")
        e.b.gain = 1
        let fader = e.crossfader
        e.crossfader = 0
        run(0.05, amplitude: 0)
        e.b.cueTrigger[0] += 1
        p = run(0.2, amplitude: 0)
        check("crossfader all the way to A: the pads are silent", p < 0.001, "peak \(p)")
        e.crossfader = fader
        run(0.6, amplitude: 0)
        e.b.motorOn = true
        e.b.cueTrigger[1] += 1
        e.b.cueClear[0] += 1
        run(0.3)
        e.drumMode = false
        run(0.1)
        check("drum mode leaves the stored clips alone",
              e.b.loadedSlot == 1 && e.b.slotLength[1] == Int(sr) && e.b.slotLength[2] == Int(sr / 2), "slot \(e.b.loadedSlot)")

        e.grabSeconds = 0.5
        e.grabRequests += 1
        run(0.05)
        e.grabRequests += 1
        run(0.05)
        check("Grab fills the pads from the left", e.b.loadedSlot == 4 && e.b.slotLength[3] == Int(sr / 2) && e.b.slotLength[4] == Int(sr / 2))
        e.grabSeconds = 1
        e.grabRequests += 1
        run(0.05)
        check("with every pad full, Grab replaces the loaded clip", e.b.loadedSlot == 4 && e.b.slotLength[4] == Int(sr), "slot \(e.b.loadedSlot)")
        e.b.cueClear[3] += 1
        run(0.1)
        check("clearing the loaded pad falls back to the built-in sample", e.b.loadedSlot == 0 && e.b.slotLength[4] == 0 && e.b.length == e.b.slotLength[0])
        e.grabSeconds = 0.5
        e.b.cueTrigger[3] += 1
        run(0.05)
        check("tapping an empty pad grabs into it", e.b.loadedSlot == 4 && e.b.slotLength[4] == Int(sr / 2) && e.activeDrums == 0)
        e.b.cueTrigger[0] += 1
        run(0.1)

        // Hold at the end instead of looping
        e.b.loop = false
        p = run(2.0)
        check("Deck B holds at the end when Loop is off", e.b.halted && p < 0.01, "peak \(p)")
        e.b.motorOn = true
        e.b.motorEpoch += 1
        p = run(0.3)
        check("Start replays a held sample from the top", !e.b.halted && p > 0.2, "peak \(p)")

        // MIX: both decks play from Deck A's buffer, behind the player
        e.a.liveRequests += 1
        run(0.5)
        e.mixLagSeconds = 2
        let clipLength = e.b.length
        e.mixMode = true
        run(0.05)
        check("MIX drops Deck A back by the delay", !e.a.following && abs(e.a.lagSeconds - 2) < 0.1, "lag \(e.a.lagSeconds)")
        check("MIX puts Deck B on the shared buffer, parked", e.b.ringMode && e.b.halted)
        e.b.seekTarget = Double(e.a.writeIndex) - sr * 1.5
        e.b.seekRequests += 1
        e.b.motorOn = true
        e.b.motorEpoch += 1
        e.crossfader = 1
        p = run(0.5)
        check("Deck B plays from the shared buffer", near(p, 0.5) && abs(e.b.lagSeconds - 1.5) < 0.1, "peak \(p), lag \(e.b.lagSeconds)")
        var lagA = e.a.lagSeconds
        run(1.0)
        check("the delay holds while a deck plays at normal speed", abs(e.a.lagSeconds - lagA) < 0.02, "\(lagA) → \(e.a.lagSeconds)")
        e.a.pitch = -0.05
        run(2.0)
        check("pitch down adds delay", e.a.lagSeconds - lagA > 0.07, "\(lagA) → \(e.a.lagSeconds)")
        e.a.pitch = 0
        run(0.3)
        lagA = e.a.lagSeconds
        e.a.bend = 0.04
        run(1.0)
        e.a.bend = 0
        run(0.3)
        check("holding bend + takes some delay away", lagA - e.a.lagSeconds > 0.025, "\(lagA) → \(e.a.lagSeconds)")
        e.b.pitch = 0.08
        run(22)
        check("a faster deck catches up with live and stays there", e.b.following && e.b.lagSeconds == 0, "lag \(e.b.lagSeconds)")
        e.mixMode = false
        e.b.pitch = 0
        run(0.05)
        check("leaving MIX gives Deck B its clip back", !e.b.ringMode && e.b.length == clipLength)
        e.a.liveRequests += 1
        run(0.2)

        // Gaps in the source are noted, for finding where songs change
        let gaps = e.gapCount
        run(0.5, amplitude: 0)
        run(0.2)
        check("a gap in the source is recorded", e.gapCount == gaps + 1
              && e.gapLength[(e.gapCount - 1) % ScratchEngine.gapSlots] >= Int(0.45 * sr))

        // Both decks at once on the scratch curve must stay inside the clipper
        e.b.loop = true
        e.crossfader = 0.5
        e.echoMix = 0.5
        run(2.0)
        check("output is always finite", allFinite)
        check("output never exceeds full scale", maxAbs <= 1.0, "max \(maxAbs)")

        // MIX with less heard than the delay: Deck A waits at live, then drops back once enough is there
        do {
            let f = ScratchEngine(sampleRate: sr, seconds: 10)
            var inL = [Float](repeating: 0, count: 512)
            var oL = inL, oR = inL
            var ph = 0.0
            func feed(_ seconds: Double) {
                for _ in 0..<Int(seconds * sr / 512) {
                    for i in 0..<512 { inL[i] = Float(sin(ph) * 0.5); ph += 2 * .pi * 220 / sr }
                    f.renderOffline(input: &inL, frames: 512, outputL: &oL, outputR: &oR)
                }
            }
            feed(0.5)
            f.mixLagSeconds = 2
            f.mixMode = true
            feed(0.5)
            check("MIX with a short buffer waits, stopped, while the delay builds", !f.a.motorRunning && f.mixBuilding > 0.8 && f.mixBuilding < 1.2,
                  "running \(f.a.motorRunning), building \(f.mixBuilding)")
            feed(1.2)
            check("once built, Deck A starts by itself the whole delay behind", f.a.motorRunning && f.mixBuilding == 0
                  && abs(f.a.lagSeconds - 2) < 0.1, "lag \(f.a.lagSeconds)")
            // PLAY while it waits starts it at once, with the delay there is so far
            f.mixMode = false
            feed(0.1)
            f.mixLagSeconds = 30
            f.mixMode = true
            feed(0.5)
            f.a.motorOn = true
            f.a.motorEpoch += 1
            feed(0.5)
            check("PLAY while building starts Deck A right away", f.a.motorRunning && f.mixBuilding == 0 && f.a.lagSeconds > 2,
                  "running \(f.a.motorRunning), building \(f.mixBuilding), lag \(f.a.lagSeconds)")
            // LIVE while it waits skips the wait: Deck A plays the player as it is
            f.mixMode = false
            feed(0.1)
            f.mixMode = true
            feed(0.3)
            f.a.liveRequests += 1
            feed(0.3)
            check("LIVE while building plays live and ends the wait", f.a.motorRunning && f.a.following && f.mixBuilding == 0,
                  "running \(f.a.motorRunning), following \(f.a.following), building \(f.mixBuilding)")
        }

        // MIX in the model: the decks take turns, songs 1, 3, 5 on Deck A and 2, 4, 6 on Deck B
        MainActor.assumeIsolated {
            let m = DeckModel()
            let savedHandoff = m.autoHandoff   // A saved setting; put back afterwards
            m.autoHandoff = true
            m.loadPreview()
            m.engine?.mixLagSeconds = 3
            m.mixMode = true
            m.renderPreview(blocks: 220)   // Builds up the 3 s delay
            check("MIX: with no next song, Deck B is empty", m.mix.empty[1] && !m.mix.nextReady[1] && m.mixTitles[1] == nil && m.mixArtwork[1] == nil)
            check("MIX: Deck A plays the delay behind", m.a.motorRunning && !m.mix.empty[0] && m.mix.building == nil)
            m.toggleMotor(.b)
            m.renderPreview(blocks: 5)
            check("MIX: an empty Deck B does not start", !m.b.motorRunning)
            @MainActor func nextSongArrives() {
                m.renderPreview(blocks: 120, silent: true)
                m.renderPreview(blocks: 20)
                m.renderPreview(blocks: 2)   // The deck takes the seek on its next block
            }
            let names = ["A", "B"]
            func running(_ k: Int) -> Bool { MainActor.assumeIsolated { k == 0 ? m.a.motorRunning : m.b.motorRunning } }
            for song in 2...6 {
                let new = song % 2 == 0 ? 1 : 0, old = 1 - new
                nextSongArrives()
                check("MIX: song \(song) waits on Deck \(names[new])", m.mix.nextReady[new] && !m.mix.nextReady[old] && running(old),
                      "ready \(m.mix.nextReady), empty \(m.mix.empty)")
                if song == 2 { m.crossfader = 0 }                   // All the way over on Deck A
                if song == 4 {   // Mixed in by hand, a second before Deck A's song ends
                    m.renderPreview(blocks: 190)
                    m.toggleMotor(new == 0 ? .a : .b)
                }
                m.renderPreview(blocks: 2)
                m.renderPreview(blocks: song == 4 ? 210 : 400)
                m.renderPreview(blocks: 2)
                check("MIX: song \(song) plays on Deck \(names[new]), Deck \(names[old]) stopped at its song's end"
                      + (song == 4 ? " (mixed by hand)" : " (handed off)"),
                      running(new) && !running(old) && m.mix.empty[old] && !m.mix.empty[new],
                      "running \(running(0)) \(running(1)), empty \(m.mix.empty), ends \(m.engine!.a.songEnds) \(m.engine!.b.songEnds), handoffs \(m.engine!.a.handoffs) \(m.engine!.b.handoffs), pos \(Int(m.engine!.a.playhead)) \(Int(m.engine!.b.playhead)) w \(m.engine!.a.writeIndex) stop \(m.engine!.a.stopAt) \(m.engine!.b.stopAt) follow \(m.engine!.a.following) \(m.engine!.b.following)")
                if song == 2 {
                    RunLoop.main.run(until: Date().addingTimeInterval(0.6))
                    check("MIX: a hand-off with the crossfader on the old deck glides it over", m.crossfader > 0.99, "\(m.crossfader)")
                }
            }
            // Auto hand-off off: at the end of its song a deck just stops, and the next one waits for PLAY
            m.autoHandoff = false
            nextSongArrives()
            m.renderPreview(blocks: 400)
            m.renderPreview(blocks: 2)
            check("MIX: without auto hand-off, a deck stops at its song's end and the other waits",
                  !running(0) && !running(1) && m.mix.nextReady[0] && m.mix.empty[1],
                  "running \(running(0)) \(running(1)), ready \(m.mix.nextReady), empty \(m.mix.empty)")
            m.toggleMotor(.a)
            m.renderPreview(blocks: 5)
            check("MIX: PLAY then starts the next song", running(0))
            m.autoHandoff = savedHandoff
            m.stop()
        }

        // MIX as the app runs it, looked at ~40 times a second, with SLIP on and the pitch up on the deck mixed out of:
        // it must still stop at the end of its own song and not show the next one
        MainActor.assumeIsolated {
            let m = DeckModel()
            let savedHandoff = m.autoHandoff
            m.autoHandoff = true
            m.loadPreview()
            m.engine?.mixLagSeconds = 3
            m.mixMode = true
            m.renderPreview(blocks: 220)
            m.toggleSlip(.a)
            m.pitchA = 0.3
            m.renderPreview(blocks: 120, silent: true)
            m.renderPreview(blocks: 20)
            m.renderPreview(blocks: 2)
            m.renderPreview(blocks: 100)
            m.toggleMotor(.b)                       // Mixed in by hand while A still has a while to go
            var stoppedA = false
            for _ in 0..<200 {
                m.renderPreview(blocks: 2)          // ~40 looks a second
                if !m.a.motorRunning { stoppedA = true }
            }
            check("MIX (polled often, slip, pitch up): the deck mixed out of stops at its song's end",
                  stoppedA && !m.a.motorRunning && m.mix.empty[0] && m.b.motorRunning && m.mixTitles[0] == nil,
                  "A running \(m.a.motorRunning), empty \(m.mix.empty), title A \(String(describing: m.mixTitles[0]))")
            m.autoHandoff = savedHandoff
            m.stop()
        }

        // The model works out the tempo of the song on a deck in the background, and shows it at the deck's pitch
        MainActor.assumeIsolated {
            let m = DeckModel()
            m.loadPreview(seconds: 40)
            m.engine?.mixLagSeconds = 2
            m.mixMode = true
            m.feedPreview(SelfTest.drumLoop(bpm: 124, seconds: 16, sampleRate: 48_000))
            let deadline = Date().addingTimeInterval(3)
            while m.mix.bpm[0] == nil && Date() < deadline {
                RunLoop.main.run(until: Date().addingTimeInterval(0.05))
                m.renderPreview(blocks: 4)
            }
            check("MIX: the tempo of Deck A's song is shown", abs((m.mix.bpm[0] ?? 0) - 124) < 0.3 && m.mix.bpmSure[0],
                  "\(String(describing: m.mix.bpm[0]))")
            m.pitchA = 2
            check("the BPM follows the pitch, and the pitch shows while it is turned",
                  abs((m.mix.bpm[0] ?? 0) - 124 * 1.02) < 0.3 && m.mix.showPitch[0], "\(String(describing: m.mix.bpm[0]))")
            m.cycleTempoFactor(.a)
            check("clicking the BPM doubles it", abs((m.mix.bpm[0] ?? 0) - 248 * 1.02) < 0.6)
            m.stop()
        }

        // Beat loops: as long as the beats say, on a beat, the time looped added to the delay, never past the song's end
        for bpm in [124.0, 90] {
            MainActor.assumeIsolated {
                let m = DeckModel()
                m.loadPreview(seconds: 40)
                m.engine?.mixLagSeconds = 2
                m.mixMode = true
                let lead = 120 * 512   // The preview's tone before the drums start
                m.feedPreview(SelfTest.drumLoop(bpm: bpm, seconds: 16, sampleRate: 48_000))
                let deadline = Date().addingTimeInterval(3)
                while m.mix.bpm[0] == nil && Date() < deadline {
                    RunLoop.main.run(until: Date().addingTimeInterval(0.05))
                    m.renderPreview(blocks: 4)
                }
                guard let a = m.engine?.a else { return }
                let beat = 48_000 * 60 / bpm
                check("with the tempo known the echo's TIME is in beats (½ beat at \(Int(bpm)) BPM)",
                      m.echoBeatLabel == "½" && abs((m.engine?.echoTime ?? 0) - 30 / bpm) < 0.002,
                      "\(m.echoBeatLabel ?? "ms"), \(m.engine?.echoTime ?? 0) s")
                m.toggleLoop(.a)
                let offBeat = (a.loopStart - Double(lead) - 0.3 * 48_000) / beat
                check("a 4-beat loop at \(Int(bpm)) BPM is 4 beats long and starts on a beat",
                      a.loopOn && abs(a.loopLength - 4 * beat) < 0.003 * 4 * beat && abs(offBeat - offBeat.rounded()) * beat < 0.004 * 48_000,
                      String(format: "length %.0f (want %.0f), %.1f ms off the beat", a.loopLength, 4 * beat, abs(offBeat - offBeat.rounded()) * beat / 48))
                let lag0 = a.lagSeconds
                m.feedPreview(SelfTest.drumLoop(bpm: bpm, seconds: 8, sampleRate: 48_000))
                // The first time through the loop is played as usual; every repeat after that adds to the delay
                let firstPass = (a.loopLength + 0.5 * beat) / 48_000
                check("while looping at \(Int(bpm)) BPM the deck stays in the loop and the delay grows",
                      a.playhead >= a.loopStart - 1 && a.playhead < a.loopStart + a.loopLength + 1 && a.lagSeconds - lag0 > 8 - firstPass - 0.1,
                      String(format: "delay %.1f → %.1f s", lag0, a.lagSeconds))
                m.toggleLoop(.a)
                let lag1 = a.lagSeconds
                m.feedPreview(SelfTest.drumLoop(bpm: bpm, seconds: 1, sampleRate: 48_000))
                check("letting go carries on from the loop, keeping the delay", !a.loopOn && abs(a.lagSeconds - lag1) < 0.1)
                let end = a.playhead + 2 * beat   // The song ends in two beats
                a.stopAt = end
                m.toggleLoop(.a)
                check("a loop never runs past the end of the deck's song", a.loopStart + a.loopLength <= end + 1,
                      String(format: "ends %.0f frames past", a.loopStart + a.loopLength - end))
                m.stop()
            }
        }
        // The seam of a loop is crossfaded: no click even where the waveform doesn't line up
        do {
            let f = ScratchEngine(sampleRate: sr, seconds: 10)
            var inL = [Float](repeating: 0, count: 512)
            var oL = inL, oR = inL
            var ph = 0.0, prev: Float = 0, worst: Float = 0
            func feed(_ seconds: Double) {
                for _ in 0..<Int(seconds * sr / 512) {
                    for i in 0..<512 { inL[i] = Float(sin(ph) * 0.5); ph += 2 * .pi * 440 / sr }
                    f.renderOffline(input: &inL, frames: 512, outputL: &oL, outputR: &oR)
                    for i in 0..<512 { worst = max(worst, abs(oL[i] - prev)); prev = oL[i] }
                }
            }
            f.mixLagSeconds = 1
            f.mixMode = true
            feed(2.5)
            f.a.loopStart = f.a.playhead + 0.1 * sr
            f.a.loopLength = 0.30013 * sr   // Not a whole number of cycles
            f.a.loopOn = true
            worst = 0
            feed(1.5)
            check("a loop's seam doesn't click", worst < 0.05, "largest step \(worst)")
        }

        // SYNC: the pitch that matches the other deck, allowing for a half- or double-time reading
        do {
            func near(_ a: Double?, _ b: Double?) -> Bool {
                switch (a, b) { case (nil, nil): return true; case let (x?, y?): return abs(x - y) < 0.01; default: return false }
            }
            check("SYNC pitch: 124 to 126 BPM is +1.61%", near(DeckModel.syncPitch(own: 124, target: 126), 1.6129))
            check("SYNC pitch: 87 to 174 BPM is a match (half time)", near(DeckModel.syncPitch(own: 87, target: 174), 0))
            check("SYNC pitch: 90 to 176 BPM syncs to 88 (−2.22%)", near(DeckModel.syncPitch(own: 90, target: 176), -2.2222))
            check("SYNC pitch: 120 to 100 BPM is too far", DeckModel.syncPitch(own: 120, target: 100) == nil)
        }
        MainActor.assumeIsolated {
            let m = DeckModel()
            m.loadPreview(mix: true)   // A plays a 124 BPM song at +1.6%, B waits at a 126 BPM one at −0.8%
            m.sync(.b)
            check("SYNC matches Deck B's tempo to Deck A's and locks", m.syncLock[1] && abs((m.mix.bpm[1] ?? 0) - (m.mix.bpm[0] ?? 1)) < 0.02,
                  "\(m.mix.bpm[0] ?? 0) vs \(m.mix.bpm[1] ?? 0)")
            m.pitchA = 3
            m.renderPreview(blocks: 2)
            check("a locked deck follows the other deck's pitch", m.syncLock[1] && abs((m.mix.bpm[1] ?? 0) - (m.mix.bpm[0] ?? 1)) < 0.02)
            m.pitchB = 0
            m.renderPreview(blocks: 2)
            check("turning PITCH by hand lets go of the lock", !m.syncLock[1])
            m.toggleMotor(.b)
            m.renderPreview(blocks: 8)
            let before = abs((m.beatPhase(.a) ?? 0) - (m.beatPhase(.b) ?? 0))
            m.sync(.b)
            m.renderPreview(blocks: 3)
            var gap = abs((m.beatPhase(.a) ?? 0) - (m.beatPhase(.b) ?? 1))
            gap = min(gap, 1 - gap)
            check("SYNC with both playing lines up the beats", gap < 0.02, String(format: "phase apart %.3f → %.3f of a beat", before, gap))
            m.stop()
        }

        // The warm-up beat: hits placed on their frames, Deck A starting exactly on the drop, silence after LIVE
        do {
            let f = ScratchEngine(sampleRate: sr, seconds: 10)
            f.warmUpSounds = false   // No record noise: the hits are found by the silence before them
            var inL = [Float](repeating: 0, count: 512)
            var oL = inL, oR = inL
            var ph = 0.0
            var out: [Float] = []
            func feed(_ seconds: Double, keep: Bool = false) {
                for _ in 0..<Int(seconds * sr / 512) {
                    for i in 0..<512 { inL[i] = Float(sin(ph) * 0.01); ph += 2 * .pi * 220 / sr }
                    f.renderOffline(input: &inL, frames: 512, outputL: &oL, outputR: &oR)
                    if keep { out += oL }
                }
            }
            f.mixLagSeconds = 3
            f.mixMode = true
            feed(0.05)
            let spot = f.a.playhead
            let start = Double(f.a.writeIndex)
            f.grooveBeat = 0.5 * sr
            f.grooveDrop = spot + 3 * sr
            f.grooveFrom = start
            f.grooveOn = true
            feed(3.5, keep: true)
            // Off-beat hats at the start: quiet just before each, a hit right on it
            var placed = true
            let firstStep = Int(((start - f.grooveDrop) / (f.grooveBeat / 4)).rounded(.up))
            var checked = 0
            // (hats alone, before the kick joins a third of the way in)
            for step in firstStep..<(firstStep * 2 / 3) where ((step % 16) + 16) % 16 % 4 == 2 {
                let at = Int(f.grooveDrop + Double(step) * f.grooveBeat / 4 - start)
                guard at > 30, at + 30 < out.count else { continue }
                let before = out[(at - 24)..<at].map(abs).max() ?? 1
                let after = out[at..<(at + 24)].map(abs).max() ?? 0
                if !(before < 0.02 && after > 0.05) { placed = false }
                checked += 1
            }
            check("warm-up beat: each hit lands on its frame", placed && checked >= 2, "\(checked) hats checked")
            check("Deck A starts on the drop, the whole delay behind", f.a.motorRunning && abs(f.a.lagSeconds * sr - 3 * sr) < 2,
                  String(format: "%.1f frames off", f.a.lagSeconds * sr - 3 * sr))
            // LIVE while it waits: the beat stops
            f.mixMode = false
            feed(0.1)
            f.mixMode = true
            feed(0.05)
            f.grooveDrop = f.a.playhead + 3 * sr
            f.grooveFrom = Double(f.a.writeIndex)
            feed(0.6)
            f.a.liveRequests += 1
            feed(1.0)
            check("warm-up beat stops when LIVE is pressed", f.activeDrums == 0 && f.a.following)
        }

        // While Deck A waits: the needle drop, then quiet crackle; none with the warm-up beat off; gone on LIVE
        do {
            func waitNoise(sounds: Bool, live: Bool = false) -> (drop: Float, crackle: Float, after: Float) {
                let f = ScratchEngine(sampleRate: sr, seconds: 10)
                f.warmUpSounds = sounds
                var inL = [Float](repeating: 0, count: 512)
                var oL = inL, oR = inL
                var ph = 0.0
                func feed(_ seconds: Double) -> Float {
                    var top: Float = 0
                    for _ in 0..<Int(seconds * sr / 512) {
                        for i in 0..<512 { inL[i] = Float(sin(ph) * 0.0005); ph += 2 * .pi * 220 / sr }
                        f.renderOffline(input: &inL, frames: 512, outputL: &oL, outputR: &oR)
                        top = max(top, oL.map(abs).max() ?? 0)
                    }
                    return top
                }
                f.mixLagSeconds = 30
                f.mixMode = true
                let drop = feed(0.3)
                let crackle = feed(2)
                f.a.liveRequests += 1
                _ = feed(0.05)
                return (drop, crackle, feed(1))
            }
            let on = waitNoise(sounds: true), off = waitNoise(sounds: false)
            check("waiting: a needle drop, then quiet crackle", on.drop > 0.1 && on.crackle > 0.01 && on.crackle < 0.15,
                  String(format: "drop %.3f, crackle %.3f", on.drop, on.crackle))
            check("waiting: no record noise with the warm-up beat off", off.drop < 0.002 && off.crackle < 0.002,
                  String(format: "%.4f / %.4f", off.drop, off.crackle))
            check("the record noise stops when LIVE is pressed", on.after < 0.002, String(format: "%.4f", on.after))
        }

        // After a drop on time the warm-up beat carries on under the song for two bars, fading, then stops
        do {
            let f = ScratchEngine(sampleRate: sr, seconds: 10)
            var inL = [Float](repeating: 0, count: 512)
            var oL = inL, oR = inL
            var ph = 0.0
            var hits: [Float] = []   // Loudest output in each half beat (0.25 s), the song itself kept very quiet
            func feed(_ seconds: Double) {
                var top: Float = 0, count = 0
                for _ in 0..<Int(seconds * sr / 512) {
                    for i in 0..<512 { inL[i] = Float(sin(ph) * 0.001); ph += 2 * .pi * 220 / sr }
                    f.renderOffline(input: &inL, frames: 512, outputL: &oL, outputR: &oR)
                    top = max(top, oL.map(abs).max() ?? 0); count += 512
                    if Double(count) >= 0.25 * sr { hits.append(top); top = 0; count = 0 }
                }
            }
            f.mixLagSeconds = 3
            f.mixMode = true
            feed(0.05)
            f.grooveBeat = 0.5 * sr
            f.grooveDrop = f.a.playhead + 3 * sr
            f.grooveFrom = Double(f.a.writeIndex)
            f.grooveOn = true
            feed(2.95)
            hits = []
            feed(5)   // The drop, two bars (4 s) of tail, and a second after
            let tail = Array(hits.prefix(16)), after = Array(hits.suffix(4))
            let early = tail.prefix(4).max() ?? 0, late = tail.suffix(4).max() ?? 0
            check("warm-up beat: two bars under the song after the drop, fading", f.a.motorRunning && early > 0.05 && late < early * 0.5,
                  String(format: "first beats %.2f, last beats %.2f", early, late))
            check("warm-up beat: silent after its tail", (after.max() ?? 1) < 0.01 && !f.grooveTailing && f.activeDrums == 0,
                  String(format: "%.3f", after.max() ?? 1))
        }

        // The warm-up beat in the model: once the beat is known, Deck A waits on a beat and the groove plays; PLAY stops it
        MainActor.assumeIsolated {
            let m = DeckModel()
            let saved = m.warmUpBeat
            m.warmUpBeat = true
            m.loadPreview(seconds: 40)
            m.engine?.mixLagSeconds = 25
            m.mixMode = true
            m.feedPreview(SelfTest.drumLoop(bpm: 124, seconds: 14, sampleRate: 48_000))
            let deadline = Date().addingTimeInterval(3)
            while m.mix.bpm[0] == nil && Date() < deadline {
                RunLoop.main.run(until: Date().addingTimeInterval(0.05))
                m.feedPreview(SelfTest.drumLoop(bpm: 124, seconds: 0.05, sampleRate: 48_000))
            }
            m.feedPreview(SelfTest.drumLoop(bpm: 124, seconds: 0.2, sampleRate: 48_000))
            let phase = m.beatPhase(.a) ?? 0.5
            check("warm-up beat: Deck A waits on a beat and the groove is on", m.engine?.grooveOn == true && min(phase, 1 - phase) < 0.01,
                  String(format: "phase %.3f", phase))
            // Its level: about 6 dB under the song's opening (here the drum loop that has been playing)
            if let e = m.engine, let grid = m.beatGridForTests(0) {
                let start = e.a.playhead
                let opening = DeckModel.openingLoudness(e.heardMono(from: Int64(start), count: Int(min(32 * grid.period, Double(e.a.writeIndex) - start))),
                                                        sampleRate: e.sampleRate)
                let ratio = e.grooveLevel * e.grooveBarLoudness(beat: grid.period) / (opening?.loudness ?? 1)
                check("warm-up beat: about 4 dB under how loud the song's opening sounds", abs(ratio - 0.63) < 0.05,
                      String(format: "%.2f of the song (level %.2f)", ratio, e.grooveLevel))
            }
            m.toggleMotor(.a)
            m.feedPreview(SelfTest.drumLoop(bpm: 124, seconds: 1, sampleRate: 48_000))
            check("warm-up beat stops when PLAY is pressed", m.engine?.grooveOn == false && m.engine?.activeDrums == 0 && m.a.motorRunning)
            m.warmUpBeat = saved
            m.stop()
        }

        // The warm-up record on Deck B: what it does as the wait begins, ends on time, or is cut short
        do {
            typealias Scene = WarmUpRecord.Scene
            let t0 = Date(timeIntervalSinceReferenceDate: 0)
            /// Looks at the scene 20 times a second, as the app does
            func play(_ r: WarmUpRecord?, from: Double, to: Double, _ scene: Scene) -> WarmUpRecord? {
                var r = r
                for i in Int((from * 20).rounded())..<Int((to * 20).rounded()) { r = WarmUpRecord.next(r, scene, at: t0 + Double(i) / 20) }
                return r
            }
            func endedAt(_ r: WarmUpRecord?) -> Double { r?.ended.map { $0.timeIntervalSince(t0) } ?? -1 }
            let wait = Scene(waiting: true)
            let start = play(nil, from: 0, to: 0.1, wait), turning = play(start, from: 0.1, to: 10, wait)
            check("warm-up record: the arm hops onto it as the wait begins", start?.armUp == true && turning?.armUp == false && turning?.ended == nil)
            let speed = ((turning?.turns(at: t0 + 9) ?? 0) - (turning?.turns(at: t0 + 7.2) ?? 0))
            check("warm-up record: it turns at 33⅓ rpm", abs(speed - 1) < 0.001, String(format: "%.3f turns in 1.8 s", speed))
            let tail = play(turning, from: 10, to: 14, Scene(onTime: true, tailing: true))
            let over = play(tail, from: 14, to: 14.2, Scene(onTime: true))
            check("warm-up record: it turns on until the drums have died away", tail?.ended == nil && abs(endedAt(over) - 14) < 0.01 && over?.armUp == true)
            let still = (over?.turns(at: t0 + 20) ?? 0) - (over?.turns(at: t0 + 15.31) ?? 1)
            check("warm-up record: it runs down, then Deck B's own record shows", still == 0 && play(over, from: 14.2, to: 15.25, Scene(onTime: true)) != nil
                  && play(over, from: 14.2, to: 15.4, Scene(onTime: true)) == nil)
            let quiet = play(turning, from: 10, to: 12, Scene(onTime: true))
            check("warm-up record: without drums it stops a second after Deck A comes in", abs(endedAt(quiet) - 11) < 0.06, String(format: "%.2f", endedAt(quiet)))
            check("warm-up record: PLAY or LIVE on Deck A ends it at once", abs(endedAt(play(turning, from: 10, to: 10.2, Scene())) - 10) < 0.01)
            check("warm-up record: Deck B wanted for its song takes it off", play(turning, from: 10, to: 10.05, Scene(waiting: true, taken: true)) == nil)
        }
        MainActor.assumeIsolated {
            let m = DeckModel()
            let saved = m.warmUpBeat
            m.warmUpBeat = true
            m.loadWaitingPreview(heard: 5)
            check("warm-up record: on Deck B while Deck A waits", m.mix.building != nil && m.warmUp != nil && m.warmUp?.ended == nil && !m.b.motorRunning)
            m.setTouch(.b, true); m.setTouch(.b, false)
            m.renderPreview(blocks: 4)
            check("warm-up record: a touch leaves it on while Deck B has no song", m.warmUp != nil)
            m.renderPreview(blocks: 150, silent: true)
            m.renderPreview(blocks: 400)
            m.renderPreview(blocks: 4)   // Deck B is parked at the song now
            check("warm-up record: it stays on when the next song arrives", m.mix.nextReady[1] && m.warmUp != nil && m.warmUp?.ended == nil,
                  "next ready \(m.mix.nextReady[1]), on \(m.warmUp != nil)")
            m.setTouch(.b, true); m.setTouch(.b, false)
            m.renderPreview(blocks: 4)
            check("warm-up record: then a touch takes it off, for the rest of the wait", m.warmUp == nil && m.mix.building != nil)
            m.stop()
            m.loadWaitingPreview(heard: 5)
            m.warmUpBeat = false
            m.renderPreview(blocks: 4)
            check("warm-up record: over when the warm-up beat is switched off", m.warmUp?.ended != nil)
            m.warmUpBeat = true
            m.renderPreview(blocks: 4)
            let again = m.warmUp != nil && m.warmUp?.ended == nil
            m.mixMode = false
            m.renderPreview(blocks: 4)
            check("warm-up record: back when it is switched on, gone in SCRATCH", again && m.warmUp == nil)
            m.mixMode = true
            m.stop()
            check("warm-up record: gone when capturing stops", m.warmUp == nil)
            m.warmUpBeat = false
            m.loadWaitingPreview(heard: 5)
            check("warm-up record: none with the warm-up beat off", m.warmUp == nil && m.mix.building != nil)
            m.stop()
            m.warmUpBeat = saved
        }

        // The mixer's waveform has the audio around the playhead, with a long buffer as in the app
        MainActor.assumeIsolated {
            // A player turned right down (its volume comes before the tap) still draws a full-height waveform
            for (seconds, level) in [(10.0, Float(1)), (240.0, 1), (240.0, 0.03)] {
                let m = DeckModel()
                m.loadPreview(seconds: seconds)
                m.feedPreview(SelfTest.drumLoop(bpm: 124, seconds: 20, sampleRate: 48_000).map { $0 * level })
                var found: [Float] = []
                if let lane = m.waveLane(.a), !m.wavePeaks.isEmpty {
                    let bin = Double(m.waveBinFrames), reference = m.waveReference(lane)
                    // The tallest line in each half second over the last two
                    for part in 0..<4 {
                        var top: Float = 0
                        var f = lane.position - Double(part + 1) * 0.5 * m.sampleRate
                        while f < lane.position - Double(part) * 0.5 * m.sampleRate {
                            if f >= lane.oldest { top = max(top, m.wavePeaks[Int(f / bin) % m.wavePeaks.count]) }
                            f += bin
                        }
                        found.append(top / reference)
                    }
                }
                check("the waveform draws the audio behind the playhead (\(Int(seconds)) s buffer, level \(level))",
                      (found.min() ?? 0) > 0.5, "heights \(found.map { String(format: "%.2f", $0) })")
                m.stop()
            }
        }

        // Volume fader keys: W / S for Deck A, ↑ / ↓ for Deck B, like the crossfader keys
        MainActor.assumeIsolated {
            let m = DeckModel()
            m.loadPreview(mix: true)
            @MainActor func key(_ code: UInt16, _ down: Bool, shift: Bool = false) { _ = m.handleKey(code: code, down: down, shift: shift, isRepeat: false) }
            key(1, true)
            let held = m.gainOverride[0], heldEngine = m.engine?.a.gain
            key(1, false)
            check("holding S takes Deck A's fader a step down, and back on release",
                  held == 0.75 && heldEngine == 0.75 && m.gainOverride[0] == nil && m.engine?.a.gain == 1 && m.gainA == 1,
                  "held \(String(describing: held)), after \(String(describing: m.gainOverride[0]))")
            key(1, true); key(1, false); key(1, true)
            let silent = m.gainOverride[0]
            key(1, false)
            key(13, true); key(13, false); key(13, true)
            let top = m.gainOverride[0]
            key(13, false)
            check("S twice quickly silences Deck A; W twice, the top", silent == 0 && top == 1.5,
                  "\(String(describing: silent)) / \(String(describing: top))")
            key(126, true); key(125, true)
            let both = m.gainOverride[1]
            key(126, false); key(125, false)
            check("↑ and ↓ held together: Deck B at unity, Deck A untouched",
                  both == 1 && m.gainOverride[0] == nil && m.gainOverride[1] == nil)
            key(125, true, shift: true); key(125, false, shift: true)
            key(13, true, shift: true); key(13, false, shift: true)
            check("Shift moves the fader itself a step", m.gainB == 0.75 && m.gainA == 1.25 && m.engine?.b.gain == 0.75,
                  "A \(m.gainA), B \(m.gainB)")
            let slips = (m.slipA, m.slipB)
            key(14, true); key(14, false)
            check("E toggles slip", (m.slipA, m.slipB) != slips)
            m.stop()
        }

        // The drum machine (DRUM, outside MIX). Deck A isn't moving (no sound comes in), so it runs on its own
        // clock from frame 0 at 120 BPM: a beat is 24000 frames, a sixteenth 6000, a bar 96000.
        do {
            let f = ScratchEngine(sampleRate: sr, seconds: 10)
            f.drumMode = true
            var inL = [Float](repeating: 0, count: 512)
            var oL = inL, oR = inL
            var clock = 0
            func blocks(until frame: Int) {
                while clock + 512 <= frame {
                    f.renderOffline(input: &inL, frames: 512, outputL: &oL, outputR: &oR)
                    clock += 512
                }
            }
            func hits() -> [Int] { (0..<4).map { f.padHits[$0] } }
            func since(_ before: [Int]) -> [Int] { zip(hits(), before).map { $0 - $1 } }
            func pad(_ k: Int) { f.b.cueTrigger[k] += 1 }

            // BEAT: kick on the beats, hats between, claps on 2 and 4
            blocks(until: 96_000)
            var before = hits()
            f.beatOn = true
            blocks(until: 2 * 96_000)
            check("BEAT: a bar of four kicks, four hi-hats and two claps", since(before) == [4, 0, 4, 2], "\(since(before))")
            // It follows the tempo: 150 BPM, a beat of 19200 frames, four kicks in 76800
            f.drumBeat = 0.4 * sr
            f.drumOrigin = Double(clock)
            before = hits()
            blocks(until: clock + 76_800)
            check("BEAT follows the tempo", since(before)[0] == 4, "\(since(before)[0]) kicks in a bar at 150 BPM")
            f.beatOn = false
            f.drumBeat = 0
            f.drumOrigin = 0
            blocks(until: 4 * 96_000)

            // A pad hit goes onto Deck B's platter, to scratch; DRUM off gives back the clip
            let clip = f.b.loadedSlot
            pad(0)
            blocks(until: clock + 1024)
            check("a drum pad puts its drum on Deck B's platter, standing still", f.b.loadedSlot == Deck.drumSlot && !f.b.motorRunning)

            // LOOP: armed, it records from the next bar; hits go in on the nearest sixteenth
            f.loopRequests += 1
            blocks(until: clock + 1024)
            let armed = f.loopState
            blocks(until: 5 * 96_000 + 1024)
            let recording = f.loopState
            blocks(until: 5 * 96_000 + 4 * 6000 + 1500)    // Just after the 5th sixteenth
            pad(1)
            blocks(until: 5 * 96_000 + 9 * 6000 - 2000)    // Just before the 10th
            pad(0)
            blocks(until: 5 * 96_000 + 9 * 6000 + 3000)
            let early = since(before)
            _ = early
            check("LOOP: armed, then recording from the next bar", armed == 1 && recording == 2, "\(armed), \(recording)")
            check("LOOP: hits land on the nearest sixteenth", f.loopPattern[4] == 2 && f.loopPattern[9] == 1,
                  "step 5: \(f.loopPattern[4]), step 10: \(f.loopPattern[9])")
            blocks(until: 6 * 96_000 + 1024)
            check("LOOP: after a bar it plays", f.loopState == 3)
            before = hits()
            blocks(until: 7 * 96_000)
            check("LOOP: the bar plays back what was hit", since(before) == [1, 1, 0, 0], "\(since(before))")
            // Overdub: a hat on the 13th sixteenth, heard in the next bar too
            blocks(until: 7 * 96_000 + 12 * 6000 + 500)
            pad(2)
            blocks(until: 8 * 96_000)
            before = hits()
            blocks(until: 9 * 96_000)
            check("LOOP: hits while it plays are added", since(before) == [1, 1, 1, 0], "\(since(before))")
            // Stop, play again, clear
            f.loopRequests += 1
            before = hits()
            blocks(until: 10 * 96_000)
            let stopped = since(before)
            f.loopRequests += 1
            before = hits()
            blocks(until: 11 * 96_000)
            let again = since(before)
            check("LOOP: press to stop, again to play the same bar", stopped == [0, 0, 0, 0] && again == [1, 1, 1, 0], "\(stopped) \(again)")
            f.loopClears += 1
            before = hits()
            blocks(until: 12 * 96_000)
            check("LOOP: Shift-click clears it", since(before) == [0, 0, 0, 0] && f.loopState == 0 && (0..<16).allSatisfy { f.loopPattern[$0] == 0 })

            // ROLL: the last pad, every eighth while held
            pad(3)
            blocks(until: 12 * 96_000 + 1024)
            before = hits()
            f.rollHeld = true
            f.rollDivision = 2
            blocks(until: 13 * 96_000)
            f.rollHeld = false
            check("ROLL repeats the last pad every eighth", since(before) == [0, 0, 0, 7], "\(since(before))")   // Eighths 2…8 of the bar (it started just after the 1st)

            // TUNE: an octave up plays the kick twice as fast, so it is over sooner
            blocks(until: 14 * 96_000)
            f.drumTune = 12
            pad(0)
            blocks(until: clock + Int(0.4 * sr))
            let shortKick = f.activeDrums
            f.drumTune = 0
            blocks(until: 15 * 96_000)
            pad(0)
            blocks(until: clock + Int(0.4 * sr))
            check("TUNE: an octave up, the kick is over in half the time", shortKick == 0 && f.activeDrums == 1, "\(shortKick) / \(f.activeDrums)")

            f.drumMode = false
            blocks(until: clock + 4096)
            check("DRUM off: Deck B gets its clip back", f.b.loadedSlot == clip, "slot \(f.b.loadedSlot)")
        }

        // MIX, waiting for the delay: the first BPM comes once about 6 s of the song are in
        MainActor.assumeIsolated {
            let m = DeckModel()
            m.loadPreview(seconds: 40)
            m.engine?.mixLagSeconds = 25
            m.mixMode = true
            m.feedPreview(SelfTest.drumLoop(bpm: 124, seconds: 7, sampleRate: 48_000))
            let deadline = Date().addingTimeInterval(3)
            while m.mix.bpm[0] == nil && Date() < deadline {
                RunLoop.main.run(until: Date().addingTimeInterval(0.05))
                m.feedPreview(SelfTest.drumLoop(bpm: 124, seconds: 0.05, sampleRate: 48_000))
            }
            check("waiting in MIX: the BPM is found within about 7 s of the song", m.mix.building != nil && abs((m.mix.bpm[0] ?? 0) - 124) < 0.5,
                  String(format: "%.2f BPM, still building: %@", m.mix.bpm[0] ?? -1, m.mix.building == nil ? "no" : "yes"))
            m.stop()
        }

        // SCRATCH: Deck A's tempo is worked out too, and PITCH up catches up with live, then goes back to 0
        MainActor.assumeIsolated {
            let m = DeckModel()
            m.loadPreview(seconds: 40)
            m.feedPreview(SelfTest.drumLoop(bpm: 124, seconds: 14, sampleRate: 48_000))
            let deadline = Date().addingTimeInterval(3)
            while m.mix.bpm[0] == nil && Date() < deadline {
                RunLoop.main.run(until: Date().addingTimeInterval(0.05))
                m.feedPreview(SelfTest.drumLoop(bpm: 124, seconds: 0.05, sampleRate: 48_000))
            }
            check("SCRATCH: Deck A's BPM is worked out", !m.mixMode && abs((m.mix.bpm[0] ?? 0) - 124) < 0.5,
                  String(format: "%.2f", m.mix.bpm[0] ?? -1))
            check("SCRATCH: the drum machine follows Deck A's beat", abs((m.engine?.drumBeat ?? 0) - 48_000 * 60 / 124) < 30,
                  String(format: "%.0f frames a beat", m.engine?.drumBeat ?? -1))
            if let a = m.engine?.a {   // Half a second behind live
                a.seekTarget = Double(a.writeIndex) - 0.5 * 48_000
                a.seekRequests += 1
            }
            m.feedPreview(SelfTest.drumLoop(bpm: 124, seconds: 0.2, sampleRate: 48_000))
            let behind = m.status(.a).following == false
            m.scratchPitch[0] = 8
            m.feedPreview(SelfTest.drumLoop(bpm: 124, seconds: 10, sampleRate: 48_000))
            check("SCRATCH: PITCH up catches up with live, then goes back to 0",
                  behind && m.status(.a).following && m.scratchPitch[0] == 0,
                  "following \(m.status(.a).following), pitch \(m.scratchPitch[0])")
            m.stop()
        }

        // Every key the panel answers to is on the shortcuts page
        MainActor.assumeIsolated {
            let m = DeckModel()
            m.loadPreview(mix: true)
            var missing: [UInt16] = []
            for code in UInt16(0)..<128 where code != 53 {
                for shift in [false, true] {
                    if m.handleKey(code: code, down: true, shift: shift, isRepeat: false) && !Shortcuts.codes.contains(code) {
                        missing.append(code)
                    }
                    _ = m.handleKey(code: code, down: false, shift: shift, isRepeat: false)
                }
            }
            check("every handled key is on the shortcuts page", missing.isEmpty, "missing key codes \(Set(missing).sorted())")
            m.stop()
        }

        // A song's own low end: a drum loop has one, a high tone doesn't
        do {
            let drums = DeckModel.openingLoudness(SelfTest.drumLoop(bpm: 124, seconds: 4, sampleRate: sr), sampleRate: sr)
            let tone = DeckModel.openingLoudness((0..<Int(4 * sr)).map { Float(sin(Double($0) * 2 * .pi * 660 / sr) * 0.5) }, sampleRate: sr)
            check("the warm-up kick gives way to a song's own low end, not to a high tone",
                  (drums?.lowShare ?? 0) > DeckModel.ownLowEnd && (tone?.lowShare ?? 1) < DeckModel.ownLowEnd,
                  String(format: "drums %.2f, tone %.2f", drums?.lowShare ?? -1, tone?.lowShare ?? -1))
        }

        sandChecks(check)
        effectChecks(check)
        scratchChecks(check)
        tempoChecks(check)

        print(failures == 0 ? "All engine checks passed." : "\(failures) engine check(s) failed.")
        return failures == 0
    }

    /// A drum loop for the tempo checks: kick on every beat, snare on 2 and 4, hi-hat on the off-beats (swung if
    /// `swing`, at 2/3 of the beat), over a quiet held chord, with timing jitter and noise if asked for
    static func drumLoop(bpm: Double, seconds: Double, sampleRate sr: Double, swing: Bool = false,
                         jitter: Double = 0, noise: Float = 0, firstBeat: Double = 0.3) -> [Float] {
        let count = Int(seconds * sr)
        var out = [Float](repeating: 0, count: count)
        var seed: UInt64 = 0x9E3779B97F4A7C15
        func random() -> Double {   // Repeatable, so the check is the same every run
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return Double(seed >> 11) / Double(1 << 53)
        }
        func hit(at t: Double, length: Double, _ voice: (Double) -> Double) {
            let start = Int(t * sr)
            for i in 0..<Int(length * sr) where start + i >= 0 && start + i < count {
                out[start + i] += Float(voice(Double(i) / sr))
            }
        }
        let beat = 60 / bpm
        var k = 0
        while firstBeat + Double(k) * beat < seconds {
            let t = firstBeat + Double(k) * beat + (random() - 0.5) * 2 * jitter
            hit(at: t, length: 0.25) { x in sin(2 * .pi * (50 + 60 * exp(-x * 30)) * x) * exp(-x * 14) * 0.8 }   // Kick
            if k % 2 == 1 { hit(at: t, length: 0.18) { x in (random() * 2 - 1) * exp(-x * 22) * 0.45 } }          // Snare
            let off = t + beat * (swing ? 2.0 / 3 : 0.5)
            hit(at: off, length: 0.05) { x in (random() * 2 - 1) * exp(-x * 90) * 0.25 }                          // Hat
            k += 1
        }
        for i in 0..<count {
            let x = Double(i) / sr
            out[i] += Float((sin(2 * .pi * 220 * x) + sin(2 * .pi * 277.2 * x) + sin(2 * .pi * 329.6 * x)) * 0.04)
            if noise > 0 { out[i] += Float(random() * 2 - 1) * noise }
        }
        return out
    }

    static func sandChecks(_ check: (String, Bool, String) -> Void) {
        let whole = Sand(), bit = Sand()
        var fault: String?
        for k in 1...1200 {   // As the deck draws it, a few frames at a time
            bit.advance(to: Double(k) * 0.05, of: 60)
            if fault == nil { fault = bit.fault() }
        }
        let t0 = Date()
        whole.advance(to: 60, of: 60)
        let took = Date().timeIntervalSince(t0) * 1000
        check("the hourglass's sand all runs through", fault == nil && bit.above == 0 && bit.count > 50,
              fault ?? "\(bit.above) of \(bit.count) grains still above")
        check("a deck opened late has the same sand", whole.lampsAtEnd() == bit.lampsAtEnd(), String(format: "%.0f ms for the whole minute", took))
        whole.advance(to: 5, of: 60)
        let five = whole.above
        whole.advance(to: 30, of: 60)
        let half = Double(whole.above) / Double(whole.count)
        check("the hourglass starts again with the next wait", five >= whole.count * 85 / 100, "\(five) of \(whole.count) grains above after 5 s")
        check("halfway through, half the sand is below", abs(half - 0.5) < 0.05, String(format: "%.0f%% above", half * 100))
        whole.advance(to: 58.5, of: 60)
        check("the last grain is through before the end", whole.above == 0, "\(whole.above) above 1.5 s before it")

        // The hourglass shows on any cover: its glass a step darker than what is around it, and never black
        func cover(_ level: CGFloat, _ blob: CGFloat) -> NSImage {
            NSImage(size: NSSize(width: 60, height: 60), flipped: false) { r in
                NSColor(srgbRed: level, green: level, blue: level, alpha: 1).setFill(); r.fill()
                NSColor(srgbRed: blob, green: level, blue: level, alpha: 1).setFill()
                NSRect(x: 0, y: 0, width: 30, height: 60).fill()
                return true
            }
        }
        for (name, art) in [("very dark", cover(0.02, 0.12)), ("very bright", cover(0.97, 0.8)), ("missing", nil)] as [(String, NSImage?)] {
            let colors = Mosaic.colors(of: art)
            func light(_ around: Bool) -> [Double] {
                WaitingRecord.lamps.filter { $0.around == around }.map { (lamp: WaitingRecord.Lamp) -> Double in
                    let c = colors[lamp.k]
                    return 0.2126 * c[0] + 0.7152 * c[1] + 0.0722 * c[2]
                }
            }
            let out = light(true), glass = light(false)
            let a = out.reduce(0, +) / Double(out.count), b = glass.reduce(0, +) / Double(glass.count)
            check("the hourglass shows on a \(name) cover", b > 6 && a > b * 1.6 && (out.max() ?? 255) < 140, String(format: "around %.0f, glass %.0f of 255", a, b))
        }
        let red = Mosaic.colors(of: cover(0.1, 0.9))
        let left = red[Sand.index(-8, 0)], right = red[Sand.index(8, 0)]
        check("the lamps have the cover's colors, the right way round", left[0] > left[1] * 1.5 && abs(right[0] - right[1]) < 2, "")
    }

    /// The moving mosaics on the covers, drawn 30 times a second
    static func effectChecks(_ check: (String, Bool, String) -> Void) {
        typealias Scene = CoverEffects.Scene
        let lamps = WaitingRecord.lamps
        var t = 0.0
        func run(_ fx: CoverEffects, _ seconds: Double, _ s: inout Scene, each: (Double) -> Void = { _ in }) {
            for _ in 0..<Int((seconds * 30).rounded()) {
                t += 1.0 / 30
                s.turned += s.speed / 30 / 1.8
                fx.advance(to: t, s)
                each(t)
            }
        }
        func angle(_ l: WaitingRecord.Lamp) -> Double {   // Clockwise from the needle, -π…π
            let x = atan2(Double(l.j), Double(l.i)) - CoverEffects.needle
            return atan2(sin(x), cos(x))
        }

        // Filter: left covers from the top, right from the bottom, and the more it is turned the more
        var shares: [Double] = [], form = true, mirrored = true
        for w in [0.1, 0.3, 0.6, 1.0] {
            let left = CoverEffects(), right = CoverEffects()
            var a = Scene(filter: -w), b = Scene(filter: w)
            run(left, 0.2, &a); run(right, 0.2, &b)
            shares.append(Double(lamps.filter { left.covered[$0.k] }.count) / Double(lamps.count))
            let clear = lamps.filter { !left.covered[$0.k] }.map(\.j).min() ?? 12, under = lamps.filter { left.covered[$0.k] }.map(\.j).max() ?? -12
            form = form && under < clear
            mirrored = mirrored && lamps.allSatisfy { left.covered[$0.k] == right.covered[Sand.index($0.i, -$0.j)] }
        }
        check("filter: to the left the mosaic comes from the top, to the right from the bottom", form && mirrored, "")
        check("filter: the more it is turned, the more is covered", zip(shares, shares.dropFirst()).allSatisfy { $0 < $1 } && shares[0] > 0 && shares[3] < 0.85,
              shares.map { String(format: "%.0f%%", $0 * 100) }.joined(separator: " "))
        let knob = CoverEffects()
        var s = Scene(speed: 1, peak: 0.5, filter: 0.015)
        run(knob, 0.3, &s)
        check("filter: nothing at the middle of the knob", knob.isDark, "")
        s.filter = -0.5
        var shapes = Set<[Bool]>()
        run(knob, 1, &s) { _ in shapes.insert(knob.covered) }
        let lively = shapes.count
        s.peak = 0; s.speed = 0; shapes = []
        run(knob, 1, &s) { _ in shapes.insert(knob.covered) }
        check("filter: its edge moves with the sound and rests without it", lively >= 8 && shapes.count == 1, "\(lively) shapes in a second, \(shapes.count) at rest")
        s.filter = 0
        run(knob, 0.3, &s)
        check("filter: back at the middle, the cover is whole", knob.isDark, "")

        // Echo: a stab, then its repeats
        let echo = CoverEffects()
        s = Scene(speed: 1, peak: 0.5, echoMix: 0.6, echoFeedback: 0.6, echoTime: 0.4)
        let began = t
        run(echo, 0.1, &s)
        s.peak = 0
        var births: [Double: Double] = [:]
        run(echo, CoverEffects.tail(time: 0.4, feedback: 0.6) + 1.5, &s) { _ in
            for (at, how) in zip(echo.ringTimes, echo.ringStrengths) { births[at] = how }
        }
        let times = births.keys.sorted()
        let onTime = times.enumerated().allSatisfy { abs($1 - times[0] - Double($0) * 0.4) < 0.002 && abs(times[0] - began - 0.4) < 0.1 }
        let weaker = zip(times, times.dropFirst()).allSatisfy { abs(births[$1]! / births[$0]! - 0.6) < 0.01 }
        check("echo: a ring for each repeat, in time and as much weaker", times.count == 7 && onTime && weaker, "\(times.count) rings")
        check("echo: dark once it has died away", echo.isDark, "")
        s.peak = 0.5
        run(echo, 1.5, &s)
        let on = !echo.isDark
        s.echoMix = 0
        run(echo, 1.2, &s)
        check("echo: gone with the knob", on && echo.isDark, "")

        // Scratching: the light lies where the hand has taken the record
        var ahead: [Double] = []
        for speed in [1.5, -1.5] {
            let hand = CoverEffects()
            s = Scene(speed: speed, touching: true, peak: 0.5)
            run(hand, 0.3, &s)
            func sum(_ side: (Double) -> Bool) -> Double { lamps.filter { hypot(Double($0.i), Double($0.j)) > 3 && side(angle($0)) }.reduce(0) { $0 + hand.light[$1.k] } }
            let after = sum { $0 > 0.2 && $0 < 1 }, before = sum { $0 < -0.2 && $0 > -1 }
            ahead.append((after - before) / max(after + before, 0.001))
            s.speed = 0   // The hand rests on the record
            run(hand, 1.5, &s)
            check("scratching \(speed > 0 ? "forward" : "back"): a still hand leaves the cover clear", hand.isDark, "")
        }
        check("scratching: the light goes the way of the hand", ahead[0] > 0.9 && ahead[1] < -0.9, String(format: "%.2f forward, %.2f back", ahead[0], ahead[1]))

        // A trackpad moves the record in steps: every other picture finds it standing still and silent
        let steps = CoverEffects()
        s = Scene(touching: true)
        var dimmest = 1.0
        for k in 0..<20 {
            s.peak = k % 2 == 0 ? 0.5 : 0
            if k % 2 == 0 { s.turned += 3.0 / 30 / 1.8 }
            run(steps, 1.0 / 30, &s) { _ in if k > 6 { dimmest = min(dimmest, steps.light.max() ?? 0) } }
        }
        check("scratching: the light holds between a trackpad's steps", dimmest > 0.8, String(format: "%.2f at the dimmest", dimmest))

        // Spin: two arms, as far round as each other, and dark when the record stops
        let spin = CoverEffects()
        s = Scene(speed: -20, spinning: true, peak: 0.5)
        var arms = false, peak = 0.0
        for _ in 0..<40 {
            let speed = s.speed
            run(spin, 1.0 / 30, &s) { _ in
                peak = max(peak, spin.fade)
                if speed > -3 && speed < -2 {
                    arms = lamps.contains { spin.light[$0.k] > 0.3 } && lamps.allSatisfy { abs(spin.light[$0.k] - spin.light[Sand.index(-$0.i, -$0.j)]) < 0.05 }
                }
            }
            s.speed *= exp(-1 / 30 / 0.116)
            if s.speed > -0.02 { s.speed = 0; s.spinning = false }
        }
        check("Spin: two arms, and nothing left when the record stops", arms && peak > 0.8 && spin.isDark, String(format: "mosaic at %.0f%%", peak * 100))

        let calm = CoverEffects()
        s = Scene(speed: -20, touching: true, spinning: true, peak: 0.5, echoMix: 0.6, reduceMotion: true)
        run(calm, 1, &s)
        check("Reduce Motion: no light from the hand, Spin or the echo", calm.isDark, "")
    }

    /// The record under a hand: the hand's position arrives in steps, and the record should still turn evenly
    static func scratchChecks(_ check: (String, Bool, String) -> Void) {
        let sr = 48_000.0, n = 128

        /// Plays a tone, then drags the record backward at a steady `speed`, with `rate` updates a second.
        /// Returns the slowest and fastest the record turned (as a share of the hand's speed) and the loudest output.
        func drag(speed: Double, rate: Double, tone: Double) -> (slow: Double, fast: Double, peak: Float) {
            let e = ScratchEngine(sampleRate: sr, seconds: 12)
            var input = [Float](repeating: 0, count: n), outL = input, outR = input
            var phase = 0.0, frame = 0, nextUpdate = 0.0
            var slow = Double.infinity, fast = 0.0, peak: Float = 0
            let touchAt = Int(6 * sr), measureFrom = Int(6.4 * sr), end = Int(7.4 * sr)
            while frame < end {
                for i in 0..<n { input[i] = Float(sin(phase) * 0.5); phase += 2 * .pi * tone / sr }
                if frame >= touchAt {
                    if !e.a.touching { e.a.touching = true; nextUpdate = Double(frame) }
                    while nextUpdate <= Double(frame) {
                        e.a.gestureAccum -= speed * sr / rate
                        nextUpdate += sr / rate
                    }
                }
                e.renderOffline(input: &input, frames: n, outputL: &outL, outputR: &outR)
                frame += n
                if frame > measureFrom {
                    slow = min(slow, -e.a.velocity / speed); fast = max(fast, -e.a.velocity / speed)
                    for i in 0..<n { peak = max(peak, abs(outL[i])) }
                }
            }
            return (slow, fast, peak)
        }
        for rate in [60.0, 120] {
            let d = drag(speed: 1, rate: rate, tone: 440)
            check("a steady hand turns the record evenly, at \(Int(rate)) updates a second", d.slow > 0.75 && d.fast < 1.25,
                  String(format: "%.2f to %.2f of the hand's speed", d.slow, d.fast))
        }
        let high = drag(speed: 3, rate: 120, tone: 12_000).peak
        check("a fast scratch leaves out what would fold back as noise", high < 0.02, String(format: "peak %.4f", high))
        let slowPeak = drag(speed: 0.3, rate: 120, tone: 1_000).peak, fastPeak = drag(speed: 2, rate: 120, tone: 1_000).peak
        check("a slow scratch is quieter than a fast one", slowPeak < 0.4 && fastPeak > 0.55,
              String(format: "%.2f at 0.3x, %.2f at 2x", slowPeak, fastPeak))

        // At normal speed the cartridge changes nothing, right after a scratch included
        var c = Cartridge(sampleRate: sr)
        var worst: Float = 0
        for i in 0..<Int(sr) {
            let x = Float(sin(Double(i) * 0.05)) * 0.5
            let y = c.process(x, x, speed: i < 9_600 ? 2 : 1).0
            if i > 9_600 + 4_800 { worst = max(worst, abs(y - x)) }
        }
        check("the cartridge is flat at normal speed", worst < 1e-3, String(format: "off by %.6f", worst))
    }

    static func tempoChecks(_ check: (String, Bool, String) -> Void) {
        let sr = 44_100.0
        func octaveError(_ a: Double, _ b: Double) -> Double {   // Distance in BPM, allowing for ×2 / ÷2
            min(abs(a - b), abs(a - 2 * b), abs(a - b / 2))
        }
        for bpm in [90.0, 120, 123.4, 128, 140, 174] {
            let audio = drumLoop(bpm: bpm, seconds: 30, sampleRate: sr)
            let t0 = Date()
            let est = Tempo.estimate(audio, sampleRate: sr)
            let took = Date().timeIntervalSince(t0)
            let got = est?.bpm ?? 0
            let beatErr = est.map { e -> Double in
                let beats = (e.firstBeat - 0.3) / (60 / bpm)   // On any beat of the loop
                return abs(beats - beats.rounded()) * 60 / bpm
            } ?? 1
            // Drum and bass is as often heard half-time (87); either is right, the BPM key switches between them
            let tempoOK = bpm == 174 ? octaveError(got, bpm) < 0.3 : abs(got - bpm) < 0.3
            check("tempo of a \(bpm) BPM drum loop" + (bpm == 174 ? " (or half-time)" : ""), tempoOK && est?.confident == true && beatErr < 0.012,
                  String(format: "got %.2f, strength %.2f, beat off by %.0f ms, %.0f ms to analyse", got, est?.strength ?? 0, beatErr * 1000, took * 1000))
        }
        let swung = Tempo.estimate(drumLoop(bpm: 96, seconds: 30, sampleRate: sr, swing: true, jitter: 0.008, noise: 0.08), sampleRate: sr)
        check("tempo of a swung, loose, noisy 96 BPM loop", octaveError(swung?.bpm ?? 0, 96) < 0.5,
              String(format: "got %.2f, strength %.2f", swung?.bpm ?? 0, swung?.strength ?? 0))
        var seed: UInt32 = 1
        let noise = (0..<Int(20 * sr)).map { _ -> Float in seed = seed &* 1664525 &+ 1013904223; return Float(seed >> 8) / Float(1 << 24) - 0.5 }
        let none = Tempo.estimate(noise, sampleRate: sr)
        check("noise has no confident tempo", none?.confident != true, String(format: "strength %.2f", none?.strength ?? 0))
    }
}
