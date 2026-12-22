import SwiftUI

/// The warm-up record on Deck B in MIX. While Deck A waits there is a needle drop, crackle and drums to hear, and this
/// is the record they come from: its arm goes down with the needle, and it turns until the drums have died away.
/// Only a picture: the sound is the engine's, and what Deck B does with its own song doesn't change.
struct WarmUpRecord: Equatable {
    private(set) var began: Date
    /// When it was over: the arm goes up, the record runs down, and Deck B's own record takes its place
    private(set) var ended: Date?
    private(set) var armUp = true
    /// When Deck A came in on time
    private var dropped: Date?

    static let hop = 0.2, spinUp = 0.7, spinDown = 1.3, fade = 0.45
    /// How long it stays on after Deck A comes in with no drums to die away
    static let quietTail = 1.0

    /// What there is to hear, and whether Deck B is wanted for its song
    struct Scene {
        var waiting = false      // Deck A waits, and the warm-up beat is on
        var onTime = false       // Deck A is playing with the whole delay, so it came in by itself
        var tailing = false      // The drums are still dying away under the song
        var taken = false        // Deck B plays or is touched
    }

    static func next(_ now: WarmUpRecord?, _ s: Scene, at t: Date) -> WarmUpRecord? {
        if s.taken { return nil }
        guard var r = now else { return s.waiting ? WarmUpRecord(began: t) : nil }
        if let ended = r.ended {
            if s.waiting { return WarmUpRecord(began: t) }
            return t.timeIntervalSince(ended) < spinDown + fade ? r : nil
        }
        // The arm hops: up, and down again with the sound of the needle
        if r.armUp && t.timeIntervalSince(r.began) >= hop { r.armUp = false }
        if s.waiting {
            r.dropped = nil
        } else {
            if r.dropped == nil && s.onTime { r.dropped = t }
            let quiet = r.dropped.map { t.timeIntervalSince($0) >= quietTail } ?? true
            if !s.tailing && (quiet || !s.onTime || r.hadTail) { r.ended = t; r.armUp = true }
            r.hadTail = s.tailing
        }
        return r
    }
    private var hadTail = false

    private init(began: Date) { self.began = began }

    /// Turns so far, at 33⅓ rpm once it is up to speed
    func turns(at t: Date) -> Double {
        let end = ended ?? t
        let on = max(0, min(t, end).timeIntervalSince(began))
        var s = on < Self.spinUp ? on * on / (2 * Self.spinUp) : on - Self.spinUp / 2
        if ended != nil {
            let off = min(Self.spinDown, max(0, t.timeIntervalSince(end)))
            s += min(1, on / Self.spinUp) * (off - off * off / (2 * Self.spinDown))
        }
        return s / 1.8
    }

    /// How much of Deck B's own record shows, once this one has stopped
    func gone(at t: Date) -> Double {
        guard let ended else { return 0 }
        return min(1, max(0, (t.timeIntervalSince(ended) - Self.spinDown) / Self.fade))
    }
}

/// The warm-up record: plain vinyl with a white label, like a DJ's own pressing. Only the label turns, as nothing else
/// on it would show that it does
struct WarmUpFace: View {
    let diameter: CGFloat
    let turns: Double

    var body: some View {
        let u = diameter / 2 / 92.6   // Drawn for a record 92.6 across from the middle
        ZStack {
            Circle().fill(Color(hex: 0x0b0c0d))
            // Two wider gaps between the grooves
            ForEach([52.0, 71.0], id: \.self) { r in
                Circle().stroke(Color(hex: 0x1b1d1f), lineWidth: 1.6 * u).frame(width: r * 2 * u, height: r * 2 * u)
            }
            // The light on the grooves stays where it is
            Circle().fill(AngularGradient(stops: [.init(color: .clear, location: 0), .init(color: .white.opacity(0.03), location: 0.08),
                                                  .init(color: .clear, location: 0.2), .init(color: .clear, location: 0.5),
                                                  .init(color: .white.opacity(0.15), location: 0.625), .init(color: .clear, location: 0.75),
                                                  .init(color: .clear, location: 1)], center: .center))
            Circle().fill(AngularGradient(stops: [.init(color: .clear, location: 0.03), .init(color: .white.opacity(0.09), location: 0.125),
                                                  .init(color: .clear, location: 0.22)], center: .center))
            WarmUpLabel(u: u).rotationEffect(.degrees((turns - turns.rounded(.down)) * 360))
        }
        .frame(width: diameter, height: diameter)
    }
}

private struct WarmUpLabel: View {
    let u: CGFloat
    private static let words = Array("Warm-up • Nightshift • "), top = 7   // "Warm-up", at the top

    var body: some View {
        Canvas { ctx, size in
            let c = CGPoint(x: size.width / 2, y: size.height / 2)
            func circle(_ r: CGFloat) -> Path { Path(ellipseIn: CGRect(x: c.x - r * u, y: c.y - r * u, width: r * 2 * u, height: r * 2 * u)) }
            ctx.fill(circle(33), with: .color(Color(hex: 0xdfe3e3)))
            for r in [31.2, 15] { ctx.stroke(circle(r), with: .color(.black.opacity(0.13)), lineWidth: 0.6) }
            // The words run all the way around, what is left over spread between the letters
            let radius = 20.6 * u
            let letters = Self.words.map { ctx.resolve(Text(String($0)).font(.system(size: 9.4 * u, weight: .bold)).foregroundStyle(Color(hex: 0x17191a))) }
            let widths = letters.map { $0.measure(in: size).width }
            let gap = (2 * .pi * radius - widths.reduce(0, +)) / CGFloat(widths.count)
            var x = -(widths.prefix(Self.top).reduce(0, +) + gap * CGFloat(Self.top - 1)) / 2
            for (letter, width) in zip(letters, widths) {
                var turned = ctx
                turned.translateBy(x: c.x, y: c.y)
                turned.rotate(by: .radians((x + width / 2) / radius))
                let box = letter.measure(in: size)
                turned.draw(letter, at: CGPoint(x: -width / 2, y: -radius - letter.firstBaseline(in: box)), anchor: .topLeading)
                x += width + gap
            }
            ctx.fill(circle(2.6), with: .color(.black))
        }
        .frame(width: 68 * u, height: 68 * u)
    }
}
