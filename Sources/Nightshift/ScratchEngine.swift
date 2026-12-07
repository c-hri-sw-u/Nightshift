import CoreAudio
import Foundation

/// Real-time scratch engine.
/// - Writes captured audio into a ring buffer (60 seconds by default)
/// - The playhead moves through the buffer driven by gestures or the motor and reads with cubic interpolation, so it can play forward, backward and at any speed
/// - A crossfader blends Live (dry passthrough) and Deck (playhead), followed by filter, echo and a soft clipper
///
/// Threading contract: the UI thread only writes the "UI → audio" fields, the audio thread only writes the "audio → UI" fields.
/// Each field has a single writer, and aligned 64-bit reads/writes don't tear on arm64/x86_64, so the prototype uses no locks.
final class ScratchEngine {
    static let maxBlock = 8192

    let sampleRate: Double
    let capacity: Int

    // MARK: UI → audio
    var touching = false          // Hand is on the record
    var gestureAccum: Double = 0  // Accumulated gesture travel in frames; only ever added to, never reset
    var motorOn = true            // Turntable motor (off = brake effect)
    var crossfader: Float = 1     // 0 = Live only, 1 = Deck only
    var scratchCurve = true       // true = hard-cut curve for scratching, false = smooth equal-power curve
    var cutHeld = false           // Held = cut the Deck (transformer)
    var filter: Float = 0         // -1…0 low-pass, 0…1 high-pass
    var echoMix: Float = 0
    var echoFeedback: Float = 0.45
    var echoTime: Double = 0.375  // seconds
    var masterGain: Float = 1
    var liveRequests = 0          // Each +1 = return to the live position
    var cueSetRequests = 0        // Each +1 = set the cue at the current position
    var cueJumpRequests = 0       // Each +1 = jump back to the cue

    // MARK: audio → UI
    private(set) var writeIndex: Int64 = 0
    private(set) var playhead: Double = 0
    private(set) var velocity: Double = 1
    private(set) var following = true   // true = playhead is locked to live (no delay)
    private(set) var cuePosition: Double = -1
    private(set) var peak: Float = 0

    /// Seconds behind live
    var lagSeconds: Double { following ? 0 : max(0, (Double(writeIndex) - playhead) / sampleRate) }
    var bufferedSeconds: Double { Double(min(writeIndex, Int64(capacity))) / sampleRate }

    // MARK: Buffer
    private let ringL: UnsafeMutablePointer<Float>
    private let ringR: UnsafeMutablePointer<Float>
    private let inL: UnsafeMutablePointer<Float>
    private let inR: UnsafeMutablePointer<Float>
    private let outL: UnsafeMutablePointer<Float>
    private let outR: UnsafeMutablePointer<Float>
    private let echoL: UnsafeMutablePointer<Float>
    private let echoR: UnsafeMutablePointer<Float>
    private let echoCap: Int
    private var echoW = 0

    // MARK: Audio-thread internal state
    private var wasTouching = false
    private var anchorPlay: Double = 0
    private var anchorAccum: Double = 0
    private var smoothTarget: Double = 0
    private var seenLive = 0, seenCueSet = 0, seenCueJump = 0
    private var xfOld: Double = 0
    private var xfLeft = 0
    private let xfLen = 384
    private var gLive: Float = 0
    private var gDeck: Float = 1
    private var bq = Biquad()

    // Smoothing coefficients
    private let kPos: Double     // Gesture position smoothing (two stages, ~4 ms each)
    private let kMotor: Double   // After release the motor pulls speed back to 1.0 (~50 ms)
    private let kBrake: Double   // Linear brake once the motor is off (stops in ~0.7 s)
    private let kGain: Float     // Fader gain smoothing (~3 ms, avoids clicks)

    init(sampleRate: Double, seconds: Double) {
        self.sampleRate = sampleRate
        capacity = Int(sampleRate * seconds)
        echoCap = Int(sampleRate * 2.5)
        func alloc(_ n: Int) -> UnsafeMutablePointer<Float> {
            let p = UnsafeMutablePointer<Float>.allocate(capacity: n)
            p.initialize(repeating: 0, count: n)
            return p
        }
        ringL = alloc(capacity); ringR = alloc(capacity)
        inL = alloc(Self.maxBlock); inR = alloc(Self.maxBlock)
        outL = alloc(Self.maxBlock); outR = alloc(Self.maxBlock)
        echoL = alloc(echoCap); echoR = alloc(echoCap)
        kPos = 1 - exp(-1 / (0.004 * sampleRate))
        kMotor = 1 - exp(-1 / (0.05 * sampleRate))
        kBrake = 1 / (0.7 * sampleRate)
        kGain = Float(1 - exp(-1 / (0.003 * sampleRate)))
    }

    deinit {
        for p in [ringL, ringR, inL, inR, outL, outR, echoL, echoR] { p.deallocate() }
    }

    // MARK: IOProc entry point (real-time thread: no allocation, no locks)
    func render(input: UnsafeMutableAudioBufferListPointer, output: UnsafeMutableAudioBufferListPointer) {
        var n = 0
        if output.count > 0 {
            let b = output[0]
            if b.mNumberChannels > 0 { n = Int(b.mDataByteSize) / (4 * Int(b.mNumberChannels)) }
        }
        let inFrames = readInput(input)
        if n == 0 { n = inFrames }
        n = min(n, Self.maxBlock)
        guard n > 0 else { return }
        if inFrames < n {
            for i in inFrames..<n { inL[i] = 0; inR[i] = 0 }
        }
        process(n)
        writeOutput(output, frames: n)
    }

    /// The tap's stream comes last among the aggregate device's input streams (the output device's own inputs may precede it)
    private func readInput(_ list: UnsafeMutableAudioBufferListPointer) -> Int {
        let count = list.count
        guard count > 0 else { return 0 }
        let last = list[count - 1]
        let ch = Int(last.mNumberChannels)
        guard ch > 0, let data = last.mData else { return 0 }
        let p = data.assumingMemoryBound(to: Float.self)
        if ch >= 2 {
            let frames = min(Int(last.mDataByteSize) / (4 * ch), Self.maxBlock)
            for i in 0..<frames { inL[i] = p[i * ch]; inR[i] = p[i * ch + 1] }
            return frames
        }
        let frames = min(Int(last.mDataByteSize) / 4, Self.maxBlock)
        if count >= 2, list[count - 2].mNumberChannels == 1, let ld = list[count - 2].mData {
            let lp = ld.assumingMemoryBound(to: Float.self)
            for i in 0..<frames { inL[i] = lp[i]; inR[i] = p[i] }
        } else {
            for i in 0..<frames { inL[i] = p[i]; inR[i] = p[i] }
        }
        return frames
    }

    private func writeOutput(_ list: UnsafeMutableAudioBufferListPointer, frames n: Int) {
        for bi in 0..<list.count {
            let b = list[bi]
            guard let data = b.mData else { continue }
            memset(data, 0, Int(b.mDataByteSize))
            let ch = Int(b.mNumberChannels)
            guard ch > 0 else { continue }
            let p = data.assumingMemoryBound(to: Float.self)
            let m = min(n, Int(b.mDataByteSize) / (4 * ch))
            if ch >= 2 {
                if bi == 0 { for i in 0..<m { p[i * ch] = outL[i]; p[i * ch + 1] = outR[i] } }
            } else if bi == 0 {
                for i in 0..<m { p[i] = outL[i] }
            } else if bi == 1 {
                for i in 0..<m { p[i] = outR[i] }
            }
        }
    }

    @inline(__always)
    private func ringIndex(_ k: Int64) -> Int {
        let c = Int64(capacity)
        let r = k % c
        return Int(r < 0 ? r + c : r)
    }

    @inline(__always)
    private func hermite(_ xm1: Float, _ x0: Float, _ x1: Float, _ x2: Float, _ t: Float) -> Float {
        let c1 = 0.5 * (x1 - xm1)
        let c2 = xm1 - 2.5 * x0 + 2 * x1 - 0.5 * x2
        let c3 = 0.5 * (x2 - xm1) + 1.5 * (x0 - x1)
        return ((c3 * t + c2) * t + c1) * t + x0
    }

    @inline(__always)
    private func read(_ pos: Double) -> (Float, Float) {
        let base = floor(pos)
        let i = Int64(base)
        let t = Float(pos - base)
        let a = ringIndex(i - 1), b = ringIndex(i), c = ringIndex(i + 1), d = ringIndex(i + 2)
        return (hermite(ringL[a], ringL[b], ringL[c], ringL[d], t),
                hermite(ringR[a], ringR[b], ringR[c], ringR[d], t))
    }

    private func beginCrossfade(from position: Double) {
        xfOld = position
        xfLeft = xfLen
    }

    @inline(__always)
    private func softClip(_ x: Float) -> Float {
        let a = abs(x)
        if a <= 0.8 { return x }
        let y = 0.8 + 0.2 * tanhf((a - 0.8) / 0.2)
        return x < 0 ? -y : y
    }

    private func process(_ n: Int) {
        // 1. Write into the ring buffer
        var w = ringIndex(writeIndex)
        for i in 0..<n {
            ringL[w] = inL[i]; ringR[w] = inR[i]
            w += 1
            if w == capacity { w = 0 }
        }
        writeIndex += Int64(n)
        let blockStart = Double(writeIndex - Int64(n))
        let minPos = Double(writeIndex - Int64(capacity)) + 8

        // 2. Handle requests from the UI
        if liveRequests != seenLive {
            seenLive = liveRequests
            if !following { beginCrossfade(from: playhead) }
            following = true
            velocity = 1
        }
        if cueSetRequests != seenCueSet {
            seenCueSet = cueSetRequests
            cuePosition = following ? blockStart : playhead
        }
        if cueJumpRequests != seenCueJump {
            seenCueJump = cueJumpRequests
            if cuePosition >= minPos {
                beginCrossfade(from: following ? blockStart : playhead)
                following = false
                playhead = cuePosition
                wasTouching = false   // Make the gesture re-anchor
            }
        }

        let touch = touching
        let accum = gestureAccum
        let motor = motorOn
        if touch && !wasTouching {
            if following { following = false; playhead = blockStart }
            anchorPlay = playhead
            anchorAccum = accum
            smoothTarget = playhead
        }
        wasTouching = touch
        if !motor && following { following = false; playhead = blockStart }

        // 3. Target fader gains
        let x = max(0, min(1, crossfader))
        var tLive: Float, tDeck: Float
        if scratchCurve {
            tDeck = min(1, x / 0.1)
            tLive = min(1, (1 - x) / 0.1)
        } else {
            tDeck = sinf(x * .pi / 2)
            tLive = cosf(x * .pi / 2)
        }
        if cutHeld { tDeck = 0 }

        bq.update(filter: filter, sampleRate: sampleRate)
        let delay = max(1, min(echoCap - 1, Int(echoTime * sampleRate)))
        let fb = max(0, min(0.95, echoFeedback))
        let wet = max(0, min(1, echoMix))
        let master = masterGain
        var pk: Float = 0

        // 4. Per frame
        for i in 0..<n {
            let liveL = inL[i], liveR = inR[i]
            let livePos = blockStart + Double(i)
            var dL: Float, dR: Float

            if following {
                playhead = livePos
                dL = liveL; dR = liveR
            } else {
                let maxPos = livePos - 2
                if touch {
                    var target = anchorPlay + (accum - anchorAccum)
                    if target > maxPos { target = maxPos }
                    if target < minPos { target = minPos }
                    smoothTarget += (target - smoothTarget) * kPos
                    let np = playhead + (smoothTarget - playhead) * kPos
                    velocity = np - playhead
                    playhead = np
                } else {
                    if motor {
                        velocity += (1 - velocity) * kMotor
                    } else if velocity > 0 {
                        velocity = max(0, velocity - kBrake)
                    } else {
                        velocity = min(0, velocity + kBrake)
                    }
                    playhead += velocity
                }
                if playhead > maxPos {
                    playhead = maxPos
                    // Caught up with live; lock back on
                    if !touch && motor && velocity > 0.999 { following = true; velocity = 1 }
                }
                if playhead < minPos { playhead = minPos }
                (dL, dR) = read(playhead)
            }

            var xfading = false
            if xfLeft > 0 {
                let a = Float(xfLeft) / Float(xfLen)
                let (oL, oR) = read(xfOld)
                dL = dL * (1 - a) + oL * a
                dR = dR * (1 - a) + oR * a
                xfOld += 1
                xfLeft -= 1
                xfading = true
            }

            gLive += (tLive - gLive) * kGain
            gDeck += (tDeck - gDeck) * kGain

            var l: Float, r: Float
            if following && !xfading {
                // When the Deck is locked to live both paths carry the same signal; don't sum them to double volume
                let g = min(1, gLive + gDeck)
                l = liveL * g; r = liveR * g
            } else {
                l = liveL * gLive + dL * gDeck
                r = liveR * gLive + dR * gDeck
            }

            // Filter
            (l, r) = bq.process(l, r)

            // Echo
            var rd = echoW - delay
            if rd < 0 { rd += echoCap }
            let eL = echoL[rd], eR = echoR[rd]
            echoL[echoW] = l + eL * fb
            echoR[echoW] = r + eR * fb
            echoW += 1
            if echoW == echoCap { echoW = 0 }
            l += eL * wet
            r += eR * wet

            l = softClip(l * master)
            r = softClip(r * master)
            outL[i] = l; outR[i] = r
            pk = max(pk, max(abs(l), abs(r)))
        }
        peak = pk
    }
}

/// DJ-style one-knob filter: low-pass to the left, high-pass to the right, bypass in the middle
struct Biquad {
    private var b0: Float = 1, b1: Float = 0, b2: Float = 0, a1: Float = 0, a2: Float = 0
    private var zL1: Float = 0, zL2: Float = 0, zR1: Float = 0, zR2: Float = 0
    private var lastFilter: Float = .nan

    mutating func update(filter x: Float, sampleRate: Double) {
        if x == lastFilter { return }
        lastFilter = x
        let ax = abs(x)
        if ax < 0.02 {
            b0 = 1; b1 = 0; b2 = 0; a1 = 0; a2 = 0
            return
        }
        let lowpass = x < 0
        var fc = lowpass ? 20_000 * pow(200 / 20_000, Double(ax)) : 20 * pow(5_000 / 20, Double(ax))
        fc = min(fc, 0.45 * sampleRate)
        let q = 0.9
        let w0 = 2 * Double.pi * fc / sampleRate
        let cw = cos(w0), alpha = sin(w0) / (2 * q)
        let a0 = 1 + alpha
        if lowpass {
            b0 = Float((1 - cw) / 2 / a0); b1 = Float((1 - cw) / a0); b2 = b0
        } else {
            b0 = Float((1 + cw) / 2 / a0); b1 = Float(-(1 + cw) / a0); b2 = b0
        }
        a1 = Float(-2 * cw / a0)
        a2 = Float((1 - alpha) / a0)
    }

    @inline(__always)
    mutating func process(_ l: Float, _ r: Float) -> (Float, Float) {
        let yl = b0 * l + zL1
        zL1 = b1 * l - a1 * yl + zL2
        zL2 = b2 * l - a2 * yl
        let yr = b0 * r + zR1
        zR1 = b1 * r - a1 * yr + zR2
        zR2 = b2 * r - a2 * yr
        return (yl, yr)
    }
}
