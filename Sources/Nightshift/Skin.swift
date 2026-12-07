import AppKit
import SwiftUI

/// Colors and small hardware-style controls shared by the console. Everything is drawn in SwiftUI; there are no image assets.
enum Skin {
    static let amber = Color(red: 1.0, green: 0.62, blue: 0.16)
    static let cyan = Color(red: 0.25, green: 0.86, blue: 0.96)
    static let green = Color(red: 0.35, green: 0.95, blue: 0.45)
    static let red = Color(red: 1.0, green: 0.27, blue: 0.23)
    static let label = Color(white: 0.62)
    static let cueColors: [Color] = [red, amber, green, cyan]

    static func tint(_ id: DeckID) -> Color { id == .a ? amber : cyan }

    static func caption(_ size: CGFloat = 8) -> Font {
        .system(size: size, weight: .semibold, design: .rounded)
    }
}

private struct SnapshotKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// True while rendering an offscreen snapshot, where AppKit-backed views can't be drawn
    var isSnapshot: Bool {
        get { self[SnapshotKey.self] }
        set { self[SnapshotKey.self] = newValue }
    }
}

/// A brushed, anodized metal plate with a beveled edge
struct MetalPlate: View {
    var corner: CGFloat = 12

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: corner, style: .continuous)
        ZStack {
            shape.fill(LinearGradient(colors: [Color(white: 0.23), Color(white: 0.13)],
                                      startPoint: .top, endPoint: .bottom))
            // Brushed grain: fine horizontal lines
            Canvas { ctx, size in
                var y: CGFloat = 0.5
                var seed: UInt32 = 7
                while y < size.height {
                    seed = seed &* 1_664_525 &+ 1_013_904_223
                    let a = Double(seed >> 24) / 255 * 0.05
                    var p = Path()
                    p.move(to: CGPoint(x: 0, y: y))
                    p.addLine(to: CGPoint(x: size.width, y: y))
                    ctx.stroke(p, with: .color(.white.opacity(a)), lineWidth: 0.5)
                    y += 1
                }
            }
            .clipShape(shape)
            shape.strokeBorder(LinearGradient(colors: [Color.white.opacity(0.28), Color.white.opacity(0.04),
                                                       Color.black.opacity(0.5)],
                                              startPoint: .top, endPoint: .bottom), lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.6), radius: 3, y: 2)
    }
}

/// A recessed well, for displays and fader tracks
struct Well: View {
    var corner: CGFloat = 4

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: corner, style: .continuous)
        shape.fill(Color.black.opacity(0.75))
            .overlay(shape.strokeBorder(LinearGradient(colors: [Color.black, Color.white.opacity(0.16)],
                                                       startPoint: .top, endPoint: .bottom), lineWidth: 1))
    }
}

/// Shared spacing for the mixer, so its rows and columns sit on one grid
enum Grid {
    static let column: CGFloat = 6     // Gap between columns
    static let row: CGFloat = 6        // Gap between rows
    static let labelGap: CGFloat = 2   // Gap between a control and its label
    static let labelSize: CGFloat = 7
    static let sliderHeight: CGFloat = 16
}

/// Mouse and trackpad input for a fader, as an AppKit view so it also gets scroll events: click or drag anywhere
/// on the track to set, two-finger scroll to nudge, Option-click or double-click to reset.
struct FaderInput: NSViewRepresentable {
    let vertical: Bool
    /// Half the cap's length: the track is that much shorter than the view at each end
    let inset: CGFloat
    let onSet: (Double) -> Void     // Position along the track, 0…1
    let onNudge: (Double) -> Void   // Change along the track, as a fraction of its length
    let onReset: () -> Void

    func makeNSView(context: Context) -> FaderInputView {
        let v = FaderInputView()
        update(v)
        return v
    }

    func updateNSView(_ nsView: FaderInputView, context: Context) { update(nsView) }

    private func update(_ v: FaderInputView) {
        v.vertical = vertical
        v.inset = inset
        v.onSet = onSet
        v.onNudge = onNudge
        v.onReset = onReset
    }
}

final class FaderInputView: NSView {
    var vertical = false
    var inset: CGFloat = 0
    var onSet: ((Double) -> Void)?
    var onNudge: ((Double) -> Void)?
    var onReset: (() -> Void)?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private var trackLength: CGFloat { max(1, (vertical ? bounds.height : bounds.width) - inset * 2) }

    private func fraction(_ event: NSEvent) -> Double {
        let p = convert(event.locationInWindow, from: nil)
        // AppKit's y axis points up, so a vertical fader's top is 1
        let along = (vertical ? (isFlipped ? bounds.height - p.y : p.y) : p.x) - inset
        return Double(min(1, max(0, along / trackLength)))
    }

    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.option) || event.clickCount == 2 {
            onReset?()
        } else {
            onSet?(fraction(event))
        }
    }

    override func mouseDragged(with event: NSEvent) {
        if event.modifierFlags.contains(.option) { return }
        onSet?(fraction(event))
    }

    override func scrollWheel(with event: NSEvent) {
        if !event.momentumPhase.isEmpty { return }
        var dx = Double(event.scrollingDeltaX), dy = Double(event.scrollingDeltaY)
        if !event.hasPreciseScrollingDeltas { dx *= 8; dy *= 8 }
        // Normalize to the direction the fingers actually moved, regardless of the natural-scrolling setting
        if !event.isDirectionInvertedFromDevice { dx = -dx; dy = -dy }
        // Fingers right pushes a horizontal fader right; fingers up pushes a vertical one up
        let points = vertical ? -dy : dx
        if points != 0 { onNudge?(points / Double(trackLength)) }
    }
}

/// What a fader needs to turn a track position into a value
private struct FaderMath {
    let range: ClosedRange<Double>
    let bipolar: Bool

    var span: Double { range.upperBound - range.lowerBound }
    func fraction(_ value: Double) -> Double { (value - range.lowerBound) / span }
    func value(at fraction: Double) -> Double {
        var f = min(1, max(0, fraction))
        if bipolar && abs(f - 0.5) < 0.05 { f = 0.5 }   // Center detent
        return range.lowerBound + f * span
    }
    func nudged(_ value: Double, by delta: Double) -> Double {
        min(range.upperBound, max(range.lowerBound, value + delta * span))
    }
}

/// The metal cap shared by the faders
private struct FaderCap: View {
    let vertical: Bool

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 2.5, style: .continuous)
        shape.fill(LinearGradient(colors: [Color(white: 0.80), Color(white: 0.38)], startPoint: .top, endPoint: .bottom))
            .overlay(shape.strokeBorder(Color.black.opacity(0.7), lineWidth: 1))
            .overlay(Rectangle().fill(Color.black.opacity(0.75))
                .frame(width: vertical ? nil : 1.5, height: vertical ? 1.5 : nil))
            .shadow(color: .black.opacity(0.7), radius: 1.5, y: 1.5)
    }
}

/// Short horizontal fader with its label underneath. `bipolar` fills from the center and snaps to it.
struct HSlider: View {
    let label: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    var reset: Double
    var tint: Color = Color(white: 0.85)
    var bipolar = false

    @Environment(\.isSnapshot) private var isSnapshot
    private let capW: CGFloat = 9

    var body: some View {
        let math = FaderMath(range: range, bipolar: bipolar)
        let f = math.fraction(value)
        let origin = bipolar ? 0.5 : 0.0
        VStack(spacing: Grid.labelGap) {
            GeometryReader { geo in
                let travel = max(1, geo.size.width - capW)
                ZStack(alignment: .leading) {
                    // Tick marks along the top
                    HStack(spacing: 0) {
                        ForEach(0..<5, id: \.self) { i in
                            Rectangle().fill(Color.white.opacity(i == 2 && bipolar ? 0.55 : 0.22))
                                .frame(width: 1, height: i == 2 ? 4 : 2.5)
                            if i < 4 { Spacer(minLength: 0) }
                        }
                    }
                    .padding(.horizontal, capW / 2)
                    .frame(maxHeight: .infinity, alignment: .top)
                    Well(corner: 2).frame(height: 4).padding(.horizontal, 2).offset(y: 2)
                    Capsule().fill(tint)
                        .frame(width: max(0, travel * abs(f - origin)), height: 2)
                        .offset(x: capW / 2 + travel * min(f, origin), y: 2)
                        .shadow(color: tint.opacity(0.7), radius: 1.5)
                    FaderCap(vertical: false)
                        .frame(width: capW, height: 12)
                        .offset(x: travel * f, y: 2)
                    if !isSnapshot {
                        FaderInput(vertical: false, inset: capW / 2,
                                   onSet: { value = math.value(at: $0) },
                                   onNudge: { value = math.nudged(value, by: $0) },
                                   onReset: { value = reset })
                    }
                }
            }
            .frame(height: Grid.sliderHeight)
            Text(label).font(Skin.caption(Grid.labelSize)).foregroundStyle(Skin.label).lineLimit(1).fixedSize()
        }
        .help("\(label): drag or two-finger scroll, Option-click to reset")
    }
}

/// Vertical channel fader with its label underneath
struct VFader: View {
    let label: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    var reset: Double
    var tint: Color = Color(white: 0.85)

    @Environment(\.isSnapshot) private var isSnapshot
    private let capH: CGFloat = 10

    var body: some View {
        let math = FaderMath(range: range, bipolar: false)
        let f = math.fraction(value)
        let unity = math.fraction(reset)
        VStack(spacing: Grid.labelGap) {
            GeometryReader { geo in
                let travel = max(1, geo.size.height - capH)
                ZStack(alignment: .bottom) {
                    // Tick marks on both sides, with a longer one at the default
                    ForEach(0..<7, id: \.self) { i in
                        let at = Double(i) / 6
                        let major = abs(at - unity) < 0.09
                        HStack {
                            Rectangle().fill(Color.white.opacity(major ? 0.55 : 0.2)).frame(width: major ? 7 : 4, height: 1)
                            Spacer(minLength: 0)
                            Rectangle().fill(Color.white.opacity(major ? 0.55 : 0.2)).frame(width: major ? 7 : 4, height: 1)
                        }
                        .frame(width: 34)
                        .offset(y: -(capH / 2 + travel * at))
                    }
                    Well(corner: 2).frame(width: 4).padding(.vertical, 2)
                    Capsule().fill(tint)
                        .frame(width: 2, height: max(0, travel * f))
                        .offset(y: -capH / 2)
                        .shadow(color: tint.opacity(0.7), radius: 1.5)
                    FaderCap(vertical: true)
                        .frame(width: 20, height: capH)
                        .offset(y: -travel * f)
                    if !isSnapshot {
                        FaderInput(vertical: true, inset: capH / 2,
                                   onSet: { value = math.value(at: $0) },
                                   onNudge: { value = math.nudged(value, by: $0) },
                                   onReset: { value = reset })
                    }
                }
                .frame(width: geo.size.width, height: geo.size.height, alignment: .bottom)
            }
            Text(label).font(Skin.caption(Grid.labelSize)).foregroundStyle(Skin.label).lineLimit(1).fixedSize()
        }
        .help("\(label): drag or two-finger scroll, Option-click to reset")
    }
}

/// A rubber hot-cue pad that glows when its cue is set
struct CuePad: View {
    let number: Int
    let lit: Bool
    let color: Color
    /// `clear` is true when Shift or Option is held
    let action: (_ clear: Bool) -> Void

    var body: some View {
        Button {
            let m = NSEvent.modifierFlags
            action(m.contains(.shift) || m.contains(.option))
        } label: {
            let shape = RoundedRectangle(cornerRadius: 5, style: .continuous)
            ZStack {
                shape.fill(lit
                    ? LinearGradient(colors: [color.opacity(0.95), color.opacity(0.55)], startPoint: .top, endPoint: .bottom)
                    : LinearGradient(colors: [Color(white: 0.20), Color(white: 0.11)], startPoint: .top, endPoint: .bottom))
                shape.strokeBorder(LinearGradient(colors: [Color.white.opacity(lit ? 0.6 : 0.18), Color.black.opacity(0.6)],
                                                  startPoint: .top, endPoint: .bottom), lineWidth: 1)
                Text("\(number)")
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .foregroundStyle(lit ? Color.black.opacity(0.75) : color.opacity(0.55))
            }
            .shadow(color: lit ? color.opacity(0.75) : .black.opacity(0.5), radius: lit ? 5 : 1, y: lit ? 0 : 1)
        }
        .buttonStyle(.plain)
        .help("Hot cue \(number): click to set or jump, Shift-click to clear")
    }
}

/// A small transport button with an LED
struct DeckButton: View {
    let title: String
    var led: Color = Skin.green
    var active = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            let shape = RoundedRectangle(cornerRadius: 4, style: .continuous)
            HStack(spacing: 4) {
                Circle()
                    .fill(active ? led : Color(white: 0.08))
                    .frame(width: 5, height: 5)
                    .shadow(color: active ? led : .clear, radius: 3)
                Text(title).font(Skin.caption(8)).foregroundStyle(Color(white: active ? 0.95 : 0.72))
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 6)
            .frame(maxWidth: .infinity)
            .frame(height: 19)
            .background(shape.fill(LinearGradient(colors: [Color(white: 0.27), Color(white: 0.15)],
                                                  startPoint: .top, endPoint: .bottom)))
            .overlay(shape.strokeBorder(LinearGradient(colors: [Color.white.opacity(0.25), Color.black.opacity(0.6)],
                                                       startPoint: .top, endPoint: .bottom), lineWidth: 1))
            .shadow(color: .black.opacity(0.5), radius: 1, y: 1)
        }
        .buttonStyle(.plain)
    }
}

/// Vertical LED level meter
struct LEDMeter: View {
    let peak: Float
    var segments = 9

    var body: some View {
        let db = peak > 0.000_01 ? 20 * log10(Double(peak)) : -90
        let level = max(0, min(1, (db + 36) / 36))
        VStack(spacing: 1.5) {
            ForEach((0..<segments).reversed(), id: \.self) { i in
                let on = level * Double(segments) > Double(i) + 0.01
                let color = i >= segments - 1 ? Skin.red : (i >= segments - 3 ? Skin.amber : Skin.green)
                RoundedRectangle(cornerRadius: 1)
                    .fill(on ? color : color.opacity(0.13))
                    .shadow(color: on ? color.opacity(0.8) : .clear, radius: 1.5)
            }
        }
        .frame(width: 7)
    }
}

/// Horizontal crossfader with a metal cap. 0 = Deck A, 1 = Deck B. Double-click to center.
struct Crossfader: View {
    @Binding var value: Double

    var body: some View {
        GeometryReader { geo in
            let capW: CGFloat = 20
            let travel = geo.size.width - capW
            ZStack(alignment: .leading) {
                // Scale marks
                HStack(spacing: 0) {
                    ForEach(0..<11, id: \.self) { i in
                        Rectangle().fill(Color.white.opacity(i == 5 ? 0.5 : 0.2))
                            .frame(width: 1, height: i % 5 == 0 ? 7 : 4)
                        if i < 10 { Spacer(minLength: 0) }
                    }
                }
                .padding(.horizontal, capW / 2)
                .frame(maxHeight: .infinity, alignment: .top)
                // Slot
                Well(corner: 2).frame(height: 5).padding(.horizontal, 4).offset(y: 3)
                // Cap
                let shape = RoundedRectangle(cornerRadius: 3, style: .continuous)
                shape.fill(LinearGradient(colors: [Color(white: 0.78), Color(white: 0.36)],
                                          startPoint: .top, endPoint: .bottom))
                    .overlay(shape.strokeBorder(Color.black.opacity(0.7), lineWidth: 1))
                    .overlay(Rectangle().fill(Color.black.opacity(0.75)).frame(width: 2))
                    .frame(width: capW, height: 22)
                    .shadow(color: .black.opacity(0.7), radius: 2, y: 2)
                    .offset(x: travel * value, y: 3)
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { g in
                        value = min(1, max(0, Double((g.location.x - capW / 2) / travel)))
                    }
            )
            .simultaneousGesture(TapGesture(count: 2).onEnded { value = 0.5 })
        }
        .frame(height: 28)
        .help("Crossfader: A on the left, B on the right. Double-click to center.")
    }
}

/// A tiny two-position switch
struct MiniSwitch: View {
    let left: String
    let right: String
    @Binding var isRight: Bool

    var body: some View {
        HStack(spacing: 4) {
            Text(left).foregroundStyle(isRight ? Skin.label.opacity(0.6) : Color.white)
            ZStack(alignment: isRight ? .trailing : .leading) {
                Well(corner: 5).frame(width: 20, height: 10)
                Circle()
                    .fill(LinearGradient(colors: [Color(white: 0.8), Color(white: 0.4)], startPoint: .top, endPoint: .bottom))
                    .frame(width: 8, height: 8)
                    .padding(1)
            }
            Text(right).foregroundStyle(isRight ? Color.white : Skin.label.opacity(0.6))
        }
        .font(Skin.caption(7))
        .contentShape(Rectangle())
        .onTapGesture { isRight.toggle() }
    }
}

/// LCD-style readout
struct Readout: View {
    let text: String
    var color: Color = Skin.green

    var body: some View {
        Text(text)
            .font(.system(size: 10, weight: .semibold, design: .monospaced))
            .foregroundStyle(color)
            .shadow(color: color.opacity(0.7), radius: 2)
            .lineLimit(1)
            .padding(.horizontal, 6)
            .frame(height: 16)
            .background(Well(corner: 3))
    }
}
