import Foundation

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
        var allFinite = true
        var maxAbs: Float = 0
        var failures = 0

        /// Runs `seconds` of audio and returns the peak of the last block
        @discardableResult
        func run(_ seconds: Double, amplitude: Double = 0.5) -> Float {
            var last: Float = 0
            for _ in 0..<max(1, Int(seconds * sr / Double(n))) {
                for i in 0..<n { input[i] = Float(sin(phase) * amplitude); phase += 2 * .pi * 440 / sr }
                e.renderOffline(input: &input, frames: n, outputL: &outL, outputR: &outR)
                last = 0
                for i in 0..<n {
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

        // Hold at the end instead of looping
        e.b.loop = false
        p = run(2.0)
        check("Deck B holds at the end when Loop is off", e.b.halted && p < 0.01, "peak \(p)")
        e.b.motorOn = true
        e.b.motorEpoch += 1
        p = run(0.3)
        check("Start replays a held sample from the top", !e.b.halted && p > 0.2, "peak \(p)")

        // Both decks at once on the scratch curve must stay inside the clipper
        e.b.loop = true
        e.crossfader = 0.5
        e.echoMix = 0.5
        run(2.0)
        check("output is always finite", allFinite)
        check("output never exceeds full scale", maxAbs <= 1.0, "max \(maxAbs)")

        print(failures == 0 ? "All engine checks passed." : "\(failures) engine check(s) failed.")
        return failures == 0
    }
}
