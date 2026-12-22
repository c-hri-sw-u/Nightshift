import AppKit
import Combine
import SwiftUI

/// What the panel's SwiftUI content needs to know about its host
@MainActor
final class PanelState: ObservableObject {
    @Published var expanded = false
    /// Keeps the console in the view tree until the collapse animation has finished
    @Published var showConsole = false
    /// The island: the physical notch, or a drawn one of the same shape on a screen that has none
    @Published var notch = CGSize(width: NotchController.virtualWidth, height: 24)
    /// True when the screen has no physical notch and the island is drawn
    @Published var isVirtual = true
    /// False while the island is hidden (preference "only when a source is active", and nothing is captured)
    @Published var islandVisible = true
}

/// Borderless panel that can take the keyboard without activating the app
final class NotchPanel: NSPanel {
    /// Only while the deck is open: when another window of ours closes, AppKit hands the keyboard to the next one that
    /// can have it, and a closed deck would swallow what is typed for the app in use
    var takesKeys = false
    override var canBecomeKey: Bool { takesKeys }
    override var canBecomeMain: Bool { false }
    // Borderless windows are not constrained to the visible frame, but be explicit: this one covers the menu bar.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

/// A hosting view whose controls respond to the first click, even when the panel isn't key
final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Owns the panel. The panel is a fixed, transparent window at the top center of the screen; everything that
/// moves is SwiftUI inside it. On a screen with a notch the island is the notch itself; on any other screen an
/// island of the same shape is drawn over the middle of the menu bar. Both use the same code, only the geometry differs.
@MainActor
final class NotchController {
    static let sideMargin: CGFloat = 30      // Room around the console for its shadow
    static let bottomMargin: CGFloat = 40
    static let earWidth: CGFloat = 34        // How far the collapsed island sticks out on each side while capturing
    static let virtualWidth: CGFloat = 150   // Width of the drawn island on a screen without a notch
    private static let alwaysShowKey = "islandAlwaysVisible"

    let model: DeckModel
    let state = PanelState()
    private let panel: NotchPanel
    private var timer: Timer?
    private var keyMonitor: Any?
    private var hoverTicks = 0
    private var outsideSince: Date?
    /// Opened from the menu: the pointer still has to get here, so the deck waits for it this long
    private var waitForPointer: Date?
    /// A tip is under the deck: it stays open wherever the pointer is, but Esc still closes it
    var hold = false { didSet { if oldValue && !hold { waitForPointer = Date().addingTimeInterval(4) } } }
    private var islandRect = NSRect.zero     // In screen coordinates
    private var observers: [NSObjectProtocol] = []
    private var cancellables: Set<AnyCancellable> = []

    /// Show the island all the time, or only while an app is being captured
    var alwaysShow: Bool {
        didSet {
            UserDefaults.standard.set(alwaysShow, forKey: Self.alwaysShowKey)
            updateVisibility()
        }
    }

    init(model: DeckModel) {
        self.model = model
        alwaysShow = UserDefaults.standard.object(forKey: Self.alwaysShowKey) as? Bool ?? true
        panel = NotchPanel(contentRect: NSRect(x: 0, y: 0, width: 100, height: 100),
                           styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.isMovable = false
        panel.hidesOnDeactivate = false
        // Above the menu bar and its status items, below menus and the screen saver. Set this last and leave
        // isFloatingPanel alone: setting that resets the level to .floating, which is under the menu bar.
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        panel.becomesKeyOnlyIfNeeded = false
        panel.ignoresMouseEvents = true
        panel.isReleasedWhenClosed = false
        let hosting = FirstMouseHostingView(rootView: NotchRootView(state: state).environmentObject(model))
        hosting.sizingOptions = []   // The controller sizes the panel; don't let SwiftUI's ideal size resize it
        panel.contentView = hosting

        layout()
        let center = NotificationCenter.default
        // Displays connected or removed, resolution changes, the menu bar showing or hiding
        observers.append(center.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                            object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.layout() }
        })
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.layout() }
        })
        model.$isRunning
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.updateVisibility() }
            .store(in: &cancellables)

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

    /// The screen with the notch, or else the primary screen (the one with the menu bar)
    private func targetScreen() -> NSScreen? {
        NSScreen.screens.first { $0.auxiliaryTopLeftArea != nil && $0.auxiliaryTopRightArea != nil && $0.safeAreaInsets.top > 0 }
            ?? NSScreen.screens.first
    }

    /// Measure the island and position the panel for the current screen arrangement
    private func layout() {
        guard let screen = targetScreen() else { return }
        let frame = screen.frame
        var size: CGSize
        var isVirtual = true
        if let left = screen.auxiliaryTopLeftArea?.width, let right = screen.auxiliaryTopRightArea?.width,
           screen.safeAreaInsets.top > 0 {
            // A real notch: whatever the two usable strips beside it leave over
            let width = frame.width - left - right
            size = CGSize(width: (80...400).contains(width) ? width : 190, height: screen.safeAreaInsets.top)
            isVirtual = false
        } else {
            // No notch: draw one as tall as the menu bar (which reports 0 while it is auto-hidden)
            let menuBar = frame.maxY - screen.visibleFrame.maxY
            size = CGSize(width: Self.virtualWidth, height: menuBar >= 20 ? min(menuBar, 40) : 24)
        }
        if state.notch != size { state.notch = size }
        if state.isVirtual != isVirtual { state.isVirtual = isVirtual }
        islandRect = NSRect(x: frame.midX - size.width / 2, y: frame.maxY - size.height, width: size.width, height: size.height)

        // A drawn island stays out of other apps' full-screen spaces; a real notch is black there anyway.
        panel.collectionBehavior = isVirtual
            ? [.canJoinAllSpaces, .stationary, .ignoresCycle]
            : [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]

        let panelSize = NSSize(width: Layout.width + Self.sideMargin * 2,
                               height: Layout.height(header: size.height) + Self.bottomMargin)
        panel.setFrame(NSRect(x: (frame.midX - panelSize.width / 2).rounded(), y: frame.maxY - panelSize.height,
                              width: panelSize.width, height: panelSize.height), display: true)
        updateVisibility()
    }

    private func updateVisibility() {
        let visible = alwaysShow || model.isRunning || state.expanded
        if state.islandVisible != visible { state.islandVisible = visible }
        if visible {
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
        return NSRect(x: islandRect.minX - ear, y: islandRect.minY, width: islandRect.width + ear * 2, height: islandRect.height + 2)
    }

    /// From the menu. Not pinned: once the pointer has been on the deck, it closes when the pointer leaves, as always
    func toggle() {
        if state.expanded {
            model.pinned = false
            collapse()
        } else {
            expand()
            waitForPointer = Date().addingTimeInterval(8)
        }
    }

    /// From the menu, apart from showing the deck: pinned, it stays open wherever the pointer is. Pinning a closed deck opens it
    func togglePin() {
        if state.expanded && model.pinned {
            model.pinned = false
            waitForPointer = Date().addingTimeInterval(8)
        } else {
            expand()
            model.pinned = true
        }
    }

    /// Where the deck is on screen while open; nothing while closed
    var openFrame: NSRect { state.expanded ? consoleRect : NSRect(x: islandRect.midX, y: islandRect.maxY, width: 0, height: 0) }

    /// The middle of the lower edge of the deck or, while closed, of the island; for what hangs under it
    var underside: NSPoint {
        state.expanded ? NSPoint(x: consoleRect.midX, y: consoleRect.minY) : NSPoint(x: islandRect.midX, y: islandRect.minY)
    }

    var level: NSWindow.Level { panel.level }

    func expand() {
        guard !state.expanded else { return }
        outsideSince = nil
        waitForPointer = nil
        state.showConsole = true
        state.islandVisible = true
        panel.ignoresMouseEvents = false
        panel.takesKeys = true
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
        panel.takesKeys = false
        // A non-activating panel that is key keeps the keyboard until it leaves the screen, so take it off
        // and put it straight back.
        if panel.isKeyWindow {
            panel.orderOut(nil)
            panel.orderFrontRegardless()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { [weak self] in
            guard let self, !self.state.expanded else { return }
            self.state.showConsole = false
            self.updateVisibility()
        }
    }

    private func tick() {
        let mouse = NSEvent.mouseLocation
        if !state.expanded {
            guard state.islandVisible, hotRect.contains(mouse), NSEvent.pressedMouseButtons == 0 else {
                hoverTicks = 0
                return
            }
            // A short dwell, so passing over the island on the way to a menu doesn't open the deck
            hoverTicks += 1
            if hoverTicks >= 2 { expand() }
            return
        }
        let inside = consoleRect.insetBy(dx: -10, dy: -10).contains(mouse)
        if inside || hold || model.pinned || model.isTouching || NSEvent.pressedMouseButtons != 0 {
            outsideSince = nil
            if inside { waitForPointer = nil }
        } else if let until = waitForPointer, Date() < until {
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

    // MARK: Debugging
    /// One line describing where the panel is, for `--debug-capture`
    var debugDescription: String {
        let screens = NSScreen.screens.map { s in
            "\(Int(s.frame.width))x\(Int(s.frame.height)) menuBar=\(Int(s.frame.maxY - s.visibleFrame.maxY)) safeTop=\(Int(s.safeAreaInsets.top))"
        }.joined(separator: "; ")
        return "screens[\(screens)] virtual=\(state.isVirtual) island=\(islandRect) panel=\(panel.frame) "
            + "level=\(panel.level.rawValue) visible=\(panel.isVisible) expanded=\(state.expanded) key=\(panel.isKeyWindow)"
    }

    /// Draws the panel's live content (AppKit-backed views included) into a PNG without any screen capture
    func debugCapture(to path: String) -> Bool {
        guard let view = panel.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return false }
        view.cacheDisplay(in: view.bounds, to: rep)
        guard let png = rep.representation(using: .png, properties: [:]) else { return false }
        return (try? png.write(to: URL(fileURLWithPath: path))) != nil
    }
}

/// The black shape of the island: flared top corners that meet the screen edge, rounded bottom corners
struct NotchShape: Shape {
    var topRadius: CGFloat
    var bottomRadius: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(topRadius, bottomRadius) }
        set { topRadius = newValue.first; bottomRadius = newValue.second }
    }

    func path(in rect: CGRect) -> Path {
        let t = max(0, min(topRadius, rect.width / 4, rect.height / 2))
        let b = max(0, min(bottomRadius, rect.width / 4, rect.height / 2))
        var p = Path()
        p.move(to: CGPoint(x: rect.minX - t, y: rect.minY))
        p.addQuadCurve(to: CGPoint(x: rect.minX, y: rect.minY + t), control: CGPoint(x: rect.minX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY - b))
        // True arcs, like the sheet's corners inside them: a quad curve is squarer, and the black edge bulged at the corners
        p.addArc(tangent1End: CGPoint(x: rect.minX, y: rect.maxY), tangent2End: CGPoint(x: rect.minX + b, y: rect.maxY), radius: b)
        p.addLine(to: CGPoint(x: rect.maxX - b, y: rect.maxY))
        p.addArc(tangent1End: CGPoint(x: rect.maxX, y: rect.maxY), tangent2End: CGPoint(x: rect.maxX, y: rect.maxY - b), radius: b)
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + t))
        p.addQuadCurve(to: CGPoint(x: rect.maxX + t, y: rect.minY), control: CGPoint(x: rect.maxX, y: rect.minY))
        p.closeSubpath()
        return p
    }
}

/// Panel content: the collapsed island, or the expanded console growing out of it
struct NotchRootView: View {
    @EnvironmentObject var model: DeckModel
    @ObservedObject var state: PanelState

    var body: some View {
        let expanded = state.expanded
        let fullHeight = Layout.height(header: state.notch.height)
        let ear = model.isRunning ? NotchController.earWidth : 0
        // A real notch hides the idle shape completely; a drawn island is the shape.
        let idleInset: CGFloat = state.isVirtual || model.isRunning ? 0 : 6
        let collapsedWidth = max(0, state.notch.width + ear * 2 - idleInset)
        let width = expanded ? Layout.width : collapsedWidth
        let height = expanded ? fullHeight : state.notch.height

        ZStack(alignment: .top) {
            shape(expanded: expanded)
                .fill(Color.black)
                .shadow(color: .black.opacity(expanded ? 0.55 : 0), radius: 14, y: 8)
            if state.showConsole {
                // With a real notch the header leaves a gap for it; a drawn island has nothing to avoid.
                ConsoleView(notch: CGSize(width: state.isVirtual ? 0 : state.notch.width, height: state.notch.height))
                    .frame(width: Layout.width, height: fullHeight)
                    .scaleEffect(expanded ? 1 : 0.5, anchor: .top)
                    .opacity(expanded ? 1 : 0)
            }
            CollapsedIsland(notchWidth: state.notch.width, isVirtual: state.isVirtual)
                .frame(width: collapsedWidth, height: state.notch.height)
                .opacity(expanded ? 0 : 1)
        }
        .frame(width: width, height: height)
        .clipShape(shape(expanded: expanded))
        .overlay {
            // The last tip: this is where the deck lives
            if model.hint == .notch && !expanded {
                shape(expanded: false).stroke(Skin.light, lineWidth: 1.6)
                    .shadow(color: Color(hex: 0xdcebf0).opacity(0.8), radius: 5)
                    .shadow(color: Color(hex: 0xdcebf0).opacity(0.4), radius: 12)
                    .transition(.opacity)
            }
        }
        .opacity(state.islandVisible || state.showConsole ? 1 : 0)
        .animation(.spring(response: 0.36, dampingFraction: 0.8), value: model.isRunning)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .preferredColorScheme(.dark)
    }

    private func shape(expanded: Bool) -> NotchShape {
        NotchShape(topRadius: expanded ? 10 : 6, bottomRadius: expanded ? Layout.corner : 8.5)
    }
}

/// What the collapsed island shows. While capturing: on the left the menu bar icon itself, its record turning
/// exactly as the deck you hear turns, with the song's cover on the label; on the right a level meter (white on
/// live, orange behind it), the countdown while MIX waits, or ❚❚ while the player is paused. Idle, a drawn island shows the icon, dim, so it
/// reads as Nightshift.
struct CollapsedIsland: View {
    @EnvironmentObject var model: DeckModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let notchWidth: CGFloat
    let isVirtual: Bool

    var body: some View {
        if model.isRunning {
            // The deck you hear: in MIX, Deck B while it plays alone
            let k = model.mixMode && model.b.motorRunning && !model.a.motorRunning ? 1 : 0
            let id: DeckID = k == 0 ? .a : .b
            let cover = model.mixMode ? model.mixArtwork[k] : model.artwork
            HStack(spacing: 0) {
                TimelineView(.animation(minimumInterval: reduceMotion ? 0.5 : 1.0 / 30)) { _ in
                    let turns = model.rotationFrames(id) / (model.sampleRate * 1.8)
                    IconMark(cover: cover, angle: .degrees((turns - turns.rounded(.down)) * 360))
                }
                .frame(width: NotchController.earWidth)
                Spacer(minLength: notchWidth)
                IslandMeter(state: meterState)
                .frame(width: NotchController.earWidth)
            }
        } else if isVirtual {
            IconMark(cover: nil, angle: .zero).opacity(0.45)
        }
    }

    private var meterState: IslandMeter.State {
        if model.a.sourcePaused { return .paused }
        if model.mixMode, let building = model.mix.building, !model.a.motorRunning { return .building(building) }
        return .level(Double(model.masterPeak), live: model.a.following)
    }
}

/// The island's right side: a level meter (white on live, orange behind it), the time until Deck A comes in while
/// MIX waits for the delay, or ❚❚ while the player is paused
struct IslandMeter: View {
    enum State: Equatable {
        case level(Double, live: Bool)
        case building(Double)   // Seconds to go
        case paused
    }
    let state: State

    var body: some View {
        switch state {
        case .paused:
            HStack(spacing: 2) {
                ForEach(0..<2, id: \.self) { _ in Capsule().fill(Skin.offWhite.opacity(0.8)).frame(width: 2, height: 9) }
            }
        case .building(let seconds):
            let s = Int(seconds.rounded(.up))
            Text(String(format: "%d:%02d", s / 60, s % 60))
                .font(.system(size: 9, weight: .semibold, design: .monospaced))
                .foregroundStyle(Skin.orange)
                .fixedSize()
        case .level(let peak, let live):
            HStack(alignment: .center, spacing: 2) {
                ForEach(0..<3, id: \.self) { i in
                    let level = min(1, peak * [1.0, 1.4, 0.8][i])
                    Capsule()
                        .fill(live ? Skin.offWhite : Skin.orange)
                        .frame(width: 2, height: 3 + 10 * level)
                }
            }
        }
    }
}

/// The menu bar icon, drawn with its own geometry (MenuBarIcon: a record of radii 6.8, 4.9, 4.2 with a 1.4
/// spindle hole, centred at 7.3, 9 in an 18-point box, and the scratch bracket beside it), in light on the black
/// island. The record turns by `angle`; a nick in its rim shows it turning. With a song's cover, the whole record
/// is the cover, a picture disc, with its groove and hole drawn over it, so the cover is big enough to see.
struct IconMark: View {
    var cover: NSImage?
    var angle: Angle

    static let unit: CGFloat = 1.15   // Icon points to island points: the record is about 15.6 pt across

    var body: some View {
        let u = Self.unit
        let color = Skin.offWhite
        let disc = 13.6 * u
        ZStack(alignment: .topLeading) {
            ZStack {
                if let cover {
                    Image(nsImage: cover).resizable().scaledToFill()
                        .frame(width: disc, height: disc)
                        .clipShape(Circle())
                    // The groove between rim and label, the rim's edge, and the spindle hole
                    Circle().strokeBorder(Color.black.opacity(0.5), lineWidth: 0.7 * u)
                        .frame(width: 9.8 * u, height: 9.8 * u)
                    Circle().strokeBorder(color.opacity(0.55), lineWidth: 0.8)
                        .frame(width: disc, height: disc)
                    Circle().fill(Color.black).frame(width: 2.8 * u, height: 2.8 * u)
                } else {
                    Canvas { ctx, size in
                        var record = Path()
                        let c = CGPoint(x: size.width / 2, y: size.height / 2)
                        for r: CGFloat in [6.8, 4.9, 4.2, 1.4] {
                            record.addEllipse(in: CGRect(x: c.x - r * u, y: c.y - r * u, width: 2 * r * u, height: 2 * r * u))
                        }
                        ctx.fill(record, with: .color(color), style: FillStyle(eoFill: true))
                    }
                }
                // The nick in the rim
                Rectangle().fill(Color.black).frame(width: 1.2, height: 2.2 * u)
                    .offset(y: -5.85 * u)
            }
            .frame(width: disc, height: disc)
            .rotationEffect(angle)
            .position(x: 7.3 * u, y: 9 * u)
            // The scratch bracket, exactly as in the menu bar icon
            Canvas { ctx, _ in
                var path = Path()
                path.move(to: CGPoint(x: 15.3 * u, y: 5.4 * u))
                path.addQuadCurve(to: CGPoint(x: 15.3 * u, y: 12.6 * u), control: CGPoint(x: 17 * u, y: 9 * u))
                ctx.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: 1.3 * u, lineCap: .round))
            }
        }
        .frame(width: 18 * u, height: 18 * u)
    }
}
