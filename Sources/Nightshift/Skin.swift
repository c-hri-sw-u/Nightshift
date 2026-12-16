import AppKit
import SwiftUI

/// The look of the console: matte graphite bodies with large soft corners, recessed black display windows, flat
/// keys with tiny LEDs, small spaced monospaced labels, and one accent color per deck used sparingly.
/// Everything is drawn in SwiftUI; there are no image assets.
enum Skin {
    // Body
    static let body = Color(red: 0.102, green: 0.102, blue: 0.110)
    static let bodyTop = Color(red: 0.128, green: 0.128, blue: 0.137)
    static let key = Color(red: 0.205, green: 0.205, blue: 0.22)
    static let recess = Color(red: 0.045, green: 0.045, blue: 0.05)

    // Ink
    static let offWhite = Color(red: 0.90, green: 0.89, blue: 0.86)
    static let label = Color(white: 0.50)

    // Accents
    static let orange = Color(red: 1.0, green: 0.42, blue: 0.24)
    static let ice = Color(red: 0.62, green: 0.74, blue: 1.0)
    static let green = Color(red: 0.52, green: 0.90, blue: 0.60)
    static let red = Color(red: 1.0, green: 0.33, blue: 0.30)
    static let cueColors: [Color] = [
        orange,
        Color(red: 0.96, green: 0.80, blue: 0.42),
        Color(red: 0.52, green: 0.88, blue: 0.70),
        Color(red: 0.74, green: 0.62, blue: 0.98),
    ]

    static func tint(_ id: DeckID) -> Color { id == .a ? orange : ice }

    /// Small uppercase monospaced labels, like the print on hardware
    static func caption(_ size: CGFloat = 7) -> Font {
        .system(size: size, weight: .medium, design: .monospaced)
    }

    /// The readouts, and what stands in a row with them at the top right: the mode and Stop
    static let readout = caption(9.5)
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

/// A matte, soft-cornered body: a faint light on the top edge and a soft shadow underneath, nothing else
struct Plate: View {
    var corner: CGFloat = 18

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: corner, style: .continuous)
        shape.fill(LinearGradient(colors: [Skin.bodyTop, Skin.body], startPoint: .top, endPoint: .bottom))
            .overlay(shape.strokeBorder(LinearGradient(colors: [Color.white.opacity(0.10), Color.white.opacity(0.0)],
                                                       startPoint: .top, endPoint: .center), lineWidth: 1))
            .shadow(color: .black.opacity(0.45), radius: 6, y: 3)
    }
}

/// A recessed black window, for displays and fader slots
struct Well: View {
    var corner: CGFloat = 5

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: corner, style: .continuous)
        shape.fill(Skin.recess)
            .overlay(shape.strokeBorder(LinearGradient(colors: [Color.black.opacity(0.9), Color.white.opacity(0.07)],
                                                       startPoint: .top, endPoint: .bottom), lineWidth: 1))
    }
}

/// A tiny status light
struct LED: View {
    let color: Color
    let on: Bool
    var size: CGFloat = 4

    var body: some View {
        Circle()
            .fill(on ? color : Color.black.opacity(0.55))
            .frame(width: size, height: size)
            .shadow(color: on ? color.opacity(0.7) : .clear, radius: 2)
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
    /// Knobs: dragging changes the value by how far the pointer moved, not by where it is
    var relative = false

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
        v.relative = relative
    }
}

final class FaderInputView: NSView {
    var vertical = false
    var inset: CGFloat = 0
    var onSet: ((Double) -> Void)?
    var onNudge: ((Double) -> Void)?
    var onReset: (() -> Void)?
    var relative = false

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// A knob has no track; treat a 110-point drag or scroll as its full travel
    private var trackLength: CGFloat { relative ? 110 : max(1, (vertical ? bounds.height : bounds.width) - inset * 2) }

    private func fraction(_ event: NSEvent) -> Double {
        let p = convert(event.locationInWindow, from: nil)
        // AppKit's y axis points up, so a vertical fader's top is 1
        let along = (vertical ? (isFlipped ? bounds.height - p.y : p.y) : p.x) - inset
        return Double(min(1, max(0, along / trackLength)))
    }

    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.option) || event.clickCount == 2 {
            onReset?()
        } else if !relative {
            onSet?(fraction(event))
        }
    }

    override func mouseDragged(with event: NSEvent) {
        if event.modifierFlags.contains(.option) { return }
        if relative {
            // Up or right turns it clockwise; Shift turns it a quarter as fast, for fine settings
            let fine = event.modifierFlags.contains(.shift) ? 0.25 : 1.0
            onNudge?(Double(event.deltaX - event.deltaY) / Double(trackLength) * fine)
        } else {
            onSet?(fraction(event))
        }
    }

    override func scrollWheel(with event: NSEvent) {
        if !event.momentumPhase.isEmpty { return }
        var dx = Double(event.scrollingDeltaX), dy = Double(event.scrollingDeltaY)
        if !event.hasPreciseScrollingDeltas { dx *= 8; dy *= 8 }
        // Normalize to the direction the fingers actually moved, regardless of the natural-scrolling setting
        if !event.isDirectionInvertedFromDevice { dx = -dx; dy = -dy }
        // Fingers right pushes a horizontal fader right (or fingers up, for a mouse wheel or an up-and-down swipe);
        // fingers up pushes a vertical one up
        let points = relative ? dx - dy : (vertical ? -dy : (abs(dx) >= abs(dy) ? dx : -dy))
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

/// The flat matte cap shared by the faders
struct FaderCap: View {
    let vertical: Bool

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 3, style: .continuous)
        shape.fill(LinearGradient(colors: [Skin.offWhite, Skin.offWhite.opacity(0.84)], startPoint: .top, endPoint: .bottom))
            .overlay(Capsule().fill(Color.black.opacity(0.45))
                .frame(width: vertical ? nil : 1, height: vertical ? 1 : nil)
                .padding(vertical ? .horizontal : .vertical, 2.5))
            .shadow(color: .black.opacity(0.5), radius: 1.5, y: 1)
    }
}

private struct FaderLabel: View {
    let text: String

    var body: some View {
        Text(text).font(Skin.caption(Grid.labelSize)).tracking(0.6).foregroundStyle(Skin.label).lineLimit(1).fixedSize()
    }
}

/// Vertical channel fader with its label underneath
struct VFader: View {
    let label: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    var reset: Double
    var tint: Color = Skin.offWhite
    /// Fill from the default mark rather than from the bottom (a pitch fader)
    var fromMark = false
    /// Where a held key has put the fader, if one is held: the cap shows it, the value stays
    var held: Double?

    @Environment(\.isSnapshot) private var isSnapshot
    private let capH: CGFloat = 9

    var body: some View {
        let math = FaderMath(range: range, bipolar: false)
        let f = math.fraction(held ?? value)
        let unity = math.fraction(reset)
        VStack(spacing: Grid.labelGap) {
            GeometryReader { geo in
                let travel = max(1, geo.size.height - capH)
                ZStack(alignment: .bottom) {
                    // One mark at the default position
                    HStack {
                        Rectangle().fill(Color.white.opacity(0.3)).frame(width: 5, height: 1)
                        Spacer(minLength: 0)
                        Rectangle().fill(Color.white.opacity(0.3)).frame(width: 5, height: 1)
                    }
                    .frame(width: 30)
                    .offset(y: -(capH / 2 + travel * unity))
                    Well(corner: 3).frame(width: 6)
                    let base = fromMark ? unity : 0
                    Capsule().fill(tint.opacity(0.9))
                        .frame(width: 2, height: max(0, travel * abs(f - base)))
                        .offset(y: -capH / 2 - travel * min(f, base))
                    FaderCap(vertical: true)
                        .frame(width: 18, height: capH)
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
            FaderLabel(text: label)
        }
        .help("\(label): drag or two-finger scroll, Option-click to reset")
    }
}

/// A small matte knob. A thin arc shows the value: from the top in either direction when `bipolar`, otherwise
/// from the start of the travel. Drag up or right (or two-finger scroll) to turn, Shift for fine steps;
/// Option-click or double-click returns to the default.
struct Knob: View {
    let label: String
    @Binding var value: Double
    var range: ClosedRange<Double> = -1...1
    var reset: Double = 0
    var bipolar = true
    var tint: Color = Skin.offWhite
    var size: CGFloat = 17
    /// When set, the label under the knob is a kill key for this band
    var kill: Binding<Bool>?
    /// Added for display only (a pitch bend while it is held): the pointer shows value + offset, and the part
    /// between the two is drawn brighter. The value itself doesn't change.
    var offset: Double = 0
    /// The centre (the reset value) of a bipolar knob, as on a mixer: `.snap` catches the knob there and holds it
    /// until it is turned a little further, `.tick` only gives a tick on the trackpad as it passes
    var centre: Centre?

    enum Centre { case snap, tick }

    @Environment(\.isSnapshot) private var isSnapshot
    /// Turning done while the knob is held at its centre, not yet enough to leave it
    @State private var pull: Double = 0

    /// How far past the centre a knob is held there (a fraction of its whole turn)
    private static let hold = 0.06

    private func turn(_ delta: Double, _ math: FaderMath) {
        let next = math.nudged(value, by: delta)
        let mode = centre ?? (bipolar && reset == 0 ? Centre.snap : nil)
        guard let mode, next != value else { value = next; return }
        let fine = NSEvent.modifierFlags.contains(.shift)
        let c = reset
        if mode == .snap && !fine {
            if value == c {
                // Held at the centre: it takes a little more turning to come out
                pull += delta
                if abs(pull) >= Self.hold {
                    value = math.nudged(c, by: pull - (pull > 0 ? Self.hold : -Self.hold))
                    pull = 0
                }
                return
            }
            // Coming into the centre, or across it: caught there
            if (value - c) * (next - c) <= 0 || abs(next - c) < (math.range.upperBound - math.range.lowerBound) * 0.01 {
                value = c
                pull = 0
                tick()
                return
            }
        } else if (value - c) * (next - c) <= 0 && value != c {
            tick()
        }
        value = next
    }

    private func tick() {
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
    }

    var body: some View {
        let math = FaderMath(range: range, bipolar: false)
        let set = min(1, max(0, math.fraction(value)))   // 0…1 across 270 degrees
        let f = min(1, max(0, math.fraction(value + offset)))
        let origin = bipolar ? 0.5 : 0.0
        VStack(spacing: Grid.labelGap) {
            ZStack {
                Circle().trim(from: 0, to: 0.75)
                    .stroke(Color.white.opacity(0.09), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
                    .rotationEffect(.degrees(135))
                Circle().trim(from: min(set, origin) * 0.75, to: max(set, origin) * 0.75)
                    .stroke(tint, style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
                    .rotationEffect(.degrees(135))
                if offset != 0 {
                    Circle().trim(from: min(f, set) * 0.75, to: max(f, set) * 0.75)
                        .stroke(Skin.offWhite, style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
                        .rotationEffect(.degrees(135))
                }
                Circle().fill(Skin.key)
                    .overlay(Circle().strokeBorder(LinearGradient(colors: [Color.white.opacity(0.12), .clear],
                                                                  startPoint: .top, endPoint: .bottom), lineWidth: 1))
                    .padding(3.5)
                    .shadow(color: .black.opacity(0.4), radius: 1.5, y: 1)
                Capsule().fill(Skin.offWhite)
                    .frame(width: 1.5, height: size * 0.24)
                    .offset(y: -size * 0.19)
                    .rotationEffect(.degrees(-135 + 270 * f))
                    .animation(.easeOut(duration: 0.12), value: offset)
                if !isSnapshot {
                    FaderInput(vertical: true, inset: 0,
                               onSet: { _ in },
                               onNudge: { turn($0, math) },
                               onReset: { value = reset; pull = 0 },
                               relative: true)
                }
            }
            .frame(width: size + 4, height: size + 4)
            if let kill {
                KillKey(label: label, on: kill, tint: tint)
            } else {
                FaderLabel(text: label)
            }
        }
        .help("\(label): drag up or two-finger scroll to turn (Shift for fine), Option-click to reset")
    }
}

/// The label under an EQ knob, as a key: it takes that band out while lit. Click to switch it; Option-click
/// kills only for as long as the button is held.
struct KillKey: View {
    let label: String
    @Binding var on: Bool
    let tint: Color

    @State private var pressed = false
    @State private var momentary = false

    var body: some View {
        Text(label)
            .font(Skin.caption(Grid.labelSize)).tracking(0.6)
            .foregroundStyle(on ? Color.black.opacity(0.85) : Skin.label)
            .lineLimit(1).fixedSize()
            .frame(width: 25, height: 11)
            .background(Capsule().fill(on ? tint : Skin.key))
            .overlay(Capsule().strokeBorder(LinearGradient(colors: [Color.white.opacity(0.09), .clear],
                                                           startPoint: .top, endPoint: .bottom), lineWidth: 1))
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in
                        guard !pressed else { return }
                        pressed = true
                        momentary = NSEvent.modifierFlags.contains(.option)
                        on = momentary ? true : !on
                    }
                    .onEnded { _ in
                        pressed = false
                        if momentary { on = false }
                    }
            )
            .help("Kill \(label): click to take this band out or bring it back. Option-click kills only while held.")
    }
}

/// A tiny switch key for a title row, lit in `tint` while on
struct TitleKey: View {
    let title: String
    let on: Bool
    let tint: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(Skin.caption(Grid.labelSize)).tracking(0.2)
                .foregroundStyle(on ? Color.black.opacity(0.85) : Skin.label)
                .lineLimit(1).fixedSize()
                .frame(width: 23, height: 11)
                .background(Capsule().fill(on ? tint : Skin.key))
                .overlay(Capsule().strokeBorder(LinearGradient(colors: [Color.white.opacity(0.09), .clear],
                                                               startPoint: .top, endPoint: .bottom), lineWidth: 1))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// A small key that reports being pressed and let go, lit in the deck's color while `active`
struct ChipKey: View {
    let title: String
    let active: Bool
    let tint: Color
    let onPress: (_ down: Bool) -> Void

    @State private var pressed = false

    var body: some View {
        Text(title)
            .font(Skin.caption(7)).tracking(0.3)
            .foregroundStyle(active ? Color.black.opacity(0.85) : Color(white: 0.66))
            .lineLimit(1).fixedSize()
            .frame(maxWidth: .infinity)
            .frame(height: 19)
            .background(Capsule().fill(active ? tint : Skin.key))
            .overlay(Capsule().strokeBorder(LinearGradient(colors: [Color.white.opacity(0.09), .clear],
                                                           startPoint: .top, endPoint: .bottom), lineWidth: 1))
            .shadow(color: .black.opacity(0.35), radius: 1.5, y: 1)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in
                        guard !pressed else { return }
                        pressed = true
                        onPress(true)
                    }
                    .onEnded { _ in
                        pressed = false
                        onPress(false)
                    }
            )
    }
}

/// A flat hot-cue key. Its LED lights in the cue's color when the cue is set.
struct CuePad: View {
    let number: Int
    let lit: Bool
    let color: Color
    /// A lit pad that is not the one in use glows dimly
    var bright = true
    var hint = ""
    /// Shown instead of the number (Deck B in drum mode: the drum this pad plays)
    var title: String?
    var flash = false
    /// `clear` is true when Shift or Option is held
    let action: (_ clear: Bool) -> Void

    var body: some View {
        Group {
            let shape = RoundedRectangle(cornerRadius: 7, style: .continuous)
            ZStack {
                shape.fill(flash ? Color(white: 0.34) : Skin.key)
                shape.strokeBorder(LinearGradient(colors: [Color.white.opacity(0.09), .clear],
                                                  startPoint: .top, endPoint: .bottom), lineWidth: 1)
                if let title {
                    Text(title)
                        .font(Skin.caption(7)).tracking(0.3)
                        .foregroundStyle(flash ? Skin.offWhite : Color(white: 0.66))
                        .lineLimit(1).fixedSize()
                } else {
                    Text("\(number)")
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundStyle(lit && bright ? Skin.offWhite : Skin.label)
                }
                LED(color: color.opacity(bright ? 1 : 0.45), on: lit, size: 4)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                    .padding(4)
            }
            .shadow(color: .black.opacity(0.35), radius: 1.5, y: 1)
        }
        .onPress {
            let m = NSEvent.modifierFlags
            action(m.contains(.shift) || m.contains(.option))
        }
        .help(hint.isEmpty ? "Hot cue \(number): click to set or jump, Shift-click to clear" : hint)
    }
}

/// A flat pill key with an LED
struct DeckButton: View {
    let title: String
    var led: Color = Skin.green
    var active = false
    let action: () -> Void

    var body: some View {
        Group {
            HStack(spacing: 5) {
                LED(color: led, on: active)
                Text(title).font(Skin.caption(7)).tracking(0.3)
                    .foregroundStyle(active ? Skin.offWhite : Color(white: 0.66))
                    .lineLimit(1).fixedSize()
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 7)
            .frame(maxWidth: .infinity)
            .frame(height: 19)
            .background(Capsule().fill(Skin.key))
            .overlay(Capsule().strokeBorder(LinearGradient(colors: [Color.white.opacity(0.09), .clear],
                                                           startPoint: .top, endPoint: .bottom), lineWidth: 1))
            .shadow(color: .black.opacity(0.35), radius: 1.5, y: 1)
        }
        .onPress(action)
    }
}

/// LOOP and its length in beats in one key: a press toggles the loop, a drag up or down doubles or halves the length.
/// While a loop plays, a thin line along the bottom shows where in it the deck is.
struct LoopKey: View {
    let beats: Double
    let active: Bool
    let enabled: Bool
    let progress: Double?
    let tint: Color
    let onToggle: () -> Void
    let onChange: (Int) -> Void

    @State private var dragged = 0.0
    @State private var moved = false

    var body: some View {
        let size = beats == 0.5 ? "½" : String(Int(beats))
        HStack(spacing: 2) {
            Image(systemName: "repeat").font(.system(size: 7, weight: .bold))
            Text(size).font(Skin.caption(8))
        }
            .foregroundStyle(active ? Color.black.opacity(0.85) : Color(white: 0.66))
            .lineLimit(1).fixedSize()
            .frame(maxWidth: .infinity)
            .frame(height: 19)
            .background(Capsule().fill(active ? tint : Skin.key))
            .overlay(alignment: .bottom) {
                if let progress {
                    GeometryReader { g in
                        Capsule().fill(Color.black.opacity(0.55))
                            .frame(width: max(2, (g.size.width - 16) * progress), height: 1.5)
                            .offset(x: 8, y: g.size.height - 4)
                    }
                }
            }
            .overlay(Capsule().strokeBorder(LinearGradient(colors: [Color.white.opacity(0.09), .clear],
                                                           startPoint: .top, endPoint: .bottom), lineWidth: 1))
            .shadow(color: .black.opacity(0.35), radius: 1.5, y: 1)
            .opacity(enabled || active ? 1 : 0.4)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { v in
                        let steps = Int((-v.translation.height / 14).rounded(.towardZero))
                        if steps != Int(dragged) {
                            onChange(steps - Int(dragged))
                            dragged = Double(steps)
                            moved = true
                        }
                    }
                    .onEnded { _ in
                        if !moved { onToggle() }
                        dragged = 0
                        moved = false
                    }
            )
    }
}

/// Acts when the button goes down, not when it comes back up: on an instrument, the release is too late
private struct PressAction: ViewModifier {
    let action: () -> Void
    @State private var pressed = false

    func body(content: Content) -> some View {
        content
            .contentShape(Rectangle())
            .opacity(pressed ? 0.8 : 1)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in
                        guard !pressed else { return }
                        pressed = true
                        action()
                    }
                    .onEnded { _ in pressed = false }
            )
    }
}

extension View {
    func onPress(_ action: @escaping () -> Void) -> some View { modifier(PressAction(action: action)) }
}

/// Level meter: a column of small segments, off-white with an orange top
struct LEDMeter: View {
    let peak: Float
    var segments = 9

    var body: some View {
        let db = peak > 0.000_01 ? 20 * log10(Double(peak)) : -90
        let level = max(0, min(1, (db + 36) / 36))
        VStack(spacing: 1.5) {
            ForEach((0..<segments).reversed(), id: \.self) { i in
                let on = level * Double(segments) > Double(i) + 0.01
                let color = i >= segments - 2 ? Skin.orange : Skin.offWhite
                Capsule().fill(on ? color : Color.white.opacity(0.07))
            }
        }
        .frame(width: 6)
    }
}

/// Horizontal crossfader. 0 = Deck A, 1 = Deck B. Double-click to center.
struct Crossfader: View {
    @Binding var value: Double
    /// Where a held cut key has thrown the cap, if one is held
    var held: Double?

    @Environment(\.isSnapshot) private var isSnapshot

    var body: some View {
        GeometryReader { geo in
            let capW: CGFloat = 18
            let travel = geo.size.width - capW
            ZStack(alignment: .leading) {
                Well(corner: 4).frame(height: 8)
                Rectangle().fill(Color.white.opacity(0.25)).frame(width: 1, height: 8)
                    .offset(x: capW / 2 + travel * 0.5 - 0.5)
                FaderCap(vertical: false)
                    .frame(width: capW, height: 22)
                    .offset(x: travel * (held ?? value))
            }
            .frame(height: geo.size.height)
            // Like the other faders: click or drag to set, two-finger scroll to slide, double-click to centre
            .overlay {
                if !isSnapshot {
                    FaderInput(vertical: false, inset: capW / 2,
                               onSet: { value = $0 },
                               onNudge: { value = min(1, max(0, value + $0)) },
                               onReset: { value = 0.5 })
                }
            }
        }
        .frame(height: 22)
        .help("Crossfader: A on the left, B on the right. Drag, or slide two fingers on the trackpad over it. Double-click or Option-click to centre.")
    }
}

/// A tiny two-position switch
struct MiniSwitch: View {
    let left: String
    let right: String
    @Binding var isRight: Bool

    var body: some View {
        HStack(spacing: 5) {
            Text(left).foregroundStyle(isRight ? Skin.label.opacity(0.7) : Skin.offWhite)
            ZStack(alignment: isRight ? .trailing : .leading) {
                Well(corner: 5).frame(width: 20, height: 10)
                Circle().fill(Skin.offWhite).frame(width: 6, height: 6).padding(2)
            }
            Text(right).foregroundStyle(isRight ? Skin.offWhite : Skin.label.opacity(0.7))
        }
        .font(Skin.caption(7)).tracking(0.6)
        .contentShape(Rectangle())
        .onTapGesture { isRight.toggle() }
    }
}

/// A dropdown, as the website draws them: a soft dark pill with an icon, or a small recessed window like the readouts
/// beside it; the current choice and a thin arrow. A click opens a menu under it. The app's own drawing and an NSMenu, as SwiftUI's Menu drops its label's shape and spacing.
struct Dropdown<Icon: View>: View {
    let title: String
    var recessed = false
    /// Fills the menu each time it opens
    let build: (NSMenu) -> Void
    @ViewBuilder let icon: Icon

    @Environment(\.isSnapshot) private var isSnapshot
    @State private var anchor = MenuAnchor()
    @State private var hovering = false
    @State private var open = false

    var body: some View {
        HStack(spacing: recessed ? 4.5 : 5) {
            icon
            Text(title)
                .font(recessed ? Skin.readout : .system(size: 10, weight: .medium))
                .foregroundStyle(recessed ? Skin.label : Color(red: 0.945, green: 0.937, blue: 0.902))
                .lineLimit(1)
            Chevron()
                .stroke(Skin.label, style: StrokeStyle(lineWidth: 1.3, lineCap: .round, lineJoin: .round))
                .frame(width: 5.2, height: 2.6)
                .padding(.horizontal, 0.9)
        }
        .padding(.horizontal, recessed ? 7 : 8)
        .frame(height: recessed ? 17 : 20)
        .background {
            if recessed {
                // A faint light edge along the bottom only
                let shape = RoundedRectangle(cornerRadius: 5, style: .circular)
                shape.fill(Skin.recess)
                    .overlay(Color.white.opacity(0.07).mask(shape.overlay(shape.offset(y: -1).blendMode(.destinationOut)).compositingGroup()))
            } else {
                Capsule(style: .circular).fill(open ? Color(red: 0.247, green: 0.247, blue: 0.259) : Color(white: hovering ? 0.2 : 0.16))
                    .overlay(Capsule(style: .circular).strokeBorder(Color.white.opacity(0.14), lineWidth: 1))
            }
        }
        .background { if !isSnapshot { MenuAnchorView(anchor: anchor) } }
        .fixedSize()
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture(perform: show)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(.default, show)
    }

    private func show() {
        guard !open else { return }
        open = true
        // Once it has been drawn as open: the menu blocks until it is closed. Not on the main queue, which would
        // hold back everything else waiting on it for as long as the menu is up
        RunLoop.main.perform(inModes: [.common]) {
            MainActor.assumeIsolated {
                let menu = NSMenu()
                menu.autoenablesItems = false
                build(menu)
                if let view = anchor.view {
                    menu.popUp(positioning: nil, at: NSPoint(x: 0, y: view.isFlipped ? view.bounds.maxY + 4 : -4), in: view)
                } else {
                    menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
                }
                open = false
            }
        }
    }
}

private struct Chevron: Shape {
    func path(in r: CGRect) -> Path {
        Path { p in
            p.move(to: CGPoint(x: r.minX, y: r.minY))
            p.addLine(to: CGPoint(x: r.midX, y: r.maxY))
            p.addLine(to: CGPoint(x: r.maxX, y: r.minY))
        }
    }
}

/// Where the dropdown is, for its menu
private final class MenuAnchor { weak var view: NSView? }

private struct MenuAnchorView: NSViewRepresentable {
    let anchor: MenuAnchor
    func makeNSView(context: Context) -> NSView { let v = NSView(); anchor.view = v; return v }
    func updateNSView(_ view: NSView, context: Context) { anchor.view = view }
}

/// The mode: its choices, then settings with check marks, then plain commands
struct ModeMenu: View {
    let options: [String]
    @Binding var selection: Int
    /// Settings shown under the choices with check marks, and the choices each applies to (others grey it out)
    var toggles: [(title: String, isOn: Binding<Bool>, enabledFor: Set<Int>)] = []
    /// Plain commands at the bottom of the menu
    var actions: [(title: String, run: () -> Void)] = []

    var body: some View {
        Dropdown(title: options[selection], recessed: true, build: fill) { EmptyView() }
    }

    private func fill(_ menu: NSMenu) {
        for (i, title) in options.enumerated() {
            let item = ActionItem(title) { selection = i }
            item.state = i == selection ? .on : .off
            menu.addItem(item)
        }
        if !toggles.isEmpty { menu.addItem(.separator()) }
        for toggle in toggles {
            let item = ActionItem(toggle.title) { toggle.isOn.wrappedValue.toggle() }
            item.state = toggle.isOn.wrappedValue ? .on : .off
            item.isEnabled = toggle.enabledFor.contains(selection)
            menu.addItem(item)
        }
        if !actions.isEmpty { menu.addItem(.separator()) }
        for action in actions { menu.addItem(ActionItem(action.title, handler: action.run)) }
    }
}

/// A readout in a recessed display window
struct Readout: View {
    let text: String
    var color: Color = Skin.offWhite

    var body: some View {
        Text(text)
            .font(Skin.readout)
            .foregroundStyle(color)
            .lineLimit(1)
            .padding(.horizontal, 7)
            .frame(height: 17)
            .background(Well(corner: 5))
    }
}
