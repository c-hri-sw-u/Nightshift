import AppKit
import SwiftUI

/// Colors and type shared by both metals (see Metal.swift for the metals themselves). The console has one light, white,
/// and one color, orange, kept for what is running out.
enum Skin {
    static let light = Color(hex: 0xf8fdff)
    static let offWhite = Color(hex: 0xf1efe6)
    static let label = Color(hex: 0x8f9497)
    static let orange = Color(hex: 0xff7a45)
    /// Fader caps and the knobs of the silver metal
    static let cap = [Color(hex: 0xf1f3f3), Color(hex: 0xa3a7a9)]
    /// The slots faders run in, on both metals
    static let slot = Color(hex: 0x0c0d0e)

    /// Printed labels
    static func caption(_ size: CGFloat = 8) -> Font { .system(size: size, weight: .medium) }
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

/// Shared spacing for the mixer, so its rows and columns sit on one grid
enum Grid {
    static let labelGap: CGFloat = 2   // Gap between a control and its label
    static let labelSize: CGFloat = 8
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

/// The metal cap shared by the faders
struct FaderCap: View {
    let vertical: Bool

    @Environment(\.metal) private var metal

    var body: some View {
        RoundedRectangle(cornerRadius: 2)
            .fill(LinearGradient(colors: Skin.cap, startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay(Rectangle().fill(Color(hex: 0x0d0f10))
                .frame(width: vertical ? nil : 1, height: vertical ? 1 : nil)
                .padding(vertical ? .horizontal : .vertical, 1.2))
            .shadow(color: metal.shadow, radius: 0.8, x: 0.8, y: 1.6)
    }
}

private struct FaderLabel: View {
    let text: String

    @Environment(\.metal) private var metal

    var body: some View {
        Text(text).font(Skin.caption(Grid.labelSize)).foregroundStyle(metal.soft).lineLimit(1).fixedSize()
            .frame(height: 10)
    }
}

/// Vertical channel fader with its label underneath
struct VFader: View {
    let label: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    var reset: Double
    /// Where a held key has put the fader, if one is held: the cap shows it, the value stays
    var held: Double?

    @Environment(\.isSnapshot) private var isSnapshot
    @Environment(\.metal) private var metal
    private let capH: CGFloat = 10.5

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
                        Rectangle().fill(metal.soft).frame(width: 4, height: 1)
                        Spacer(minLength: 0)
                        Rectangle().fill(metal.soft).frame(width: 4, height: 1)
                    }
                    .frame(width: 20)
                    .offset(y: -(capH / 2 + travel * unity))
                    Capsule().fill(Skin.slot).frame(width: 5)
                        .background(Capsule().fill(metal.light).frame(width: 5).offset(x: 0.6))
                    Capsule().fill(Skin.light.opacity(0.55))
                        .frame(width: 1.6, height: max(0, travel * f))
                        .offset(y: -capH / 2)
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
            FaderLabel(text: label)
        }
        .help("\(label): drag or two-finger scroll, Option-click to reset")
    }
}

/// A small metal knob. A thin arc shows the value: from the top in either direction when `bipolar`, otherwise
/// from the start of the travel. Drag up or right (or two-finger scroll) to turn, Shift for fine steps;
/// Option-click or double-click returns to the default.
struct Knob: View {
    let label: String
    @Binding var value: Double
    var range: ClosedRange<Double> = -1...1
    var reset: Double = 0
    var bipolar = true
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
    @Environment(\.metal) private var metal
    private let size: CGFloat = 21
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
                    .stroke(metal.track, style: StrokeStyle(lineWidth: 1.4, lineCap: .round))
                    .rotationEffect(.degrees(135))
                Circle().trim(from: min(set, origin) * 0.75, to: max(set, origin) * 0.75)
                    .stroke(metal.value, style: StrokeStyle(lineWidth: 1.7, lineCap: .round))
                    .rotationEffect(.degrees(135))
                if offset != 0 {
                    Circle().trim(from: min(f, set) * 0.75, to: max(f, set) * 0.75)
                        .stroke(metal.ink, style: StrokeStyle(lineWidth: 1.7, lineCap: .round))
                        .rotationEffect(.degrees(135))
                }
                Circle().fill(LinearGradient(colors: metal.knob, startPoint: .topLeading, endPoint: .bottomTrailing))
                    .overlay(Circle().strokeBorder(Color.white.opacity(metal.knobRim), lineWidth: 0.6))
                    .padding(3.5)
                    .shadow(color: metal.shadow, radius: 0.8, x: 0.7, y: 1.2)
                Capsule().fill(metal.knobHand)
                    .frame(width: 1.5, height: 5.4)
                    .offset(y: -3.8)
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
            .frame(width: size, height: size)
            if let kill {
                KillKey(label: label, on: kill)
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

    @Environment(\.metal) private var metal
    @State private var pressed = false
    @State private var momentary = false

    var body: some View {
        Text(label)
            .font(Skin.caption(Grid.labelSize))
            .foregroundStyle(on ? Color(hex: 0x15191b) : metal.soft)
            .lineLimit(1).fixedSize()
            .frame(width: 26, height: 11)
            .background(KeyFace(corner: 3, lit: on ? 1 : 0))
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

/// A small switch key, lit while on
struct SwitchKey: View {
    let title: String
    let on: Bool
    var width: CGFloat = 28
    let action: () -> Void

    @Environment(\.metal) private var metal

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(Skin.caption(Grid.labelSize))
                .keyPrint(metal, lit: on)
                .lineLimit(1).fixedSize()
                .frame(width: width, height: 13)
                .background(KeyFace(corner: 3, lit: on ? 1 : 0))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// A key that reports being pressed and let go, lit while `active`
struct ChipKey: View {
    let title: String
    let active: Bool
    let onPress: (_ down: Bool) -> Void

    @Environment(\.metal) private var metal
    @State private var pressed = false

    var body: some View {
        Text(title)
            .font(Skin.caption())
            .keyPrint(metal, lit: active)
            .lineLimit(1).fixedSize()
            .frame(maxWidth: .infinity)
            .frame(height: 19)
            .background(KeyFace(lit: active ? 1 : 0))
            .brightness(pressed ? -0.05 : 0)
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

/// A round hot-cue key, lit when the cue is set
struct CuePad: View {
    static let size: CGFloat = 26

    let number: Int
    let lit: Bool
    /// A lit pad that is not the one in use glows dimly
    var bright = true
    var hint = ""
    /// Shown instead of the number (Deck B in drum mode: the drum this pad plays)
    var title: String?
    var flash = false
    /// `clear` is true when Shift or Option is held
    let action: (_ clear: Bool) -> Void

    @Environment(\.metal) private var metal

    var body: some View {
        let light = flash ? 1 : lit ? (bright ? 1 : 0.55) : 0
        Text(title ?? "\(number)")
            .font(Skin.caption(title == nil ? 10 : 7.5))
            .keyPrint(metal, lit: light > 0)
            .lineLimit(1).fixedSize()
            .frame(width: Self.size, height: Self.size)
            .background(KeyFace(corner: Self.size / 2, lit: light))
            .onPress {
                let m = NSEvent.modifierFlags
                action(m.contains(.shift) || m.contains(.option))
            }
            .help(hint.isEmpty ? "Hot cue \(number): click to set or jump, Shift-click to clear" : hint)
    }
}

/// LOOP and its length in beats in one key: a press toggles the loop, a drag up or down doubles or halves the length.
/// While a loop plays, a thin line along the bottom shows where in it the deck is.
struct LoopKey: View {
    let beats: Double
    let active: Bool
    let enabled: Bool
    let progress: Double?
    let onToggle: () -> Void
    let onChange: (Int) -> Void

    @Environment(\.metal) private var metal
    @State private var dragged = 0.0
    @State private var moved = false

    var body: some View {
        let size = beats == 0.5 ? "½" : String(Int(beats))
        HStack(spacing: 2) {
            Image(systemName: "repeat").font(.system(size: 7, weight: .bold))
            Text(size).font(Skin.caption())
        }
            .keyPrint(metal, lit: active)
            .lineLimit(1).fixedSize()
            .frame(maxWidth: .infinity)
            .frame(height: 19)
            .background(KeyFace(lit: active ? 1 : 0))
            .overlay(alignment: .bottom) {
                if let progress {
                    GeometryReader { g in
                        Capsule().fill(Color.black.opacity(0.55))
                            .frame(width: max(2, (g.size.width - 8) * progress), height: 1.2)
                            .offset(x: 4, y: g.size.height - 3.6)
                    }
                }
            }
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

/// Horizontal crossfader. 0 = Deck A, 1 = Deck B. Double-click to center.
struct Crossfader: View {
    @Binding var value: Double
    /// Where a held cut key has thrown the cap, if one is held
    var held: Double?

    @Environment(\.isSnapshot) private var isSnapshot
    @Environment(\.metal) private var metal

    var body: some View {
        GeometryReader { geo in
            let capW: CGFloat = 20
            let travel = geo.size.width - capW
            ZStack(alignment: .leading) {
                Capsule().fill(Skin.slot).frame(height: 6)
                    .background(Capsule().fill(metal.light).frame(height: 6).offset(y: 0.6))
                FaderCap(vertical: false)
                    .frame(width: capW, height: 20)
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
        .frame(height: 20)
        .help("Crossfader: A on the left, B on the right. Drag, or slide two fingers on the trackpad over it. Double-click or Option-click to centre.")
    }
}

/// The soft dark pill of the header's buttons
struct Pill: ViewModifier {
    var pressed = false
    @State private var hovering = false

    func body(content: Content) -> some View {
        content
            .font(Skin.caption(10))
            .foregroundStyle(Skin.offWhite)
            .lineLimit(1)
            .padding(.horizontal, 9)
            .frame(height: 20)
            .background(Capsule(style: .circular).fill(pressed ? Color(hex: 0x3f3f42) : Color(white: hovering ? 0.2 : 0.16)))
            .overlay(Capsule(style: .circular).strokeBorder(Color.white.opacity(0.14), lineWidth: 1))
            .fixedSize()
            .contentShape(Capsule())
            .onHover { hovering = $0 }
    }
}

/// A dropdown: a pill with an icon, the current choice and a thin arrow. A click opens a menu under it. The app's own drawing and an NSMenu, as SwiftUI's Menu drops its label's shape and spacing.
struct Dropdown<Icon: View>: View {
    let title: String
    /// Fills the menu each time it opens
    let build: (NSMenu) -> Void
    @ViewBuilder let icon: Icon

    @Environment(\.isSnapshot) private var isSnapshot
    @State private var anchor = MenuAnchor()
    @State private var open = false

    var body: some View {
        HStack(spacing: 5) {
            icon
            Text(title)
            Chevron()
                .stroke(Skin.label, style: StrokeStyle(lineWidth: 1.3, lineCap: .round, lineJoin: .round))
                .frame(width: 5.2, height: 2.6)
                .padding(.horizontal, 0.9)
        }
        .modifier(Pill(pressed: open))
        .background { if !isSnapshot { MenuAnchorView(anchor: anchor) } }
        .onTapGesture(perform: show)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(.default, show)
    }

    private func show() { anchor.show($open, build: build) }
}

/// Three dots that open a menu, as plain as the pin beside them
struct DotsMenu: View {
    let label: String
    /// Fills the menu each time it opens
    let build: (NSMenu) -> Void

    @Environment(\.isSnapshot) private var isSnapshot
    @State private var anchor = MenuAnchor()
    @State private var open = false

    var body: some View {
        Image(systemName: "ellipsis").modifier(BarIcon(lit: open))
            .background { if !isSnapshot { MenuAnchorView(anchor: anchor) } }
            .onTapGesture(perform: show)
            .help(label)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(label)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction(.default, show)
    }

    private func show() { anchor.show($open, trailing: true, build: build) }
}

/// A bare icon at the right end of the top bar, lit from behind while it is on
struct BarIcon: ViewModifier {
    let lit: Bool
    func body(content: Content) -> some View {
        content
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(lit ? Skin.light : Color(hex: 0x7d8285))
            .shadow(color: lit ? Color(hex: 0xdcebf0).opacity(0.63) : .clear, radius: 2.5)
            .frame(width: 18, height: 20)
            .contentShape(Rectangle())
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

/// Where a button is, for the menu it opens
@MainActor
private final class MenuAnchor {
    weak var view: NSView?

    /// `open` is on for as long as the menu is up. `trailing`: the menu ends where the button does, rather than starting there
    func show(_ open: Binding<Bool>, trailing: Bool = false, build: @escaping (NSMenu) -> Void) {
        guard !open.wrappedValue else { return }
        open.wrappedValue = true
        // Once it has been drawn as open: the menu blocks until it is closed. Not on the main queue, which would
        // hold back everything else waiting on it for as long as the menu is up
        RunLoop.main.perform(inModes: [.common]) {
            MainActor.assumeIsolated {
                let menu = NSMenu()
                menu.autoenablesItems = false
                build(menu)
                if let view = self.view {
                    menu.popUp(positioning: nil, at: self.place(menu, under: view, trailing: trailing), in: view)
                } else {
                    menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
                }
                open.wrappedValue = false
            }
        }
    }

    /// Where in the view to ask for the menu, so that its edge is 4 points under the button, or at the menu bar's lower
    /// edge where that is lower: no menu goes above it, and one that asks to opens with its first item scrolled away
    private func place(_ menu: NSMenu, under view: NSView, trailing: Bool) -> NSPoint {
        guard let window = view.window, let screen = window.screen else { return .zero }
        let button = window.convertToScreen(view.convert(view.bounds, to: nil))
        let highest = min(screen.visibleFrame.maxY, screen.frame.maxY - screen.safeAreaInsets.top)
        let padding: CGFloat = 5   // The place counts from inside the menu's own top padding
        let place = NSPoint(x: trailing ? button.maxX - menu.size.width : button.minX, y: min(button.minY - 4, highest) - padding)
        return view.convert(window.convertPoint(fromScreen: place), from: nil)
    }
}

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
        Dropdown(title: options[selection], build: fill) { EmptyView() }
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
