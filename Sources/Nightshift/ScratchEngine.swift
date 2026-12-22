import Accelerate
import CoreAudio
import Foundation

/// One turntable: a buffer plus a platter (playhead, velocity, touch, motor, hot cues).
///
/// Two kinds share the same platter model:
/// - `.live` reads a ring buffer that the engine keeps writing into. Untouched, it follows live with no delay.
/// - `.sample` reads a fixed sample (grabbed from the live deck, or the built-in one) and loops or holds at the end.
///
/// Threading contract: the UI thread only writes the "UI → audio" fields, the audio thread only writes the
/// "audio → UI" fields. Each field has a single writer, and aligned 64-bit reads/writes don't tear on
/// arm64/x86_64, so there are no locks. Commands are request counters: the UI increments, the audio thread compares.
final class Deck {
    enum Kind { case live, sample }
    static let cueCount = 4
    /// Sample deck: clips it can hold besides the built-in one. Slot 0 is the built-in sample, 1…slotCount are grabs.
    static let slotCount = 4
    /// Sample deck, DRUM on: the slot holding the drum hit last, so the platter scratches it
    static let drumSlot = slotCount + 1

    let kind: Kind
    let sampleRate: Double
    let capacity: Int

    // MARK: UI → audio
    var touching = false          // Hand is on the record
    var gestureAccum: Double = 0  // Accumulated gesture travel in frames; only ever added to, never reset
    var motorOn: Bool             // Turntable motor (off = brake)
    var motorEpoch = 0            // +1 on every explicit motor change; clears a backspin/end-of-sample halt
    var gain: Float = 1
    var filter: Float = 0         // -1…0 low-pass, 0…1 high-pass
    var eqLow: Float = 0          // Three-band EQ, each -1 (cut) … 0 (flat) … +1 (+6 dB)
    var eqMid: Float = 0
    var eqHigh: Float = 0
    var killLow = false           // Kill keys: take the band out completely, whatever its knob says
    var killMid = false
    var killHigh = false
    var slip = false              // Slip: scratching, reversing and backspinning don't lose the record's place
    var reverse = false           // Held = the record plays backward
    var cutHeld = false           // Held = cut this deck (transformer)
    var loop = true               // Sample deck: loop, or hold at the end
    var liveRequests = 0          // Each +1 = return to the live position (live deck only)
    var backspinRequests = 0      // Each +1 = backspin
    var pitch: Double = 0         // Speed offset while the motor runs, e.g. 0.02 = +2% (MIX)
    var bend: Double = 0          // Extra offset while a bend key is held
    var seekTarget: Double = 0    // Where the next seek request goes (absolute frame in the shared buffer)
    var seekRequests = 0          // Each +1 = jump to `seekTarget`
    var stopAt: Double = .infinity  // MIX: stop when playing forward reaches this frame (the end of the deck's song)
    var loopOn = false            // MIX: play [loopStart, loopStart + loopLength) over and over (buffer frames)
    var loopStart: Double = 0
    var loopLength: Double = 0
    var handoff = false           // MIX: start by itself the moment the other deck stops at the end of its song
    // Per pad. Live deck: each +1 = set the hot cue if empty, otherwise jump; clear empties it.
    // Sample deck: each +1 = load that slot's clip, or grab into the slot if it is empty; clear empties the slot.
    // While the engine's `drumMode` is on, each +1 hits that pad's drum instead.
    let cueTrigger: UnsafeMutablePointer<Int>
    let cueClear: UnsafeMutablePointer<Int>

    // MARK: audio → UI
    fileprivate(set) var writeIndex: Int64 = 0   // Live deck: total frames written so far
    fileprivate(set) var length = 0              // Sample deck: valid frames
    fileprivate(set) var playhead: Double = 0
    fileprivate(set) var velocity: Double
    fileprivate(set) var following: Bool         // true = playhead is locked to live (no delay)
    fileprivate(set) var halted = false          // Stopped by a backspin or the end of the sample until the motor is pressed
    fileprivate(set) var spinning = false        // Backspin in progress
    fileprivate(set) var slipping = false        // Slip: a shadow playhead is running underneath, to return to
    fileprivate(set) var peak: Float = 0
    fileprivate(set) var sourcePaused = false    // Live deck: the captured app has gone silent (paused or stopped)
    let cuePosition: UnsafeMutablePointer<Double>  // Per hot cue, -1 = empty (written by the audio thread only)
    let slotLength: UnsafeMutablePointer<Int>      // Sample deck: frames held in each slot, 0 = empty
    fileprivate(set) var loadedSlot = 0            // Sample deck: the slot on the platter
    /// MIX: the sample deck plays from the live deck's buffer instead of its clips
    fileprivate(set) var ringMode = false
    fileprivate(set) var songEnds = 0              // +1 each time the deck stops at `stopAt`
    fileprivate(set) var handoffs = 0              // +1 each time the deck started by itself (`handoff`)
    /// Running because of a hand-off rather than PLAY; the next PLAY/stop press takes over again
    fileprivate(set) var autoMotor = false
    private var ringSpan: Int                      // Frames in the buffer being read as a ring
    private var seenSeek = 0
    /// Reads a ring buffer that the engine writes (Deck A always, Deck B in MIX)
    var readsRing: Bool { kind == .live || ringMode }

    var motorRunning: Bool { (motorOn || autoMotor) && !halted }
    /// Seconds behind live
    var lagSeconds: Double {
        readsRing && !following ? max(0, (Double(writeIndex) - playhead) / sampleRate) : 0
    }
    var bufferedSeconds: Double { Double(min(writeIndex, Int64(ringSpan))) / sampleRate }
    var lengthSeconds: Double { Double(length) / sampleRate }
    /// Position inside the sample, in seconds
    var positionSeconds: Double { readsRing ? 0 : wrapped(playhead) / sampleRate }
    var hasContent: Bool { readsRing ? writeIndex > 0 : length >= 16 }
    /// Frames the record has turned through, for drawing the rotation
    var rotationFrames: Double { following ? Double(writeIndex) : playhead }

    // MARK: Buffer
    // One allocation holds every slot; `bufL` / `bufR` point at the one being played
    private let storeL: UnsafeMutablePointer<Float>
    private let storeR: UnsafeMutablePointer<Float>
    fileprivate var bufL: UnsafeMutablePointer<Float>
    fileprivate var bufR: UnsafeMutablePointer<Float>

    // MARK: Audio-thread internal state
    private var wasTouching = false
    private var anchorPlay: Double = 0
    private var anchorAccum: Double = 0
    private var smoothTarget: Double = 0
    // The hand's position arrives in steps (60 to 120 a second), so the record glides from one to the next
    private var glideTarget: Double = 0
    private var glideStep: Double = 0
    private var glideLeft = 0
    private var glideInterval: Double   // Measured frames between two updates
    private var lastAccum: Double = 0
    private var sinceMove = 0           // Frames since the hand's position last changed
    private var touchSpeed: Double = 1  // Smoothed speed under the hand, 0…1
    private var cartridge: Cartridge
    private let sinc = SincTable.values   // Held here so the audio thread never has to build it
    private var seenLive = 0, seenMotor = 0, seenSpin = 0
    fileprivate let seenTrigger: UnsafeMutablePointer<Int>
    fileprivate let seenClear: UnsafeMutablePointer<Int>
    private var pendingSlot = -1        // Slot to put on the platter once the sound has faded out
    private var swapGain: Float = 1
    private let swapStep: Float         // That fade takes 3 ms each way
    private var xfOld: Double = 0
    private var xfLeft = 0
    private var xfGate: Float = 1
    private let xfLen = 384
    private var wasLooping = false
    private var gate: Float = 1
    private var bq = Biquad()
    private var low: KillableBand
    private var mid: KillableBand
    private var high: KillableBand
    private var wasReversing = false
    private var slipPos: Double = 0     // The shadow playhead
    private var slipLive = false        // The shadow is the live position

    // Smoothing coefficients
    private let touchFast: Double   // Smoothing of the hand's position, in frames (two stages): 4 ms at speed…
    private let touchSlow: Double   // …and 12 ms when the record barely moves, where the steps are coarsest
    private let kTouchSpeed: Double
    private let kMotor: Double   // After release the motor pulls speed back to 1.0 (~50 ms)
    private let kBrake: Double   // Linear brake once the motor is off (stops in ~0.7 s)
    private let kSpin: Double    // Backspin decay per frame (-20x down to a stop in ~0.8 s)
    private let kGain: Float     // Gain smoothing (~3 ms, avoids clicks)
    private let kReverse: Double // Turning the record around for Reverse (~20 ms)
    private let killStep: Float  // Kill keys ramp in and out over 5 ms

    init(kind: Kind, sampleRate: Double, seconds: Double) {
        self.kind = kind
        self.sampleRate = sampleRate
        capacity = max(1024, Int(sampleRate * seconds))
        ringSpan = capacity
        motorOn = kind == .live
        following = kind == .live
        velocity = kind == .live ? 1 : 0
        let slots = kind == .sample ? Deck.slotCount + 2 : 1
        storeL = .allocate(capacity: capacity * slots); storeL.initialize(repeating: 0, count: capacity * slots)
        storeR = .allocate(capacity: capacity * slots); storeR.initialize(repeating: 0, count: capacity * slots)
        bufL = storeL; bufR = storeR
        slotLength = .allocate(capacity: Deck.slotCount + 2)
        slotLength.initialize(repeating: 0, count: Deck.slotCount + 2)
        swapStep = Float(1 / (0.003 * sampleRate))
        func ints() -> UnsafeMutablePointer<Int> {
            let p = UnsafeMutablePointer<Int>.allocate(capacity: Deck.cueCount)
            p.initialize(repeating: 0, count: Deck.cueCount)
            return p
        }
        cueTrigger = ints(); cueClear = ints(); seenTrigger = ints(); seenClear = ints()
        cuePosition = .allocate(capacity: Deck.cueCount)
        cuePosition.initialize(repeating: -1, count: Deck.cueCount)
        touchFast = 0.004 * sampleRate
        touchSlow = 0.012 * sampleRate
        kTouchSpeed = 1 - exp(-1 / (0.03 * sampleRate))
        glideInterval = 0.0125 * sampleRate
        cartridge = Cartridge(sampleRate: sampleRate)
        kMotor = 1 - exp(-1 / (0.05 * sampleRate))
        kBrake = 1 / (0.7 * sampleRate)
        kSpin = exp(-1 / (0.116 * sampleRate))
        kGain = Float(1 - exp(-1 / (0.003 * sampleRate)))
        kReverse = 1 - exp(-1 / (0.007 * sampleRate))
        killStep = Float(1 / (0.005 * sampleRate))
        low = KillableBand(.lowShelf, frequency: 250, sampleRate: sampleRate)
        mid = KillableBand(.peak, frequency: 1_000, sampleRate: sampleRate)
        high = KillableBand(.highShelf, frequency: 4_000, sampleRate: sampleRate)
    }

    deinit {
        storeL.deallocate(); storeR.deallocate(); slotLength.deallocate()
        cueTrigger.deallocate(); cueClear.deallocate(); seenTrigger.deallocate(); seenClear.deallocate()
        cuePosition.deallocate()
    }

    @inline(__always)
    private func wrapped(_ x: Double) -> Double {
        let len = Double(length)
        if len <= 0 { return 0 }
        let r = x.truncatingRemainder(dividingBy: len)
        return r < 0 ? r + len : r
    }

    /// Buffer index for an absolute frame, or -1 for silence
    @inline(__always)
    private func index(_ k: Int64) -> Int {
        if readsRing {
            let c = Int64(ringSpan)
            let r = k % c
            return Int(r < 0 ? r + c : r)
        }
        let m = Int64(length)
        if m <= 0 { return -1 }
        if !loop { return (k < 0 || k >= m) ? -1 : Int(k) }
        let r = k % m
        return Int(r < 0 ? r + m : r)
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
        let a = index(i - 1), b = index(i), c = index(i + 1), d = index(i + 2)
        let l = hermite(a < 0 ? 0 : bufL[a], b < 0 ? 0 : bufL[b], c < 0 ? 0 : bufL[c], d < 0 ? 0 : bufL[d], t)
        let r = hermite(a < 0 ? 0 : bufR[a], b < 0 ? 0 : bufR[b], c < 0 ? 0 : bufR[c], d < 0 ? 0 : bufR[d], t)
        return (l, r)
    }

    /// Faster than normal, everything in the groove moves up in pitch, and what would pass the top of the audible
    /// range has to go, or it folds back down as harsh digital noise. A windowed sinc whose cutoff drops as the
    /// speed rises does that; around normal speed it blends into the plain read above.
    @inline(__always)
    private func read(_ pos: Double, speed: Double) -> (Float, Float) {
        let fast = min(abs(speed), 20)
        if fast <= 1.02 { return read(pos) }
        let half = Double(SincTable.crossings) * fast
        // Frames that aren't in the ring yet (or not any more) would be minutes old: leave them out
        var first = Int64((pos - half).rounded(.up)), last = Int64((pos + half).rounded(.down))
        if readsRing {
            first = max(first, writeIndex - Int64(ringSpan))
            last = min(last, writeIndex - 1)
        }
        if last - first < 4 { return read(pos) }
        let scale = Double(SincTable.resolution) / fast
        let table = sinc
        var l: Float = 0, r: Float = 0, sum: Float = 0
        var i = index(first)
        let wrap = readsRing ? ringSpan : length
        for k in first...last {
            let w = table[Int(abs(Double(k) - pos) * scale)]
            sum += w
            if readsRing || loop {
                l += bufL[i] * w; r += bufR[i] * w
                i += 1
                if i == wrap { i = 0 }
            } else if k >= 0 && k < Int64(length) {
                l += bufL[Int(k)] * w; r += bufR[Int(k)] * w
            }
        }
        if abs(sum) < 1e-3 { return read(pos) }
        l /= sum; r /= sum
        if fast >= 1.25 { return (l, r) }
        let blend = Float((fast - 1.02) / 0.23)
        let (pl, pr) = read(pos)
        return (pl + (l - pl) * blend, pr + (r - pr) * blend)
    }

    private func beginCrossfade(from position: Double) {
        xfOld = position
        xfLeft = xfLen
        xfGate = following ? 1 : gate
    }

    /// Slip: remember where the record would be if nothing were done to it. Only a running record has such a place.
    private func beginSlip(_ blockStart: Double) {
        guard slip, !slipping, motorOn || autoMotor, !halted else { return }
        slipping = true
        slipLive = following
        slipPos = following ? blockStart : playhead
    }

    fileprivate func slotL(_ slot: Int) -> UnsafeMutablePointer<Float> { storeL + slot * capacity }
    fileprivate func slotR(_ slot: Int) -> UnsafeMutablePointer<Float> { storeR + slot * capacity }

    /// Put a slot on the platter right now, from its start
    fileprivate func show(slot: Int) {
        bufL = slotL(slot); bufR = slotR(slot)
        loadedSlot = slot
        pendingSlot = -1
        didLoad(frames: slotLength[slot])
    }

    /// Jump somewhere in the ring, with a crossfade (audio thread)
    fileprivate func jump(to position: Double) {
        beginCrossfade(from: playhead)
        following = false
        playhead = position
        wasTouching = false
        halted = false
        spinning = false
        slipping = false
        if velocity < 0 { velocity = 0 }
    }

    /// MIX: play from the live deck's buffer, parked (halted) at `position` until PLAY
    fileprivate func enterRing(of live: Deck, at position: Double) {
        bufL = live.bufL; bufR = live.bufR
        ringMode = true
        ringSpan = live.capacity
        writeIndex = live.writeIndex
        pendingSlot = -1
        swapGain = 1
        xfLeft = 0
        following = false
        playhead = position
        velocity = 0
        halted = true
        spinning = false
        slipping = false
        wasTouching = false
        for c in 0..<Deck.cueCount { cuePosition[c] = -1 }
    }

    /// MIX: the other deck's song is over; carry on with this one, from where it is parked (audio thread)
    fileprivate func takeOver() {
        autoMotor = true
        halted = false
        handoffs += 1
    }

    /// Back to the clips, with the one that was on the deck
    fileprivate func leaveRing() {
        ringMode = false
        autoMotor = false
        ringSpan = capacity
        following = false
        for c in 0..<Deck.cueCount { cuePosition[c] = -1 }
        show(slot: loadedSlot)
        halted = true
        velocity = 0
    }

    /// Put a slot on the platter after a short fade, so switching clips while playing doesn't click
    fileprivate func request(slot: Int) { pendingSlot = slot }

    /// A new sample has been written into the buffer (audio thread, or before the engine starts)
    fileprivate func didLoad(frames: Int) {
        length = frames
        playhead = 0
        xfLeft = 0
        wasTouching = false
        halted = false
        spinning = false
        slipping = false
        if velocity < 0 { velocity = 0 }
        for c in 0..<Deck.cueCount { cuePosition[c] = -1 }
    }

    /// Render one block of this deck (pre-fader). Real-time thread: no allocation, no locks.
    /// `written` is how many frames the engine added to the live ring for this block: `n`, or 0 while the source is silent.
    /// `extra`: mono audio added to the deck's output before its filter and EQ (Deck B's drum pads), if any
    fileprivate func render(frames n: Int, written: Int,
                            inL: UnsafeMutablePointer<Float>, inR: UnsafeMutablePointer<Float>,
                            outL: UnsafeMutablePointer<Float>, outR: UnsafeMutablePointer<Float>,
                            extra: UnsafeMutablePointer<Float>? = nil) {
        let isLive = readsRing
        if pendingSlot >= 0 && swapGain <= 0 {
            // Faded out: change clips. A slot that was emptied in the meantime falls back to the built-in sample.
            show(slot: pendingSlot > 0 && slotLength[pendingSlot] < 16 ? 0 : pendingSlot)
        }
        let blockStart = isLive ? Double(writeIndex - Int64(written)) : 0
        let minPos = isLive ? Double(writeIndex - Int64(ringSpan)) + 8 : 0
        let len = Double(length)
        let empty = !isLive && length < 16
        let looping = loop

        // 1. Requests from the UI
        if liveRequests != seenLive {
            seenLive = liveRequests
            if isLive {
                if !following { beginCrossfade(from: playhead) }
                following = true
                velocity = 1
                halted = false
                spinning = false
                slipping = false
            }
        }
        if seekRequests != seenSeek {
            seenSeek = seekRequests
            if isLive && writeIndex > 0 {
                // A stopped deck stays stopped where it is moved to (a deck stopped at its song's end, then parked)
                let wasHalted = halted
                jump(to: max(minPos, min(blockStart - 2, seekTarget)))
                halted = wasHalted
            }
        }
        if motorEpoch != seenMotor {
            seenMotor = motorEpoch
            autoMotor = false
            halted = false
            spinning = false
            // Pressing start at the end of a held sample plays it again from the top
            if !isLive && !looping && playhead >= len - 2 { playhead = 0 }
        }
        // A loop just set: with SLIP on, the shadow keeps time underneath, for dropping back in when it ends
        if loopOn != wasLooping {
            wasLooping = loopOn
            if loopOn && isLive { beginSlip(blockStart) }
        }
        let looping2 = loopOn && isLive && loopLength > 32
        if backspinRequests != seenSpin {
            seenSpin = backspinRequests
            if !empty {
                beginSlip(blockStart)
                if following { following = false; playhead = blockStart }
                velocity = -20
                spinning = true
                halted = false
            }
        }
        // Hot cues, on the live deck. The sample deck's pads choose clips; the engine handles those.
        for c in 0..<(isLive ? Deck.cueCount : 0) {
            if cueClear[c] != seenClear[c] {
                seenClear[c] = cueClear[c]
                cuePosition[c] = -1
            }
            // A cue that has scrolled out of the ring buffer is gone
            if isLive && cuePosition[c] >= 0 && cuePosition[c] < minPos { cuePosition[c] = -1 }
            if cueTrigger[c] != seenTrigger[c] {
                seenTrigger[c] = cueTrigger[c]
                if empty { continue }
                let current = following ? blockStart : playhead
                if cuePosition[c] < 0 {
                    cuePosition[c] = isLive ? current : wrapped(current)
                } else {
                    beginCrossfade(from: current)
                    following = false
                    playhead = cuePosition[c]
                    wasTouching = false   // Make the gesture re-anchor
                    halted = false
                    spinning = false
                    slipping = false      // A jump is a new place to be
                    if velocity < 0 { velocity = 0 }
                }
            }
        }

        // 2. Touch
        let touch = touching && !empty
        let accum = gestureAccum
        if touch && !wasTouching {
            beginSlip(blockStart)
            if following { following = false; playhead = blockStart }
            // The hand slows the record down rather than stopping it dead: it comes to rest a few milliseconds on
            smoothTarget = playhead + velocity * touchFast
            glideTarget = playhead + 2 * velocity * touchFast
            glideLeft = 0
            anchorPlay = glideTarget
            anchorAccum = accum
            lastAccum = accum
            sinceMove = 0
            touchSpeed = 1
            spinning = false
        }
        if touch && accum != lastAccum {
            // A new position from the hand. Get there in the time the next one takes to arrive, which is the
            // screen's refresh rate or the trackpad's; a longer gap is the hand resting, not a slower device.
            let gap = Double(sinceMove)
            if gap > 0 && gap < 0.03 * sampleRate { glideInterval += (gap - glideInterval) * 0.2 }
            glideInterval = min(max(glideInterval, 0.002 * sampleRate), 0.02 * sampleRate)
            glideLeft = max(1, Int(glideInterval * 1.05))
            glideStep = (anchorPlay + (accum - anchorAccum) - glideTarget) / Double(glideLeft)
            lastAccum = accum
            sinceMove = 0
        }
        if touch { sinceMove += n }
        wasTouching = touch
        let rev = reverse && !empty
        if rev && !wasReversing { beginSlip(blockStart) }
        wasReversing = rev
        // When the app pauses, a record that is playing from the buffer pauses with it. One that is locked to
        // live just passes the silence through, so it is back the instant the app resumes.
        let running = motorOn || autoMotor
        var motor = running && !halted && !(sourcePaused && !following)
        let speed = max(0.5, 1 + pitch + bend)
        let pausedBySource = sourcePaused && !following && running && !halted
        // A deck that should run slower than live, or backward, or not at all, has to leave live
        if (!motor || rev || speed < 0.9999) && following { following = false; playhead = blockStart }
        // Keep a looping sample's playhead bounded while nothing is anchored to it
        if !isLive && looping && !touch && len > 0 && (playhead >= len || playhead < 0) {
            playhead = wrapped(playhead)
        }

        bq.update(filter: filter, sampleRate: sampleRate)
        low.eq.update(eqLow, sampleRate: sampleRate)
        mid.eq.update(eqMid, sampleRate: sampleRate)
        high.eq.update(eqHigh, sampleRate: sampleRate)
        let kLow: Float = killLow ? 1 : 0, kMid: Float = killMid ? 1 : 0, kHigh: Float = killHigh ? 1 : 0
        let shadowRuns = running && !(isLive && sourcePaused)
        var pk: Float = 0

        // 3. Per frame
        for i in 0..<n {
            var l: Float = 0, r: Float = 0
            let livePos = blockStart + (written > 0 ? Double(i) : 0)   // The live edge stands still while nothing is written

            if slipping {
                if touch || spinning || rev || looping2 {
                    if !slipLive && shadowRuns { slipPos += 1 + pitch }
                } else {
                    // Whatever was being done to the record is over: drop back in where it would have been
                    slipping = false
                    if slipLive {
                        if isLive && !following && motor {
                            beginCrossfade(from: playhead)
                            following = true
                            velocity = 1
                        }
                    } else {
                        var target = slipPos
                        if isLive {
                            target = max(minPos, min(livePos - 2, target))
                        } else if looping {
                            target = wrapped(target)
                        } else {
                            target = min(target, len - 1)
                        }
                        beginCrossfade(from: playhead)
                        playhead = target
                        velocity = 1
                    }
                }
            }

            if following && looping2 && livePos >= loopStart + loopLength {
                // Locked to live and the loop's end has come: from here the deck plays the loop
                beginCrossfade(from: livePos)
                following = false
                playhead = livePos - loopLength
                velocity = 1
            }
            if following {
                playhead = livePos
                l = inL[i]; r = inR[i]
                gate = 1
            } else if !empty {
                let hi = isLive ? livePos - 2 : (looping ? 1e15 : len - 1)
                let lo = isLive ? minPos : (looping ? -1e15 : 0)
                if touch {
                    if glideLeft > 0 { glideTarget += glideStep; glideLeft -= 1 }
                    let target = min(max(glideTarget, lo), hi)
                    touchSpeed += (min(1, abs(velocity)) - touchSpeed) * kTouchSpeed
                    let k = 1 / (touchSlow + (touchFast - touchSlow) * touchSpeed)
                    smoothTarget += (target - smoothTarget) * k
                    let np = playhead + (smoothTarget - playhead) * k
                    velocity = np - playhead
                    playhead = np
                } else if spinning {
                    velocity *= kSpin
                    if velocity > -0.02 {
                        velocity = 0
                        spinning = false
                        // With slip the record drops straight back in; without, it waits for Start
                        if !slipping {
                            halted = true
                            motor = false
                        }
                    }
                    playhead += velocity
                } else {
                    if motor && rev {
                        velocity += (-speed - velocity) * kReverse
                    } else if motor {
                        velocity += (speed - velocity) * kMotor
                    } else if pausedBySource {
                        // The motor is on but the app is paused: settle to a stop quickly (~0.15 s), not a long brake
                        velocity -= velocity * kMotor
                        if abs(velocity) < 1e-4 { velocity = 0 }
                    } else if velocity > 0 {
                        velocity = max(0, velocity - kBrake)
                    } else {
                        velocity = min(0, velocity + kBrake)
                    }
                    playhead += velocity
                    // A loop's end: back to its start (to where in it, if the loop was just made shorter),
                    // crossfaded over a few milliseconds so the seam doesn't click
                    if looping2 && velocity > 0 && playhead >= loopStart + loopLength {
                        beginCrossfade(from: playhead)
                        playhead = loopStart + (playhead - loopStart).truncatingRemainder(dividingBy: loopLength)
                    }
                }
                // MIX: the end of this deck's song, while the other deck carries on
                if isLive && motor && !touch && !spinning && velocity > 0 && playhead >= stopAt {
                    playhead = stopAt
                    velocity = 0
                    halted = true
                    motor = false
                    songEnds += 1
                }
                if playhead > hi {
                    playhead = hi
                    if isLive {
                        // Caught up with live; lock back on
                        if !touch && motor && velocity > 0.999 { following = true; velocity = 1 }
                    } else if !touch {
                        // End of a held sample
                        velocity = 0
                        halted = true
                        motor = false
                    }
                }
                if playhead < lo {
                    playhead = lo
                    if !touch && velocity < 0 { velocity = 0 }
                }
                (l, r) = read(playhead, speed: velocity)
                // Like a real cartridge, a record that isn't moving makes no sound
                let g = Float(min(1, abs(velocity) * 12))
                gate += (g - gate) * kGain
                if g == 0 && gate < 1e-6 { gate = 0 }   // Don't leave denormals behind
                l *= gate; r *= gate
            }

            if xfLeft > 0 {
                let a = Float(xfLeft) / Float(xfLen)
                let (oL, oR) = read(xfOld)
                l = l * (1 - a) + oL * a * xfGate
                r = r * (1 - a) + oR * a * xfGate
                xfOld += 1
                xfLeft -= 1
            }

            // Playing normally (at any pitch) leaves the sound alone; a hand, a spin, a brake or a start shapes it
            let steady = following || empty || (motor && !touch && !spinning && !rev && abs(velocity - speed) < 0.02)
            (l, r) = cartridge.process(l, r, speed: steady ? 1 : abs(velocity))

            if pendingSlot >= 0 {
                swapGain = max(0, swapGain - swapStep)
            } else if swapGain < 1 {
                swapGain = min(1, swapGain + swapStep)
            }
            if swapGain < 1 { l *= swapGain; r *= swapGain }
            if let extra { l += extra[i]; r += extra[i] }

            (l, r) = bq.process(l, r)
            (l, r) = low.process(l, r, kill: kLow, step: killStep)
            (l, r) = mid.process(l, r, kill: kMid, step: killStep)
            (l, r) = high.process(l, r, kill: kHigh, step: killStep)
            outL[i] = l; outR[i] = r
            pk = max(pk, max(abs(l), abs(r)))
        }
        peak = pk * gain
    }

    /// A short synthesized "ahh" so the sample deck has something to scratch before the first grab.
    /// Not real-time safe; called once before the engine starts.
    fileprivate func loadBuiltInSample() {
        let n = min(capacity, Int(sampleRate * 1.2))
        struct Resonator {
            var b0 = 0.0, a1 = 0.0, a2 = 0.0, x1 = 0.0, x2 = 0.0, y1 = 0.0, y2 = 0.0
            init(freq: Double, q: Double, sampleRate: Double) {
                let w0 = 2 * Double.pi * freq / sampleRate
                let alpha = sin(w0) / (2 * q)
                let a0 = 1 + alpha
                b0 = alpha / a0; a1 = -2 * cos(w0) / a0; a2 = (1 - alpha) / a0
            }
            mutating func process(_ x: Double) -> Double {
                let y = b0 * x - b0 * x2 - a1 * y1 - a2 * y2
                x2 = x1; x1 = x; y2 = y1; y1 = y
                return y
            }
        }
        var f1 = Resonator(freq: 730, q: 7, sampleRate: sampleRate)
        var f2 = Resonator(freq: 1090, q: 8, sampleRate: sampleRate)
        var f3 = Resonator(freq: 2440, q: 9, sampleRate: sampleRate)
        var phase = 0.0
        var seed: UInt32 = 0x1234_5678
        var maxAbs = 1e-9
        for i in 0..<n {
            let t = Double(i) / sampleRate
            let f0 = 196 * pow(2, -t * 0.3)
            phase += f0 / sampleRate
            phase -= floor(phase)
            seed = seed &* 1_664_525 &+ 1_013_904_223
            let noise = Double(seed >> 8) / Double(1 << 24) * 2 - 1
            let env = min(1, t / 0.015) * exp(-max(0, t - 0.35) / 0.16)
            let src = ((2 * phase - 1) + noise * 0.05) * env
            let y = f1.process(src) + 0.6 * f2.process(src) + 0.3 * f3.process(src)
            bufL[i] = Float(y)
            maxAbs = max(maxAbs, abs(y))
        }
        let norm = Float(0.8 / maxAbs)
        for i in 0..<n {
            bufL[i] *= norm
            bufR[i] = bufL[i]
        }
        slotLength[0] = n
        didLoad(frames: n)
    }
}

/// Real-time scratch engine: two decks, a crossfader, echo and a soft clipper.
/// - Deck A is the captured app. Its audio is written into a ring buffer (four minutes when capturing).
/// - Deck B is a sample deck. "Grab" copies the last few seconds heard on Deck A into it.
final class ScratchEngine {
    static let maxBlock = 8192

    let sampleRate: Double
    let a: Deck
    let b: Deck

    // MARK: UI → audio
    var crossfader: Float = 0.5   // 0 = Deck A only, 1 = Deck B only
    /// While 0…1, used in place of `crossfader`: a cut key is held. Negative = the slider decides.
    var crossfaderOverride: Float = -1
    var scratchCurve = true       // true = hard-cut curve for scratching, false = smooth equal-power curve
    var echoMix: Float = 0
    var echoFeedback: Float = 0.45
    var echoTime: Double = 0.375  // seconds
    var masterGain: Float = 1
    var grabRequests = 0          // Each +1 = copy the last `grabSeconds` of Deck A into Deck B
    var grabSeconds: Double = 2
    var drumMode = false          // Deck B's pads play the drums instead of choosing clips
    // The drum machine on Deck B (DRUM, outside MIX), on Deck A's beat: `drumBeat` frames to a beat (0 = not
    // known: 120 BPM), `drumOrigin` a beat's frame in Deck A's buffer, taken as the first of a bar
    var drumBeat: Double = 0
    var drumOrigin: Double = 0
    var drumTune: Float = 0           // Semitones, -12...12
    var beatOn = false                // BEAT: kick, off-beat hats, claps on 2 and 4
    var rollHeld = false              // ROLL: repeat the last pad while held
    var rollDivision = 2              // Sixteenths between ROLL hits: 4 (1/4), 2 (1/8), 1 (1/16)
    var loopRequests = 0              // LOOP pressed: arm / stop / play again
    var loopClears = 0                // LOOP Shift- or Option-clicked: forget the pattern
    /// LOOP: 0 off (stopped or empty), 1 armed (recording starts on the next bar), 2 recording its first bar,
    /// 3 playing (new hits are added) (audio → UI)
    private(set) var loopState = 0
    private(set) var loopStep = 0     // The sixteenth of the bar the drum machine is on (audio → UI)
    let loopPattern: UnsafeMutablePointer<UInt8>   // Per sixteenth: one bit per drum
    let padHits: UnsafeMutablePointer<Int>        // Per pad: hits so far, played or looped (audio → UI)
    var mixMode = false           // MIX: both decks play from Deck A's buffer, behind the player
    var mixLagSeconds: Double = 60   // How far back Deck A goes when MIX starts
    /// MIX, while Deck A waits for the delay to build: a warm-up beat on the drums, at the song's tempo, building up
    /// to the moment Deck A starts. `grooveDrop` is that moment on the write-index clock (a beat of the song),
    /// `grooveBeat` frames per beat, `grooveFrom` the write index it was set up at.
    var grooveOn = false
    var grooveDrop: Double = 0
    var grooveBeat: Double = 0
    var grooveFrom: Double = 0
    /// How loud the warm-up beat plays (the model matches it to the song's opening), and whether its kick carries
    /// on under the song after the drop (not when the song brings its own low end)
    var grooveLevel: Float = 1
    /// MIX, while Deck A waits: a needle drop when the wait begins, then quiet vinyl crackle until the warm-up beat
    /// comes in (fainter under it, gone at the drop). Off with the warm-up beat.
    var warmUpSounds = true
    var grooveKickTail = true
    /// After a drop on time, the beat carries on under the song for two bars, fading out (audio → UI)
    private(set) var grooveTailing = false

    // Where the source came back after a silence, newest last: the gaps between songs (audio → UI)
    static let gapSlots = 16
    let gapEnd: UnsafeMutablePointer<Int64>      // Write index where the sound came back
    let gapLength: UnsafeMutablePointer<Int>     // Frames of silence before it
    private(set) var gapCount = 0

    // MARK: audio → UI
    private(set) var peak: Float = 0
    private(set) var grabCount = 0
    private(set) var activeDrums = 0   // Drum voices sounding in the last block

    // MARK: Buffers
    private let inL: UnsafeMutablePointer<Float>
    private let inR: UnsafeMutablePointer<Float>
    private let aL: UnsafeMutablePointer<Float>
    private let aR: UnsafeMutablePointer<Float>
    private let bL: UnsafeMutablePointer<Float>
    private let bR: UnsafeMutablePointer<Float>
    private let outL: UnsafeMutablePointer<Float>
    private let outR: UnsafeMutablePointer<Float>
    private let echoL: UnsafeMutablePointer<Float>
    private let echoR: UnsafeMutablePointer<Float>
    private let echoCap: Int
    private var echoW = 0

    // MARK: Drums (one-shots on the master bus, played by Deck B's pads while `drumMode` is on)
    static let drumCount = 4
    static let drumVoices = 8
    private static let drumGain: Float = 0.8
    private let drums: UnsafeMutablePointer<Float>          // drumCount buffers of drumCap frames, mono
    private let drumCap: Int
    private let drumLength: UnsafeMutablePointer<Int>
    private let voiceDrum: UnsafeMutablePointer<Int>        // Per voice: which drum, -1 = free
    private let voicePos: UnsafeMutablePointer<Double>      // Where in the drum sound
    private let voiceDelay: UnsafeMutablePointer<Int>       // Frames into the coming block it starts
    private let voiceRate: UnsafeMutablePointer<Double>     // Playback speed (TUNE, for the pads)
    private let voiceGain: UnsafeMutablePointer<Float>
    private let voiceOnB: UnsafeMutablePointer<Bool>        // Per voice: a pad hit (Deck B's channel) or the warm-up beat (master)
    private let drumMix: UnsafeMutablePointer<Float>        // The warm-up beat, straight to the master
    private let drumMixB: UnsafeMutablePointer<Float>       // The drum pads, through Deck B's channel

    /// What Deck B's channel has put out lately, one peak per 1/150 s (after its fader), newest at
    /// `historyCount - 1`: the mixer draws Deck B's lane from it when B plays a clip or the drums (audio → UI)
    static let historyBins = 1200
    let historyBinFrames: Int
    let history: UnsafeMutablePointer<Float>
    private(set) var historyCount = 0
    private var historyPeak: Float = 0
    private var historyFill = 0

    // MARK: Audio-thread internal state
    private var seenGrab = 0
    // The record noise while waiting (see `warmUpSounds`)
    private var crackleGain: Float = 0
    private var wasWaiting = false
    private var noiseState: UInt32 = 0x9E37_79B9
    private var popEnv: Float = 0, popAmp: Float = 0, popTone: Float = 0
    private var hiss: Float = 0, rumble: Float = 0, rumble2: Float = 0
    private var dropAt = -1                // Frames since the needle went down (-1: no drop sounding)
    private var dropPhase: Float = 0
    private var lastPad = 0
    private var drumReturnSlot = 0
    private var wasDrumMode = false
    private var drumClock: Double = 0
    private var seenLoop = 0, seenLoopClear = 0
    private var loopSkip = -1          // A step just recorded ahead of its time this pass: not played again
    private var inMix = false
    private var mixPending = false
    /// MIX: seconds still to be heard before the full delay is there (0 = there)
    private(set) var mixBuilding: Double = 0
    private var seenEnds = (0, 0)
    private var mixWaiting = false
    private var silentFrames = 0
    private var gA: Float = 1
    private var gB: Float = 1
    private let kGain: Float
    private let kCut: Float            // A cut key opens and closes faster than a moved slider (~1 ms)
    private var lastOverride: Float = -1
    private var cutFrames = 0

    init(sampleRate: Double, seconds: Double, sampleSeconds: Double = 8) {
        self.sampleRate = sampleRate
        a = Deck(kind: .live, sampleRate: sampleRate, seconds: seconds)
        b = Deck(kind: .sample, sampleRate: sampleRate, seconds: sampleSeconds)
        echoCap = Int(sampleRate * 2.5)
        func alloc(_ n: Int) -> UnsafeMutablePointer<Float> {
            let p = UnsafeMutablePointer<Float>.allocate(capacity: n)
            p.initialize(repeating: 0, count: n)
            return p
        }
        inL = alloc(Self.maxBlock); inR = alloc(Self.maxBlock)
        aL = alloc(Self.maxBlock); aR = alloc(Self.maxBlock)
        bL = alloc(Self.maxBlock); bR = alloc(Self.maxBlock)
        outL = alloc(Self.maxBlock); outR = alloc(Self.maxBlock)
        echoL = alloc(echoCap); echoR = alloc(echoCap)
        kGain = Float(1 - exp(-1 / (0.003 * sampleRate)))
        kCut = Float(1 - exp(-1 / (0.001 * sampleRate)))
        gapEnd = .allocate(capacity: Self.gapSlots); gapEnd.initialize(repeating: 0, count: Self.gapSlots)
        gapLength = .allocate(capacity: Self.gapSlots); gapLength.initialize(repeating: 0, count: Self.gapSlots)
        drumCap = Int(sampleRate * 0.7)
        drums = alloc(drumCap * Self.drumCount)
        drumMix = alloc(Self.maxBlock)
        drumMixB = alloc(Self.maxBlock)
        voiceOnB = .allocate(capacity: Self.drumVoices); voiceOnB.initialize(repeating: false, count: Self.drumVoices)
        historyBinFrames = max(1, Int(sampleRate / 150))
        history = alloc(Self.historyBins)
        drumLength = .allocate(capacity: Self.drumCount); drumLength.initialize(repeating: 0, count: Self.drumCount)
        voiceDrum = .allocate(capacity: Self.drumVoices); voiceDrum.initialize(repeating: -1, count: Self.drumVoices)
        voicePos = .allocate(capacity: Self.drumVoices); voicePos.initialize(repeating: 0, count: Self.drumVoices)
        voiceDelay = .allocate(capacity: Self.drumVoices); voiceDelay.initialize(repeating: 0, count: Self.drumVoices)
        voiceRate = .allocate(capacity: Self.drumVoices); voiceRate.initialize(repeating: 1, count: Self.drumVoices)
        padHits = .allocate(capacity: Deck.cueCount); padHits.initialize(repeating: 0, count: Deck.cueCount)
        loopPattern = .allocate(capacity: 16); loopPattern.initialize(repeating: 0, count: 16)
        voiceGain = .allocate(capacity: Self.drumVoices); voiceGain.initialize(repeating: 1, count: Self.drumVoices)
        b.loadBuiltInSample()
        synthesizeDrums()
    }

    deinit {
        for p in [inL, inR, aL, aR, bL, bR, outL, outR, echoL, echoR, drums, drumMix, drumMixB, history] { p.deallocate() }
        drumLength.deallocate(); voiceDrum.deallocate(); voicePos.deallocate(); voiceGain.deallocate(); voiceOnB.deallocate()
        voiceDelay.deallocate(); voiceRate.deallocate(); padHits.deallocate(); loopPattern.deallocate()
        gapEnd.deallocate(); gapLength.deallocate()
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

    /// A copy of part of what Deck A has heard (absolute frames), in mono, for analysis off the audio thread.
    /// Frames that have left the buffer, or haven't arrived yet, read as silence. The audio thread may be writing
    /// meanwhile; a frame read as it is overwritten only matters to the analysis, never to what you hear.
    func heardMono(from start: Int64, count: Int) -> [Float] {
        let d = a, span = Int64(d.capacity), written = d.writeIndex
        var out = [Float](repeating: 0, count: max(0, count))
        for i in 0..<out.count {
            let f = start + Int64(i)
            guard f >= 0, f >= written - span, f < written else { continue }
            let j = Int(((f % span) + span) % span)
            out[i] = 0.5 * (d.bufL[j] + d.bufR[j])
        }
        return out
    }

    /// Offline entry point for the self-test and previews: mono in, stereo out, at most `maxBlock` frames.
    func renderOffline(input: UnsafePointer<Float>, frames: Int,
                       outputL: UnsafeMutablePointer<Float>, outputR: UnsafeMutablePointer<Float>) {
        let n = min(frames, Self.maxBlock)
        guard n > 0 else { return }
        for i in 0..<n { inL[i] = input[i]; inR[i] = input[i] }
        process(n)
        for i in 0..<n { outputL[i] = outL[i]; outputR[i] = outR[i] }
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
    private func softClip(_ x: Float) -> Float {
        let a = abs(x)
        if a <= 0.8 { return x }
        let y = 0.8 + 0.2 * tanhf((a - 0.8) / 0.2)
        return x < 0 ? -y : y
    }

    /// Start a drum on a free voice, or on the one that is furthest along if all are busy
    /// `offset`: how many frames into the coming block it starts, for hits placed on the sample
    /// `onB`: a pad hit, played through Deck B's channel (its fader, EQ, filter and the crossfader)
    private func hit(drum: Int, offset: Int = 0, gain: Float = 1, onB: Bool = false) {
        var voice = 0, furthest = -Double.infinity
        for v in 0..<Self.drumVoices {
            if voiceDrum[v] < 0 { voice = v; break }
            let along = voicePos[v] - Double(voiceDelay[v])
            if along > furthest { furthest = along; voice = v }
        }
        voiceDrum[voice] = drum
        voicePos[voice] = 0
        voiceDelay[voice] = max(0, offset)
        voiceGain[voice] = gain
        voiceOnB[voice] = onB
        voiceRate[voice] = onB ? Double(exp2f(max(-12, min(12, drumTune)) / 12)) : 1
        if onB { padHits[drum] += 1 }
    }

    /// DRUM: the drum just hit goes onto Deck B's platter, standing still at its start, so it can be scratched
    private func holdOnPlatter(_ drum: Int) {
        let n = min(drumLength[drum], b.capacity)
        guard n > 16 else { return }
        let src = drums + drum * drumCap
        let size = MemoryLayout<Float>.size
        memcpy(b.slotL(Deck.drumSlot), src, n * size)
        memcpy(b.slotR(Deck.drumSlot), src, n * size)
        b.slotLength[Deck.drumSlot] = n
        if b.loadedSlot != Deck.drumSlot { drumReturnSlot = b.loadedSlot }
        b.show(slot: Deck.drumSlot)
        b.velocity = 0
        b.halted = true
    }

    /// The warm-up beat's 16th note `step` (0 = the step Deck A starts on; negative before it), of a groove that
    /// began at step `first`: hi-hats, then the kick joins, then claps, and a snare roll in the last bar
    private func grooveStep(_ step: Int, first: Int, offset: Int) {
        let inBar = ((step % 16) + 16) % 16
        let level = max(0, grooveLevel)
        if step >= 0 {
            // Under the song, fading out over two bars: the kick goes within the first, the hats last
            let fade = 1 - Float(step) / Float(Self.grooveTailSteps)
            if grooveKickTail && inBar % 4 == 0 && step < 16 { hit(drum: 0, offset: offset, gain: 0.7 * level * (1 - Float(step) / 16)) }
            if inBar % 4 == 2 { hit(drum: 2, offset: offset, gain: 0.5 * level * fade) }
            return
        }
        let progress = Double(step - first) / Double(max(1, -first))   // 0 at the start of the wait, 1 at the drop
        if step >= -16 {
            // The last bar: kick on the beats, a snare roll that doubles for the last two beats and swells only a
            // little, so the song isn't quieter than what led up to it
            if inBar % 4 == 0 { hit(drum: 0, offset: offset, gain: 0.7 * level) }
            if step >= -8 || inBar % 2 == 0 { hit(drum: 1, offset: offset, gain: Float(0.2 + 0.25 * Double(16 + step) / 16) * level) }
            return
        }
        if inBar % 4 == 2 { hit(drum: 2, offset: offset, gain: 0.5 * level) }                           // Off-beat hats
        if progress > 0.33 && inBar % 4 == 0 { hit(drum: 0, offset: offset, gain: 0.7 * level) }        // Four on the floor
        if progress > 0.66 && (inBar == 4 || inBar == 12) { hit(drum: 3, offset: offset, gain: 0.55 * level) }   // Claps on 2 and 4
    }
    /// The drum machine's clock: Deck A's position while it plays forward at about normal speed, so the beat
    /// follows the song (and its pitch); otherwise it runs on by itself at the same tempo
    private func drumMachine(_ n: Int, aStart: Double, aEnd: Double, on: Bool) {
        let moved = aEnd - aStart
        let start: Double, end: Double
        if moved > 0.5 * Double(n) && moved < 2 * Double(n) { start = aStart; end = aEnd } else { start = drumClock; end = drumClock + Double(n) }
        drumClock = end
        let beat = drumBeat > 0 ? drumBeat : 0.5 * sampleRate
        let step = beat / 4
        let origin = drumOrigin
        let now = Int(((start - origin) / step).rounded(.down))
        loopStep = ((now % 16) + 16) % 16
        guard on else { return }
        if loopClears != seenLoopClear {
            seenLoopClear = loopClears
            for i in 0..<16 { loopPattern[i] = 0 }
            loopState = 0
        }
        if loopRequests != seenLoop {
            seenLoop = loopRequests
            if loopState == 0 {
                var any = false
                for i in 0..<16 where loopPattern[i] != 0 { any = true }
                loopState = any ? 3 : 1   // Play what is there, or arm to record
            } else {
                loopState = 0
            }
        }
        var s = ((start - origin) / step).rounded(.up)
        while true {
            let at = origin + s * step
            if at >= end { break }
            let offset = max(0, min(n - 1, Int((at - start) / (end - start) * Double(n))))
            let k = Int(s), inBar = ((k % 16) + 16) % 16
            if inBar == 0 {
                if loopState == 1 { loopState = 2 } else if loopState == 2 { loopState = 3 }   // A bar recorded: it plays on
                loopSkip = -1
            }
            if beatOn {
                if inBar % 4 == 0 { hit(drum: 0, offset: offset, gain: 0.7, onB: true) }
                if inBar % 4 == 2 { hit(drum: 2, offset: offset, gain: 0.5, onB: true) }
                if inBar == 4 || inBar == 12 { hit(drum: 3, offset: offset, gain: 0.55, onB: true) }
            }
            if loopState == 3 && inBar != loopSkip {
                let bits = loopPattern[inBar]
                for d in 0..<Self.drumCount where bits & (1 << d) != 0 { hit(drum: d, offset: offset, onB: true) }
            }
            if rollHeld && k % max(1, rollDivision) == 0 { hit(drum: lastPad, offset: offset, gain: 0.8, onB: true) }
            s += 1
        }
    }

    /// LOOP recording or playing: a pad hit goes into the pattern at the nearest sixteenth
    private func recordHit(_ drum: Int) {
        guard loopState >= 2 else { return }
        let beat = drumBeat > 0 ? drumBeat : 0.5 * sampleRate
        let x = (drumClock - drumOrigin) / (beat / 4)
        let nearest = x.rounded()
        let inBar = ((Int(nearest) % 16) + 16) % 16
        loopPattern[inBar] |= UInt8(1 << drum)
        if nearest > x { loopSkip = inBar }   // Heard just now; not again a moment later
    }

    /// One frame of record noise: pops and clicks at random, a little hiss and rumble, and, just after the
    /// needle goes down, its thump and a short scrape. Allocation-free.
    private func recordNoise() -> (Float, Float, Float) {
        func random() -> Float {   // xorshift32, -1…1
            noiseState ^= noiseState << 13; noiseState ^= noiseState >> 17; noiseState ^= noiseState << 5
            return Float(noiseState) / Float(UInt32.max) * 2 - 1
        }
        let sr = Float(sampleRate)
        let white = random()
        // Pops: about 14 a second, most tiny, a few louder; each a few hundred microseconds of decaying noise
        if abs(random()) > 1 - 14 / sr {
            let size = abs(random())
            popAmp = 0.012 + 0.06 * size * size * size
            popEnv = 1
            popTone = random() > 0 ? 1 : -1
        }
        var pop: Float = 0
        if popEnv > 0.001 {
            pop = popAmp * popEnv * (0.6 * popTone + 0.4 * white)
            popEnv *= 0.93
        }
        // Hiss: noise, low-passed so it is soft rather than bright
        hiss += 0.25 * (white - hiss)
        // Rumble: very low noise, the platter turning
        rumble += 0.002 * (white - rumble)
        rumble2 += 0.002 * (rumble - rumble2)
        let x = pop + 0.004 * hiss + 0.25 * rumble2
        // The needle drop (at full level, before the crackle has faded in): a low thump, and a scrape of noise
        // that dies away over a quarter second
        var drop: Float = 0
        if dropAt >= 0 {
            let t = Float(dropAt) / sr
            dropPhase += 2 * .pi * (55 + 40 * expf(-t / 0.02)) / sr
            drop = 0.22 * sinf(dropPhase) * expf(-t / 0.09)
            drop += 0.05 * white * expf(-t / 0.06) + (t < 0.25 && abs(white) > 0.996 ? 0.05 * white : 0)
            dropAt += 1
            if t > 0.6 { dropAt = -1 }
        }
        let side = 0.15 * pop * white   // A little width on the pops
        return (x + side, x - side, drop)
    }

    /// Sixteenth notes the warm-up beat carries on for under the song: two bars
    static let grooveTailSteps = 32

    /// How loud one bar of the full warm-up beat sounds at level 1 (see `Loudness`), `beat` frames to a beat:
    /// kicks on the beats, off-beat hats, claps on 2 and 4. The drum sounds are made once, at start, so this can
    /// run anywhere.
    func grooveBarLoudness(beat: Double) -> Float {
        func energy(_ d: Int) -> Float {
            let n = drumLength[d]
            let x = Array(UnsafeBufferPointer(start: drums + d * drumCap, count: n))
            let r = Loudness.rms(x, sampleRate: sampleRate)
            return r * r * Float(n)
        }
        let g = Self.drumGain
        let sum = 4 * (0.7 * g) * (0.7 * g) * energy(0) + 4 * (0.5 * g) * (0.5 * g) * energy(2) + 2 * (0.55 * g) * (0.55 * g) * energy(3)
        return sqrt(sum / Float(max(1, 4 * beat)))
    }

    /// Sum the sounding drums into `drumMix` (the warm-up beat) and `drumMixB` (the pads). Returns whether
    /// each has any.
    private func renderDrums(_ n: Int) -> (master: Bool, b: Bool) {
        var active = 0, master = false, onB = false
        for v in 0..<Self.drumVoices where voiceDrum[v] >= 0 {
            let toB = voiceOnB[v]
            if toB && !onB { memset(drumMixB, 0, n * MemoryLayout<Float>.size); onB = true }
            if !toB && !master { memset(drumMix, 0, n * MemoryLayout<Float>.size); master = true }
            let bus = toB ? drumMixB : drumMix
            active += 1
            let d = voiceDrum[v]
            let src = drums + d * drumCap
            let last = Double(drumLength[d] - 1)
            let g = Self.drumGain * voiceGain[v]
            let rate = voiceRate[v]
            var pos = voicePos[v]
            var i = min(n, voiceDelay[v])
            voiceDelay[v] -= i
            if rate == 1 {
                let p = Int(pos), end = min(n, i + drumLength[d] - p)
                if i < end { for j in i..<end { bus[j] += src[p + j - i] * g } }
                pos += Double(max(0, n - i))
            } else {
                while i < n && pos < last {
                    let k = Int(pos), t = Float(pos - Double(k))
                    bus[i] += (src[k] + (src[k + 1] - src[k]) * t) * g
                    pos += rate; i += 1
                }
            }
            voicePos[v] = pos
            if voiceDelay[v] == 0 && pos >= last { voiceDrum[v] = -1 }
        }
        activeDrums = active
        return (master, onB)
    }

    /// Four drum-machine sounds made from sines, square waves and noise: kick, snare, closed hi-hat, clap.
    /// Not real-time safe; called once before the engine starts.
    private func synthesizeDrums() {
        let sr = sampleRate
        var seed: UInt32 = 0x2468_ACE1
        func noise() -> Double {
            seed = seed &* 1_664_525 &+ 1_013_904_223
            return Double(seed >> 8) / Double(1 << 24) * 2 - 1
        }
        /// A two-pole filter (RBJ): high-pass, or band-pass when `band` is set
        struct Filter {
            var b0 = 0.0, b1 = 0.0, b2 = 0.0, a1 = 0.0, a2 = 0.0, z1 = 0.0, z2 = 0.0
            init(frequency: Double, q: Double, band: Bool, sampleRate: Double) {
                let w0 = 2 * Double.pi * min(frequency, 0.45 * sampleRate) / sampleRate
                let cw = cos(w0), alpha = sin(w0) / (2 * q)
                let a0 = 1 + alpha
                if band {
                    b0 = alpha / a0; b1 = 0; b2 = -alpha / a0
                } else {
                    b0 = (1 + cw) / 2 / a0; b1 = -(1 + cw) / a0; b2 = b0
                }
                a1 = -2 * cw / a0; a2 = (1 - alpha) / a0
            }
            mutating func process(_ x: Double) -> Double {
                let y = b0 * x + z1
                z1 = b1 * x - a1 * y + z2
                z2 = b2 * x - a2 * y
                return y
            }
        }
        func store(_ drum: Int, seconds: Double, level: Double, _ sample: (Double, Int) -> Double) {
            let n = min(drumCap, Int(seconds * sr))
            let dst = drums + drum * drumCap
            var peak = 1e-9
            for i in 0..<n {
                let y = sample(Double(i) / sr, i)
                dst[i] = Float(y)
                peak = max(peak, abs(y))
            }
            let norm = Float(level / peak)
            for i in 0..<n {
                let tail = Float(min(1, Double(n - i) / 256))   // Fade the very end to zero
                dst[i] *= norm * tail
            }
            drumLength[drum] = n
        }

        // Kick: a sine that drops from about 150 Hz to 48 Hz, with a short click on the front
        var phase = 0.0
        store(0, seconds: 0.6, level: 0.85) { t, _ in
            let f = 48 + 105 * exp(-t / 0.035)
            phase += 2 * Double.pi * f / sr
            return sin(phase) * exp(-t / 0.17) + 0.25 * noise() * exp(-t / 0.002)
        }

        // Snare: two detuned sines for the drum, filtered noise for the wires
        var wires = Filter(frequency: 1_800, q: 0.7, band: false, sampleRate: sr)
        store(1, seconds: 0.32, level: 0.7) { t, _ in
            let body = (sin(2 * Double.pi * 185 * t) + 0.6 * sin(2 * Double.pi * 330 * t)) * exp(-t / 0.045)
            return 0.55 * body + wires.process(noise()) * exp(-t / 0.075)
        }

        // Closed hi-hat: six square waves at unrelated pitches, high-passed, very short
        var hatBand = Filter(frequency: 9_000, q: 1.2, band: true, sampleRate: sr)
        var hatHigh = Filter(frequency: 7_000, q: 0.7, band: false, sampleRate: sr)
        let hatPitches = [205.3, 304.4, 369.6, 522.7, 540.0, 800.0]
        store(2, seconds: 0.12, level: 0.4) { t, _ in
            var s = 0.0
            for f in hatPitches { s += (f * 4 * t).truncatingRemainder(dividingBy: 1) < 0.5 ? 1 : -1 }
            return hatHigh.process(hatBand.process(s) + 0.3 * s) * exp(-t / 0.028)
        }

        // Clap: band-passed noise, three quick bursts and then a tail
        var clapBand = Filter(frequency: 1_300, q: 1.6, band: true, sampleRate: sr)
        store(3, seconds: 0.36, level: 0.65) { t, _ in
            var env = 0.0
            for start in [0.0, 0.011, 0.022] where t >= start { env = max(env, exp(-(t - start) / 0.004)) }
            if t >= 0.033 { env = max(env, 0.9 * exp(-(t - 0.033) / 0.07)) }
            return clapBand.process(noise()) * env
        }
    }

    /// Copy the last `grabSeconds` heard on Deck A into one of Deck B's slots and put it on the platter
    /// (two memcpys per channel, no allocation)
    private func grab(into slot: Int) {
        let cap = Int64(a.capacity)
        let end = a.following ? a.writeIndex : min(a.writeIndex, Int64(a.playhead))
        let oldest = max(0, a.writeIndex - cap)
        let frames = Int(min(Int64(min(Int(grabSeconds * sampleRate), b.capacity)), end - oldest))
        guard frames >= 256 else { return }
        let src = Int((end - Int64(frames)) % cap)
        let first = min(frames, a.capacity - src)
        let size = MemoryLayout<Float>.size
        let dstL = b.slotL(slot), dstR = b.slotR(slot)
        memcpy(dstL, a.bufL + src, first * size)
        memcpy(dstR, a.bufR + src, first * size)
        if first < frames {
            memcpy(dstL + first, a.bufL, (frames - first) * size)
            memcpy(dstR + first, a.bufR, (frames - first) * size)
        }
        // Short fades at both ends so the loop point doesn't click
        let fade = 96
        for i in 0..<fade {
            let g = Float(i) / Float(fade)
            dstL[i] *= g; dstR[i] *= g
            dstL[frames - 1 - i] *= g; dstR[frames - 1 - i] *= g
        }
        b.slotLength[slot] = frames
        b.show(slot: slot)
        grabCount += 1
    }

    private func process(_ n: Int) {
        // 1. Write Deck A's ring buffer, unless the app is silent. A paused player sends digital silence; leaving it
        //    out keeps the last minutes of music in the buffer (and the hot cues alive) for as long as it is paused.
        var inPeak: Float = 0
        for i in 0..<n { inPeak = max(inPeak, max(abs(inL[i]), abs(inR[i]))) }
        let silent = inPeak < 1e-6
        let cap = a.capacity
        let ringL = a.bufL, ringR = a.bufR
        let seam = 64   // Frames faded on each side of a gap, so scratching across it doesn't click
        if silent {
            if silentFrames == 0 && a.writeIndex >= Int64(seam) {
                // The music just stopped: fade out the tail that is already in the ring
                var w = Int((a.writeIndex - Int64(seam)) % Int64(cap))
                for i in 0..<seam {
                    let g = 1 - Float(i + 1) / Float(seam)
                    ringL[w] *= g; ringR[w] *= g
                    w += 1
                    if w == cap { w = 0 }
                }
            }
            silentFrames = min(silentFrames + n, Int.max / 2)
        } else {
            let resuming = silentFrames > 0
            if resuming && a.writeIndex > 0 {
                gapEnd[gapCount % Self.gapSlots] = a.writeIndex
                gapLength[gapCount % Self.gapSlots] = silentFrames
                gapCount += 1
            }
            silentFrames = 0
            var w = Int(a.writeIndex % Int64(cap))
            for i in 0..<n {
                // Only the copy in the ring is faded in; the live signal passes through untouched
                let g: Float = resuming && i < seam ? Float(i) / Float(seam) : 1
                ringL[w] = inL[i] * g; ringR[w] = inR[i] * g
                w += 1
                if w == cap { w = 0 }
            }
            a.writeIndex += Int64(n)
        }
        // A fifth of a second of silence counts as paused; shorter gaps are just quiet moments in the music
        a.sourcePaused = silentFrames >= Int(0.2 * sampleRate)
        let written = silent ? 0 : n

        // 2. MIX on or off. On: Deck A drops back `mixLagSeconds` (or as far as the buffer goes) and Deck B
        //    starts reading the same buffer. Off: Deck B goes back to its clips; Deck A stays where it is.
        if mixMode != inMix {
            inMix = mixMode
            if inMix {
                mixPending = true
                b.enterRing(of: a, at: Double(a.writeIndex) - 8)
            } else {
                mixPending = false
                mixWaiting = false
                mixBuilding = 0
                b.leaveRing()
            }
        }
        // With enough heard, Deck A drops back by the whole delay. With less, it waits, stopped, at the oldest
        // audio there is, and starts by itself once the delay has built up behind it. PLAY or LIVE before
        // then starts it at once, with whatever delay there is so far.
        if inMix && mixPending {
            let want = mixLagSeconds * sampleRate
            let held = Double(min(a.writeIndex, Int64(a.capacity))) - 16
            // Waiting, the delay is how far Deck A's spot (moved onto a beat, perhaps) is behind the player
            let behind = mixWaiting ? Double(a.writeIndex) - a.playhead : held
            if mixWaiting && !a.halted {
                mixPending = false; mixWaiting = false; mixBuilding = 0      // Started by hand
            } else if behind >= want {
                if mixWaiting {
                    // Start on the very frame the delay is reached (within this block), so a warm-up beat
                    // timed to it drops straight into the song
                    let blockStart = Double(a.writeIndex - Int64(written))
                    let reached = a.playhead + want
                    a.playhead -= max(0, reached - blockStart)
                    a.velocity = 1
                    a.halted = false
                    grooveTailing = grooveOn && grooveBeat > 0
                } else {
                    let target = Double(a.writeIndex) - want
                    let current = a.following ? Double(a.writeIndex) : a.playhead
                    if target < current { a.jump(to: target) }
                }
                mixPending = false; mixWaiting = false; mixBuilding = 0
            } else {
                if !mixWaiting {
                    mixWaiting = true
                    a.jump(to: Double(a.writeIndex) - max(0, held))
                    a.velocity = 0
                    a.halted = true
                }
                mixBuilding = (want - behind) / sampleRate
            }
        }
        // The warm-up beat: each 16th note that falls in this block, placed on its frame
        // (and its two-bar tail under the song, which stops if the song is stopped, sent live or MIX is left)
        if grooveTailing && !(inMix && grooveOn && a.motorRunning && !a.following) { grooveTailing = false }
        if inMix && (mixWaiting || grooveTailing) && grooveOn && grooveBeat > 0 && written > 0 {
            let step = grooveBeat / 4
            let blockStart = Double(a.writeIndex - Int64(written))
            let first = Int(((grooveFrom - grooveDrop) / step).rounded(.up))
            let last = grooveTailing ? Self.grooveTailSteps : 0
            var s = Int(((blockStart - grooveDrop) / step).rounded(.up))
            while true {
                let at = grooveDrop + Double(s) * step
                if at >= blockStart + Double(written) { break }
                if s >= last { if grooveTailing { grooveTailing = false }; break }
                if s >= first { grooveStep(s, first: first, offset: Int(at - blockStart)) }
                s += 1
            }
        }
        if inMix {
            b.writeIndex = a.writeIndex
            b.sourcePaused = a.sourcePaused
        }

        // 3. Deck B's pads and Grab (in MIX its pads are hot cues, handled by the deck, and Grab does nothing)
        for c in 0..<(inMix ? 0 : Deck.slotCount) {
            let slot = c + 1
            if b.cueClear[c] != b.seenClear[c] {
                b.seenClear[c] = b.cueClear[c]
                if !drumMode {
                    b.slotLength[slot] = 0
                    if b.loadedSlot == slot { b.request(slot: 0) }   // Back to the built-in sample
                }
            }
            if b.cueTrigger[c] != b.seenTrigger[c] {
                b.seenTrigger[c] = b.cueTrigger[c]
                if drumMode {
                    hit(drum: c, onB: true)
                    lastPad = c
                    recordHit(c)
                    if !b.touching && !b.spinning { holdOnPlatter(c) }
                } else if b.slotLength[slot] >= 16 {
                    b.request(slot: slot)
                } else {
                    grab(into: slot)
                }
            }
        }
        if grabRequests != seenGrab && inMix {
            seenGrab = grabRequests
        }
        if grabRequests != seenGrab {
            seenGrab = grabRequests
            // The next empty slot; when all are full, the one on the platter is replaced
            var target = b.loadedSlot > 0 ? b.loadedSlot : 1
            for slot in (1...Deck.slotCount).reversed() where b.slotLength[slot] < 16 { target = slot }
            grab(into: target)
        }

        // DRUM off: Deck B gets back the clip it had, and the loop stops (its pattern is kept)
        let drumsHere = drumMode && !inMix
        if wasDrumMode && !drumsHere && b.loadedSlot == Deck.drumSlot { b.request(slot: drumReturnSlot) }
        if !drumsHere { loopState = 0 }
        wasDrumMode = drumsHere

        // 4. Decks (the drum pads go through Deck B's channel, on Deck A's beat)
        let aStart = a.following ? Double(a.writeIndex - Int64(written)) : a.playhead
        a.render(frames: n, written: written, inL: inL, inR: inR, outL: aL, outR: aR)
        let aEnd = a.following ? Double(a.writeIndex) : a.playhead
        drumMachine(n, aStart: aStart, aEnd: aEnd, on: drumsHere)
        let drumsOn = renderDrums(n)
        if a.songEnds != seenEnds.0 {
            seenEnds.0 = a.songEnds
            if inMix && b.handoff && !b.motorRunning { b.takeOver() }   // B starts in this very block
        }
        b.render(frames: n, written: inMix ? written : 0, inL: inL, inR: inR, outL: bL, outR: bR,
                 extra: drumsOn.b ? drumMixB : nil)
        let bGain = max(0, b.gain)
        for i in 0..<n {
            historyPeak = max(historyPeak, max(abs(bL[i]), abs(bR[i])) * bGain)
            historyFill += 1
            if historyFill == historyBinFrames {
                history[historyCount % Self.historyBins] = historyPeak
                historyCount += 1
                historyPeak = 0; historyFill = 0
            }
        }
        if b.songEnds != seenEnds.1 {
            seenEnds.1 = b.songEnds
            if inMix && a.handoff && !a.motorRunning { a.takeOver() }   // A starts with the next block
        }

        // 5. Crossfader target gains
        let override = crossfaderOverride
        if override != lastOverride {
            lastOverride = override
            cutFrames = Int(0.02 * sampleRate)   // Long enough for the fast ramp to finish
        }
        let x = max(0, min(1, override >= 0 ? override : crossfader))
        let k = cutFrames > 0 ? kCut : kGain
        cutFrames = max(0, cutFrames - n)
        var tA: Float, tB: Float
        if scratchCurve {
            tA = min(1, (1 - x) / 0.1)
            tB = min(1, x / 0.1)
        } else {
            tA = cosf(x * .pi / 2)
            tB = sinf(x * .pi / 2)
        }
        if a.cutHeld { tA = 0 }
        if b.cutHeld { tB = 0 }
        tA *= max(0, a.gain)
        tB *= max(0, b.gain)

        let delay = max(1, min(echoCap - 1, Int(echoTime * sampleRate)))
        let fb = max(0, min(0.95, echoFeedback))
        let wet = max(0, min(1, echoMix))
        let master = masterGain
        var pk: Float = 0

        // The record noise: the needle goes down as the wait begins; crackle until the beat, fainter under it
        let waitingNow = inMix && mixWaiting && warmUpSounds
        if waitingNow && !wasWaiting { dropAt = 0; dropPhase = 0 }
        if !waitingNow { dropAt = -1 }
        wasWaiting = waitingNow
        let crackleTarget: Float = waitingNow ? (grooveOn && grooveBeat > 0 ? 0.3 : 1) : 0
        let crackleOn = crackleGain > 1e-4 || crackleTarget > 0 || dropAt >= 0
        let kCrackle = Float(1 / (0.6 * sampleRate))   // About 0.6 s to fade in or out
        let fastOut = !waitingNow && !(inMix && grooveTailing)   // LIVE, PLAY or leaving MIX: gone at once

        // 6. Mix, echo, soft clip
        for i in 0..<n {
            gA += (tA - gA) * k
            gB += (tB - gB) * k
            var l = aL[i] * gA + bL[i] * gB
            var r = aR[i] * gA + bR[i] * gB
            if drumsOn.master { l += drumMix[i]; r += drumMix[i] }
            if crackleOn {
                if fastOut { crackleGain = max(0, crackleGain - 30 * kCrackle) }
                else if crackleGain < crackleTarget { crackleGain = min(crackleTarget, crackleGain + kCrackle) }
                else { crackleGain = max(crackleTarget, crackleGain - kCrackle) }
                let (cl, cr, drop) = recordNoise()
                l += cl * crackleGain + drop; r += cr * crackleGain + drop
            }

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

/// A windowed sinc, one side of it, for reading a record faster than normal
enum SincTable {
    static let crossings = 8
    static let resolution = 512   // Steps per zero crossing
    static let values: UnsafeMutablePointer<Float> = {
        let n = crossings * resolution
        let t = UnsafeMutablePointer<Float>.allocate(capacity: n + 2)
        for i in 0..<(n + 2) {
            let x = Double(i) / Double(resolution) * 0.95, u = min(1, Double(i) / Double(n))
            let sinc = i == 0 ? 1 : sin(.pi * x) / (.pi * x)
            t[i] = Float(sinc * (0.42 + 0.5 * cos(.pi * u) + 0.08 * cos(2 * .pi * u)))
        }
        return t
    }()
}

/// What a record player's cartridge does to the sound when the record isn't at its normal speed.
///
/// A cartridge puts out more the faster the groove moves, and the phono stage then undoes the RIAA curve the
/// record was cut with, at the frequencies it hears rather than the ones that were cut. At normal speed the two
/// cancel exactly. Slower, the sound is quieter and duller in the middle; faster, the middle comes forward.
///
/// With D the RIAA playback curve, the response at output frequency F and speed v is v · D(F) / D(F / v),
/// which comes apart into three first-order sections, one per RIAA time constant.
struct Cartridge {
    private struct Section {
        var b0: Float = 1, b1: Float = 0, a1: Float = 0
        var zL: Float = 0, zR: Float = 0

        /// (n + s·t) / (d + s·t), by the bilinear transform; `c` is 2 · sample rate · t
        mutating func set(n: Double, d: Double, c: Double) {
            let a0 = 1 / (d + c)
            b0 = Float((n + c) * a0); b1 = Float((n - c) * a0); a1 = Float((d - c) * a0)
        }

        /// Don't leave denormals behind when the input goes silent
        mutating func flush() {
            if abs(zL) < 1e-15 { zL = 0 }
            if abs(zR) < 1e-15 { zR = 0 }
        }

        @inline(__always)
        mutating func process(_ l: Float, _ r: Float) -> (Float, Float) {
            let yl = b0 * l + zL, yr = b0 * r + zR
            zL = b1 * l - a1 * yl
            zR = b1 * r - a1 * yr
            return (yl, yr)
        }
    }

    private var bass = Section(), middle = Section(), treble = Section()
    private let cBass: Double, cMiddle: Double, cTreble: Double
    private let k: Double          // Speed smoothing, 5 ms
    private var v = 1.0
    private var count = 0
    private var idle = true
    private let settle: Int
    private var steadyFor = 0

    init(sampleRate: Double) {
        cBass = 2 * sampleRate * 3180e-6
        cMiddle = 2 * sampleRate * 318e-6
        cTreble = 2 * sampleRate * 75e-6
        k = 1 - exp(-1 / (0.005 * sampleRate))
        settle = Int(0.1 * sampleRate)
    }

    @inline(__always)
    mutating func process(_ l: Float, _ r: Float, speed: Double) -> (Float, Float) {
        if speed == 1 {
            if idle { return (l, r) }
            steadyFor += 1
            if steadyFor > settle {
                // Back at normal speed, where the sections cancel out: nothing left to do
                bass = Section(); middle = Section(); treble = Section()
                v = 1; idle = true
                return (l, r)
            }
        } else {
            steadyFor = 0
            idle = false
        }
        v += (min(max(speed, 0.05), 3) - v) * k
        if count == 0 {
            bass.set(n: v, d: 1, c: cBass)
            middle.set(n: 1, d: v, c: cMiddle)
            treble.set(n: v, d: 1, c: cTreble)
            count = 16
            bass.flush(); middle.flush(); treble.flush()
        }
        count -= 1
        var (x, y) = bass.process(l, r)
        (x, y) = middle.process(x, y)
        return treble.process(x, y)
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

/// One band of the three-band EQ: a shelf or a peak whose gain follows a knob.
/// The knob runs from -1 (cut, -40 dB) through 0 (flat) to +1 (+6 dB).
struct EQBand {
    enum Kind { case lowShelf, peak, highShelf }

    private let kind: Kind
    private let frequency: Double
    private var b0: Float = 1, b1: Float = 0, b2: Float = 0, a1: Float = 0, a2: Float = 0
    private var zL1: Float = 0, zL2: Float = 0, zR1: Float = 0, zR2: Float = 0
    private var last: Float = .nan
    private(set) var isFlat = true

    mutating func reset() {
        zL1 = 0; zL2 = 0; zR1 = 0; zR2 = 0
    }

    init(_ kind: Kind, frequency: Double) {
        self.kind = kind
        self.frequency = frequency
    }

    /// Recomputes the coefficients only when the knob has moved
    mutating func update(_ knob: Float, sampleRate: Double) {
        if knob == last { return }
        last = knob
        let x = Double(max(-1, min(1, knob)))
        isFlat = abs(x) < 0.01
        if isFlat {
            b0 = 1; b1 = 0; b2 = 0; a1 = 0; a2 = 0
            return
        }
        design(decibels: x >= 0 ? 6 * x : -40 * pow(-x, 1.6), sampleRate: sampleRate)
    }

    /// Sets the band to a fixed gain
    mutating func design(decibels db: Double, sampleRate: Double) {
        isFlat = false
        let a = pow(10, db / 40)
        let w0 = 2 * Double.pi * min(frequency, 0.45 * sampleRate) / sampleRate
        let cw = cos(w0), sw = sin(w0)
        var n0 = 1.0, n1 = 0.0, n2 = 0.0, d0 = 1.0, d1 = 0.0, d2 = 0.0
        switch kind {
        case .peak:
            let alpha = sw / (2 * 0.7)
            n0 = 1 + alpha * a; n1 = -2 * cw; n2 = 1 - alpha * a
            d0 = 1 + alpha / a; d1 = -2 * cw; d2 = 1 - alpha / a
        case .lowShelf:
            let k = 2 * sqrt(a) * (sw / 2 * 2.0.squareRoot())
            n0 = a * ((a + 1) - (a - 1) * cw + k)
            n1 = 2 * a * ((a - 1) - (a + 1) * cw)
            n2 = a * ((a + 1) - (a - 1) * cw - k)
            d0 = (a + 1) + (a - 1) * cw + k
            d1 = -2 * ((a - 1) + (a + 1) * cw)
            d2 = (a + 1) + (a - 1) * cw - k
        case .highShelf:
            let k = 2 * sqrt(a) * (sw / 2 * 2.0.squareRoot())
            n0 = a * ((a + 1) + (a - 1) * cw + k)
            n1 = -2 * a * ((a - 1) + (a + 1) * cw)
            n2 = a * ((a + 1) + (a - 1) * cw - k)
            d0 = (a + 1) - (a - 1) * cw + k
            d1 = 2 * ((a - 1) - (a + 1) * cw)
            d2 = (a + 1) - (a - 1) * cw - k
        }
        b0 = Float(n0 / d0); b1 = Float(n1 / d0); b2 = Float(n2 / d0)
        a1 = Float(d1 / d0); a2 = Float(d2 / d0)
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

/// An EQ band with a kill key. The kill is a second filter with the band taken right out (-60 dB), run beside
/// the knob's filter and blended in over a few milliseconds, so the key doesn't click and the knob keeps its place.
struct KillableBand {
    var eq: EQBand
    private var cut: EQBand
    private var amount: Float = 0   // 0 = the knob's filter, 1 = the kill

    init(_ kind: EQBand.Kind, frequency: Double, sampleRate: Double) {
        eq = EQBand(kind, frequency: frequency)
        cut = EQBand(kind, frequency: frequency)
        cut.design(decibels: -60, sampleRate: sampleRate)
    }

    @inline(__always)
    mutating func process(_ l: Float, _ r: Float, kill: Float, step: Float) -> (Float, Float) {
        if amount == 0 && kill == 0 { return eq.isFlat ? (l, r) : eq.process(l, r) }
        if amount == 0 { cut.reset() }
        amount = kill > amount ? min(kill, amount + step) : max(kill, amount - step)
        let (el, er) = eq.isFlat ? (l, r) : eq.process(l, r)
        let (cl, cr) = cut.process(l, r)
        return (el + (cl - el) * amount, er + (cr - er) * amount)
    }
}
