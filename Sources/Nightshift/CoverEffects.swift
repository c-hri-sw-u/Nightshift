import SwiftUI

/// The moving mosaics on a record while something is done to its sound: scratching, Spin, the echo and the filter.
/// The lamps are the hourglass's and stand still; the cover turns underneath, and each lamp has its color at that spot.
/// Only a picture of what the engine does. One for each deck
final class CoverEffects {
    /// What the deck is doing right now
    struct Scene {
        var turned = 0.0            // Turns of the record so far
        var speed = 0.0             // 1 = playing at its normal speed
        var touching = false
        var spinning = false        // Spin (B): thrown backwards
        var peak = 0.0              // How loud the deck is
        var filter = 0.0            // The knob, -1…1
        var beat: Double?           // Where in its beat the song is, 0…1
        var echoMix = 0.0, echoFeedback = 0.0, echoTime = 0.375
        var reduceMotion = false
    }

    /// Radii are in lamps, of a record that is `edge` lamps from the middle out
    static let edge = Sand.radius
    /// The needle, seen from the middle of the record: clockwise from the right, as y points down
    static let needle = atan2(70.4 - 88, 132.0 - 88)
    /// The filter does nothing closer than this to the middle of its knob (as in `Biquad`)
    static let detent = 0.02
    static let silence = 0.003
    static let traceSeconds = 0.6, armSeconds = 0.13, ringSeconds = 1.1
    /// How fast the lamps go out, per second
    private static let fall = 5.0, filterFall = 9.0

    /// Light from the hand and the echo, and from the filter's edge; by `Sand.index`, 0…1
    private(set) var light = [Double](repeating: 0, count: Sand.side * Sand.side)
    private(set) var edgeLight = [Double](repeating: 0, count: Sand.side * Sand.side)
    /// Lamps over the part of the sound the filter takes away
    private(set) var covered = [Bool](repeating: false, count: Sand.side * Sand.side)
    /// How far the whole cover has turned into the mosaic, 0…1
    private(set) var fade = 0.0

    var isDark: Bool { fade < 0.01 && !covered.contains(true) && !light.contains { $0 > 0 } && !edgeLight.contains { $0 > 0 } }

    /// A stretch of the needle's way over the record
    private struct Trace { var at: Double, from: Double, to: Double, loud: Double, power: Double }
    private struct Ring { var born: Double, strength: Double }
    private var traces: [Trace] = []
    private var rings: [Ring] = []
    private var last: Double?
    private var turned = 0.0
    /// How fast the hand moves the record, and how loud that is. A trackpad reports a movement in steps, and between two
    /// of them the record stands still and is silent for a moment, so both are taken over a few pictures
    private var pull = 0.0, loud = 0.0
    private var loudest = 0.0       // Lately: a player that is turned down draws like any other
    private var line = 0.0          // What is left in the echo, against `loudest`
    private var heard = 0.0         // The loudest since the last repeat
    private var nextRepeat: Double?

    /// When the rings set off, for the self-test
    var ringTimes: [Double] { rings.map(\.born) }
    var ringStrengths: [Double] { rings.map(\.strength) }

    private struct Lamp { let j: Int, i: Int, k: Int, r: Double, angle: Double }
    private static let lamps = WaitingRecord.lamps.map {
        Lamp(j: $0.j, i: $0.i, k: $0.k, r: Double($0.i * $0.i + $0.j * $0.j).squareRoot(), angle: atan2(Double($0.j), Double($0.i)))
    }

    /// How long the echo goes on after the last sound
    static func tail(time: Double, feedback: Double) -> Double {
        guard feedback > 0.03 else { return time }
        return time * (1 + log(0.03) / log(min(0.95, feedback)))
    }

    // MARK: Time

    func advance(to t: Double, _ s: Scene) {
        guard let before = last, t - before < 1, t >= before else { restart(at: t, s); return }
        let dt = t - before
        guard dt > 0 else { return }
        last = t
        for k in light.indices {
            light[k] = max(0, light[k] - Self.fall * dt)
            edgeLight[k] = max(0, edgeLight[k] - Self.filterFall * dt)
        }
        loudest = max(s.peak, loudest * exp(-dt / 20), 0.05)
        if !s.reduceMotion {
            scratch(t, dt, s)
            echo(t, s)
        }
        filter(t, s)
        turned = s.turned
        let mean = Self.lamps.reduce(0) { $0 + light[$1.k] } / Double(Self.lamps.count)
        fade += (min(1, 9 * mean) - fade) * (1 - pow(0.7, dt * 30))
        if fade < 0.01 && mean == 0 { fade = 0 }
    }

    private func restart(at t: Double, _ s: Scene) {
        last = t
        turned = s.turned
        pull = 0; loud = s.peak
        traces = []; rings = []
        line = 0; heard = 0; nextRepeat = nil
        loudest = max(s.peak, 0.05)
        for k in light.indices { light[k] = 0; edgeLight[k] = 0 }
        fade = 0
        filter(t, s)
    }

    // MARK: The hand

    /// The needle writes light onto the record, which carries it away; or, on a Spin, two arms fly round
    private func scratch(_ t: Double, _ dt: Double, _ s: Scene) {
        traces.removeAll { t - $0.at >= Self.traceSeconds }
        if s.spinning {
            traces = []
            let speed = -s.speed
            if speed > 0.9 { arms(s.turned, speed) }
            return
        }
        let way = s.turned - turned
        // A jump to somewhere else in the song is not a way the record turned
        let jumped = abs(way) > 30 * dt / 1.8
        loud = max(s.peak, loud * exp(-dt / 0.08))
        if !s.touching { pull = 0 } else if !jumped { pull += (way * 1.8 / dt - pull) * (1 - exp(-dt / 0.05)) }
        if abs(pull) > 0.35 && way != 0 && !jumped {
            traces.append(Trace(at: t, from: turned, to: s.turned, loud: min(1, loud / loudest),
                                power: min(1, max(0, 0.25 + (abs(pull) - 0.4) / 1.8))))
        }
        guard !traces.isEmpty else { return }
        for trace in traces {
            let v = min(1, 1.7 * trace.power * pow(1 - (t - trace.at) / Self.traceSeconds, 0.9))
            let half = (0.15 + 0.26 * trace.loud) * Self.edge
            // On the record, the needle went from one angle to the other; now those have turned on
            let a = Self.needle + (s.turned - trace.from) * 2 * .pi, b = Self.needle + (s.turned - trace.to) * 2 * .pi
            let low = min(a, b), span = abs(a - b)
            for lamp in Self.lamps where abs(lamp.r - 0.63 * Self.edge) <= half && light[lamp.k] < v {
                let own = 0.5 / max(1, lamp.r)   // Half a lamp, as an angle
                if span + 2 * own >= 2 * .pi || Self.turn(lamp.angle - low + own) <= span + 2 * own { light[lamp.k] = v }
            }
        }
    }

    private func arms(_ turned: Double, _ speed: Double) {
        let power = min(1, (speed - 0.6) / 3)
        let rate = speed * 2 * .pi / 1.8   // Backwards, so counterclockwise
        for lamp in Self.lamps {
            // Bent back: the farther out, the later
            let arm = Self.needle + turned * 2 * .pi + 0.021 * 92 * lamp.r / Self.edge
            let own = 0.6 / max(1, lamp.r)
            var behind = Self.turn(lamp.angle - arm + own)
            if behind >= .pi { behind -= .pi }   // The other arm
            let age = max(0, behind - 2 * own) / rate
            light[lamp.k] = max(light[lamp.k], power * max(0, 1 - age / Self.armSeconds))
        }
    }

    /// 0…2π
    private static func turn(_ x: Double) -> Double {
        let r = x.truncatingRemainder(dividingBy: 2 * .pi)
        return r < 0 ? r + 2 * .pi : r
    }

    // MARK: The echo

    /// A ring from the middle out with each repeat, as strong as the repeat is
    private func echo(_ t: Double, _ s: Scene) {
        rings.removeAll { t - $0.born >= Self.ringSeconds }
        guard s.echoMix > 0 else {
            // The engine cuts its tail off with the knob
            rings = []; line = 0; heard = 0; nextRepeat = nil
            return
        }
        if s.peak > Self.silence { heard = max(heard, s.peak / loudest) }
        if let due = nextRepeat {
            if t >= due {
                line = min(1, heard + s.echoFeedback * line)
                heard = 0
                if line > 0.03 {
                    rings.append(Ring(born: due, strength: line * min(1, 2 * s.echoMix)))
                    nextRepeat = max(due + s.echoTime, t)
                } else {
                    line = 0
                    nextRepeat = nil
                }
            }
        } else if heard > 0 {
            nextRepeat = t + s.echoTime
        }
        // The hand comes first
        guard traces.isEmpty && !s.spinning else { return }
        for ring in rings {
            let age = t - ring.born
            let front = age * 1.17 * Self.edge
            let power = ring.strength * min(1, max(0, 1 - (age - 0.75) / 0.35))
            for lamp in Self.lamps {
                let q = front - lamp.r
                let v = abs(q) <= 0.5 ? 1 : q > 0 ? max(0, 0.45 * (1 - q / (0.32 * Self.edge))) : 0
                if v * power > light[lamp.k] { light[lamp.k] = v * power }
            }
        }
    }

    // MARK: The filter

    /// The cover is the sound, its highs at the top: the mosaic covers what the filter takes away
    private func filter(_ t: Double, _ s: Scene) {
        let w = abs(s.filter)
        guard w >= Self.detent else {
            for k in covered.indices where covered[k] { covered[k] = false }
            return
        }
        let moves = !s.reduceMotion && s.peak > Self.silence && abs(s.speed) > 0.05
        let beat = s.beat.map { ($0 - 1) * ($0 - 1) } ?? 0
        let tick = (t * 10).rounded(.down)
        let edges = (-12...12).map { (i: Int) -> Double in
            let hop = moves ? (1.6 * Self.random(i, tick, 1) + 1.3 * beat * Self.random(i, tick, 2)) * min(1, 3 * w) : 0
            return -11.1 + 16 * w - hop
        }
        for lamp in Self.lamps {
            let y = Double(s.filter < 0 ? lamp.j : -lamp.j), edge = edges[lamp.i + 12]
            covered[lamp.k] = y < edge
            let v = y >= edge ? 0 : y + 1 >= edge ? 0.95 : y + 2 >= edge ? 0.4 : 0
            if v > edgeLight[lamp.k] { edgeLight[lamp.k] = v }
        }
    }

    private static func random(_ i: Int, _ tick: Double, _ n: Double) -> Double {
        let x = sin(Double(i) * 127.1 + tick.truncatingRemainder(dividingBy: 1000) * 311.7 + n * 74.7) * 43758.5453
        return x - x.rounded(.down)
    }

    // MARK: The picture

    private var cover: NSImage?
    private var copy: [Float] = []
    private static let copySide = 47

    /// A small copy of the cover, evened out like the hourglass's
    private func colors(of cover: NSImage?) {
        guard copy.isEmpty || cover !== self.cover else { return }
        self.cover = cover
        let side = Self.copySide
        var all = Mosaic.averages(of: cover, side: side, fine: 4, across: Double(side))
        let half = Double(side) / 2
        let inside = all.indices.filter { hypot(Double($0 % side) + 0.5 - half, Double($0 / side) + 0.5 - half) <= half }
        Mosaic.even(&all, over: inside)
        copy = all.flatMap { $0.map { Float($0) } }
    }

    /// Two pictures of 25 × 25 pixels, a lamp each: what lies between the lamps, and the lamps
    func pictures(of cover: NSImage?, turned: Double) -> (gaps: Image, lamps: Image)? {
        guard !isDark else { return nil }
        colors(of: cover)
        let side = Sand.side, small = Self.copySide
        var gaps = [UInt8](repeating: 0, count: side * side * 4), cells = gaps
        let angle = -turned * 2 * .pi, c = cos(angle), s = sin(angle)
        let scale = Double(small) / 2 / (Self.edge * Mosaic.coverSize)
        for lamp in Self.lamps {
            let v = max(light[lamp.k], edgeLight[lamp.k])
            let there = max(fade, covered[lamp.k] ? 1 : min(1, edgeLight[lamp.k] * 3))
            guard there > 0.004 else { continue }
            // Where on the cover the lamp is right now
            let x = (Double(lamp.i) * c - Double(lamp.j) * s) * scale + Double(small) / 2 - 0.5
            let y = (Double(lamp.i) * s + Double(lamp.j) * c) * scale + Double(small) / 2 - 0.5
            let x0 = min(small - 2, max(0, Int(x))), y0 = min(small - 2, max(0, Int(y)))
            let fx = min(1, max(0, x - Double(x0))), fy = min(1, max(0, y - Double(y0)))
            let k = (covered[lamp.k] ? 0.30 : 0.42) + 0.70 * v, white = 0.42 * v * v
            for n in 0..<3 {
                func at(_ x: Int, _ y: Int) -> Double { Double(copy[(y * small + x) * 3 + n]) }
                let color = (at(x0, y0) * (1 - fx) + at(x0 + 1, y0) * fx) * (1 - fy) + (at(x0, y0 + 1) * (1 - fx) + at(x0 + 1, y0 + 1) * fx) * fy
                let shown = min(255, color * k) * (1 - white) + 250 * white
                cells[lamp.k * 4 + n] = UInt8(shown * there)
                gaps[lamp.k * 4 + n] = UInt8([5.0, 6, 7][n] * there)
            }
            cells[lamp.k * 4 + 3] = UInt8(255 * there)
            gaps[lamp.k * 4 + 3] = UInt8(255 * there)
        }
        guard let a = Mosaic.image(&gaps), let b = Mosaic.image(&cells) else { return nil }
        return (a, b)
    }
}

/// The effects' layer on a record. There only while there is something to show
struct EffectsRecord: View {
    let effects: CoverEffects
    let artwork: NSImage?
    let scene: () -> CoverEffects.Scene
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: reduceMotion ? 0.25 : 1.0 / 30)) { t in
            let pictures = picture(at: t.date)
            Canvas { ctx, size in
                guard let pictures else { return }
                let pitch = size.width / 2 / Sand.radius
                let all = CGRect(x: size.width / 2 - 12.5 * pitch, y: size.height / 2 - 12.5 * pitch, width: 25 * pitch, height: 25 * pitch)
                // Side by side, not one over the other: while the mosaic comes or goes, both are see-through
                let cells = Self.cells(pitch, all.origin)
                ctx.drawLayer { layer in
                    layer.clip(to: cells, options: .inverse)
                    layer.draw(pictures.gaps, in: all)
                }
                ctx.clip(to: cells)
                ctx.draw(pictures.lamps, in: all)
            }
        }
        .clipShape(Circle())
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func picture(at date: Date) -> (gaps: Image, lamps: Image)? {
        var now = scene()
        now.reduceMotion = reduceMotion
        effects.advance(to: date.timeIntervalSinceReferenceDate, now)
        return effects.pictures(of: artwork, turned: now.turned)
    }

    private static func cells(_ pitch: CGFloat, _ origin: CGPoint) -> Path {
        var path = Path()
        for lamp in WaitingRecord.lamps {
            path.addRoundedRect(in: CGRect(x: origin.x + (CGFloat(lamp.i) + 12.067) * pitch, y: origin.y + (CGFloat(lamp.j) + 12.067) * pitch,
                                           width: pitch * 0.866, height: pitch * 0.866), cornerSize: CGSize(width: pitch * 0.18, height: pitch * 0.18))
        }
        return path
    }
}
