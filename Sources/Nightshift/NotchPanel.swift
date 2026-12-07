import AppKit
import Combine
import SwiftUI

/// What the panel's SwiftUI content needs to know about its host
@MainActor
final class PanelState: ObservableObject {
    @Published var expanded = false
    /// Keeps the console in the view tree until the collapse animation has finished
    @Published var showConsole = false
    @Published var hasNotch = false
    @Published var notch = CGSize(width: 0, height: Layout.minHeaderHeight)
}

/// Borderless panel that can take the keyboard without activating the app
final class NotchPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    // Borderless windows are not constrained to the visible frame, but be explicit: this one covers the menu bar.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

/// A hosting view whose controls respond to the first click, even when the panel isn't key
final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Owns the panel: places it at the notch (or under the menu bar), expands it on hover, collapses it when the pointer leaves.
@MainActor
final class NotchController {
    static let sideMargin: CGFloat = 30     // Room around the console for its shadow
    static let bottomMargin: CGFloat = 40
    static let earWidth: CGFloat = 34       // How far the collapsed pill sticks out on each side of the notch

    let model: DeckModel
    let state = PanelState()
    private let panel: NotchPanel
    private var timer: Timer?
    private var keyMonitor: Any?
    private var hoverTicks = 0
    private var outsideSince: Date?
    private var screenFrame = NSRect.zero
    private var notchRect = NSRect.zero     // In screen coordinates
    private var observers: [NSObjectProtocol] = []

    init(model: DeckModel) {
        self.model = model
        panel = NotchPanel(contentRect: NSRect(x: 0, y: 0, width: 100, height: 100),
                           styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.isMovable = false
        panel.hidesOnDeactivate = false
        panel.isFloatingPanel = true
        panel.becomesKeyOnlyIfNeeded = false
        panel.ignoresMouseEvents = true
        panel.isReleasedWhenClosed = false
        let hosting = FirstMouseHostingView(rootView: NotchRootView(state: state).environmentObject(model))
        hosting.sizingOptions = []   // The controller sizes the panel; don't let SwiftUI's ideal size resize it
        panel.contentView = hosting

        layout()
        observers.append(NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.layout() }
        })

        // Default run-loop mode only: the timer pauses while a menu is open, so picking a source can't collapse the deck
        timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 15, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }

        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp]) { [weak self] event in
            let down = event.type == .keyDown
            let code = event.keyCode
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask).rawValue
            let isRepeat = down && event.isARepeat
            let window = event.windowNumber
            let handled = MainActor.assumeIsolated {
                self?.handleKey(code: code, down: down, flags: NSEvent.ModifierFlags(rawValue: flags),
                                isRepeat: isRepeat, windowNumber: window) ?? false
            }
            return handled ? nil : event
        }
    }

    var isExpanded: Bool { state.expanded }

    /// The screen with the notch, or the main screen
    private func targetScreen() -> NSScreen? {
        NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.main ?? NSScreen.screens.first
    }

    /// Position the panel for the current screen arrangement
    private func layout() {
        guard let screen = targetScreen() else { return }
        screenFrame = screen.frame
        let inset = screen.safeAreaInsets.top
        var centerX = screen.frame.midX
        if inset > 0 {
            let left = screen.auxiliaryTopLeftArea?.width ?? 0
            let right = screen.auxiliaryTopRightArea?.width ?? 0
            var width = screen.frame.width - left - right
            if left == 0 || right == 0 || width < 80 || width > 400 { width = 190 }
            if left > 0 && right > 0 { centerX = screen.frame.minX + left + width / 2 }
            state.hasNotch = true
            state.notch = CGSize(width: width, height: inset)
            notchRect = NSRect(x: centerX - width / 2, y: screen.frame.maxY - inset, width: width, height: inset)
        } else {
            state.hasNotch = false
            state.notch = CGSize(width: 0, height: Layout.minHeaderHeight)
            notchRect = .zero
        }
        let size = NSSize(width: Layout.width + Self.sideMargin * 2,
                          height: Layout.height(header: state.notch.height) + Self.bottomMargin)
        // With a notch the console grows out of the top edge; without one it hangs just below the menu bar.
        let top = state.hasNotch ? screen.frame.maxY : screen.visibleFrame.maxY - 4
        panel.setFrame(NSRect(x: (centerX - size.width / 2).rounded(), y: top - size.height,
                              width: size.width, height: size.height), display: true)
        if state.hasNotch || state.expanded {
            panel.orderFrontRegardless()
        } else {
            panel.orderOut(nil)
        }
    }

    /// The console's rectangle on screen while expanded
    private var consoleRect: NSRect {
        let f = panel.frame
        let h = Layout.height(header: state.notch.height)
        return NSRect(x: f.minX + Self.sideMargin, y: f.maxY - h, width: Layout.width, height: h)
    }

    /// The area that opens the console when the pointer rests on it
    private var hotRect: NSRect {
        let ear = model.isRunning ? Self.earWidth : 0
        return NSRect(x: notchRect.minX - ear, y: notchRect.minY, width: notchRect.width + ear * 2, height: notchRect.height + 2)
    }

    func toggle() {
        if state.expanded {
            model.pinned = false
            collapse()
        } else {
            model.pinned = true
            expand()
        }
    }

    func expand() {
        guard !state.expanded else { return }
        outsideSince = nil
        state.showConsole = true
        panel.ignoresMouseEvents = false
        panel.orderFrontRegardless()
        model.refreshSources()
        withAnimation(.spring(response: 0.36, dampingFraction: 0.78)) { state.expanded = true }
    }

    func collapse() {
        guard state.expanded else { return }
        hoverTicks = 0
        model.setTouch(.a, false)
        model.setTouch(.b, false)
        model.cut(.a, false)
        model.cut(.b, false)
        withAnimation(.spring(response: 0.3, dampingFraction: 0.9)) { state.expanded = false }
        panel.ignoresMouseEvents = true
        // A non-activating panel that is key keeps the keyboard until it leaves the screen, so take it off and
        // put it straight back (without a notch it simply stays hidden).
        panel.orderOut(nil)
        if state.hasNotch { panel.orderFrontRegardless() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { [weak self] in
            guard let self, !self.state.expanded else { return }
            self.state.showConsole = false
        }
    }

    private func tick() {
        let mouse = NSEvent.mouseLocation
        if !state.expanded {
            guard state.hasNotch, hotRect.contains(mouse), NSEvent.pressedMouseButtons == 0 else {
                hoverTicks = 0
                return
            }
            // A short dwell, so passing over the notch on the way to a menu doesn't open the deck
            hoverTicks += 1
            if hoverTicks >= 2 { expand() }
            return
        }
        let inside = consoleRect.insetBy(dx: -10, dy: -10).contains(mouse)
        if inside || model.pinned || model.isTouching || NSEvent.pressedMouseButtons != 0 {
            outsideSince = nil
        } else if let since = outsideSince {
            if Date().timeIntervalSince(since) > 0.45 { collapse() }
        } else {
            outsideSince = Date()
        }
    }

    /// Returns true when the key was consumed
    private func handleKey(code: UInt16, down: Bool, flags: NSEvent.ModifierFlags, isRepeat: Bool, windowNumber: Int) -> Bool {
        guard state.expanded, windowNumber == panel.windowNumber else { return false }
        if !flags.intersection([.command, .control]).isEmpty { return false }
        if down && code == 53 {   // Esc
            model.pinned = false
            collapse()
            return true
        }
        return model.handleKey(code: code, down: down, shift: flags.contains(.shift), isRepeat: isRepeat)
    }
}

/// The black shape that grows out of the notch: flared top corners that meet the screen edge, rounded bottom corners
struct NotchShape: Shape {
    /// Radius of the flare where the shape meets the top edge; 0 = an ordinary rounded card
    var topRadius: CGFloat
    var bottomRadius: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(topRadius, bottomRadius) }
        set { topRadius = newValue.first; bottomRadius = newValue.second }
    }

    func path(in rect: CGRect) -> Path {
        let t = min(topRadius, rect.width / 4, rect.height / 2)
        let b = min(bottomRadius, rect.width / 4, rect.height / 2)
        if t <= 0 { return Path(roundedRect: rect, cornerRadius: b, style: .continuous) }
        var p = Path()
        p.move(to: CGPoint(x: rect.minX - t, y: rect.minY))
        p.addQuadCurve(to: CGPoint(x: rect.minX, y: rect.minY + t), control: CGPoint(x: rect.minX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY - b))
        p.addQuadCurve(to: CGPoint(x: rect.minX + b, y: rect.maxY), control: CGPoint(x: rect.minX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.maxX - b, y: rect.maxY))
        p.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.maxY - b), control: CGPoint(x: rect.maxX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + t))
        p.addQuadCurve(to: CGPoint(x: rect.maxX + t, y: rect.minY), control: CGPoint(x: rect.maxX, y: rect.minY))
        p.closeSubpath()
        return p
    }
}

/// Panel content: the collapsed pill that blends with the notch, or the expanded console
struct NotchRootView: View {
    @EnvironmentObject var model: DeckModel
    @ObservedObject var state: PanelState

    var body: some View {
        let expanded = state.expanded
        let fullHeight = Layout.height(header: state.notch.height)
        let ear = model.isRunning ? NotchController.earWidth : 0
        // Collapsed and idle, the shape hides entirely behind the notch
        let collapsedWidth = max(0, state.notch.width + ear * 2 - (model.isRunning ? 0 : 6))
        let width = expanded ? Layout.width : collapsedWidth
        let height = expanded ? fullHeight : state.notch.height
        let visible = state.hasNotch || expanded || state.showConsole

        ZStack(alignment: .top) {
            shape(expanded: expanded)
                .fill(Color.black)
                .shadow(color: .black.opacity(expanded ? 0.55 : 0), radius: 14, y: 8)
            if state.showConsole {
                ConsoleView(notch: state.hasNotch ? state.notch : CGSize(width: 0, height: state.notch.height))
                    .frame(width: Layout.width, height: fullHeight)
                    .scaleEffect(expanded ? 1 : 0.5, anchor: .top)
                    .opacity(expanded ? 1 : 0)
            }
            if state.hasNotch && model.isRunning {
                CollapsedEars(notchWidth: state.notch.width)
                    .frame(width: collapsedWidth, height: state.notch.height)
                    .opacity(expanded ? 0 : 1)
            }
        }
        .frame(width: width, height: height)
        .clipShape(shape(expanded: expanded))
        .opacity(visible ? 1 : 0)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .preferredColorScheme(.dark)
    }

    private func shape(expanded: Bool) -> NotchShape {
        // Without a notch the console is a plain rounded card: no flare at the top
        NotchShape(topRadius: state.hasNotch ? (expanded ? 10 : 6) : 0, bottomRadius: expanded ? 24 : 10)
    }
}

/// What shows on either side of the notch while collapsed: a tiny spinning record and a level meter
struct CollapsedEars: View {
    @EnvironmentObject var model: DeckModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let notchWidth: CGFloat

    var body: some View {
        HStack(spacing: 0) {
            TimelineView(.animation(minimumInterval: reduceMotion ? 0.5 : 1.0 / 30)) { _ in
                let turns = model.rotationFrames(.a) / (model.sampleRate * 1.8)
                ZStack {
                    Circle().fill(Color(white: 0.12))
                    Circle().strokeBorder(Color.white.opacity(0.18), lineWidth: 0.5).padding(2)
                    Circle().fill(Skin.amber).frame(width: 6, height: 6)
                    Capsule().fill(Color.white.opacity(0.7)).frame(width: 1, height: 4).offset(y: -5.5)
                }
                .frame(width: 16, height: 16)
                .rotationEffect(.degrees((turns - turns.rounded(.down)) * 360))
            }
            .frame(width: NotchController.earWidth)
            Spacer(minLength: notchWidth)
            HStack(alignment: .center, spacing: 2) {
                ForEach(0..<3, id: \.self) { i in
                    let level = min(1, Double(model.masterPeak) * [1.0, 1.4, 0.8][i])
                    Capsule()
                        .fill(model.a.following ? Skin.green : Skin.amber)
                        .frame(width: 2.5, height: 3 + 11 * level)
                }
            }
            .frame(width: NotchController.earWidth)
        }
    }
}
