import AppKit
import Combine
import SwiftUI

@main
enum NightshiftMain {
    @MainActor
    static func main() {
        let args = CommandLine.arguments
        // Developer entry points that never show UI or touch audio hardware
        if args.contains("--self-test") {
            exit(SelfTest.run() ? 0 : 1)
        }
        // The pictures show the default theme, or the one named: `--theme silver`
        let theme = args.firstIndex(of: "--theme").flatMap { $0 + 1 < args.count ? Theme(rawValue: args[$0 + 1]) : nil } ?? .black
        if let i = args.firstIndex(of: "--snapshot"), i + 1 < args.count {
            exit(Snapshot.write(to: args[i + 1], theme: theme) ? 0 : 1)
        }

        // The settings window's pages, side by side
        if let i = args.firstIndex(of: "--snapshot-settings"), i + 1 < args.count {
            exit(Snapshot.writeSettings(to: args[i + 1], theme: theme) ? 0 : 1)
        }

        // The hourglass at three moments and the cards of the first launch
        if let i = args.firstIndex(of: "--snapshot-welcome"), i + 1 < args.count {
            exit(Snapshot.writeWelcome(to: args[i + 1], theme: theme) ? 0 : 1)
        }

        // The open deck by itself, large, for the README: out.png, then the two songs' covers
        if let i = args.firstIndex(of: "--snapshot-deck"), i + 3 < args.count {
            exit(Snapshot.writeDeck(to: args[i + 1], covers: [args[i + 2], args[i + 3]], theme: theme) ? 0 : 1)
        }

        let app = NSApplication.shared
        let delegate = AppDelegate()
        // Developer entry point: run the real app for a few seconds, open the deck, save what the panel drew, quit
        if let i = args.firstIndex(of: "--debug-capture"), i + 1 < args.count {
            delegate.debugCapturePath = args[i + 1]
        }
        // Developer entry point: the updater as if the decks were in use for that many seconds, saying what it does
        if let i = args.firstIndex(of: "--debug-updates"), i + 1 < args.count {
            delegate.debugUpdates = Double(args[i + 1])
        }
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let model = DeckModel()
    private var controller: NotchController?
    private var statusItem: NSStatusItem?
    private var updates: Updates?
    private var settings: SettingsWindow?
    private var welcome: Welcome?
    var debugCapturePath: String?
    var debugUpdates: Double?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let real = debugCapturePath == nil && debugUpdates == nil
        let firstTime = real && Welcome.shouldRun()   // Before the updater saves its settings
        let controller = NotchController(model: model)
        self.controller = controller

        // Variable length: the item is as wide as its icon, not a full square of the menu bar's height
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.image = MenuBarIcon.image()
        item.button?.setAccessibilityLabel("Nightshift")
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        statusItem = item

        if let path = debugCapturePath {
            runDebugCapture(controller, path: path)
        } else if let seconds = debugUpdates {
            let busy = CurrentValueSubject<Bool, Never>(seconds > 0)
            let updates = Updates(busy: busy.eraseToAnyPublisher(), pause: 2)
            updates.log = { print("updates: \($0)"); fflush(stdout) }
            self.updates = updates
            DispatchQueue.main.asyncAfter(deadline: .now() + seconds) {
                print("updates: decks stopped"); fflush(stdout)
                busy.send(false)
            }
        } else {
            updates = Updates(busy: model.$isRunning.eraseToAnyPublisher())
        }
        let settings = SettingsWindow(model: model, controller: controller, updates: updates)
        self.settings = settings
        model.openSettings = { [weak settings] in settings?.show($0) }
        model.fillMenu = { [weak self] in self?.fill($0) }
        if real {
            let welcome = Welcome(model: model, controller: controller)
            self.welcome = welcome
            if firstTime {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { welcome.start() }
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        model.stop()
    }

    // Rebuilt every time it opens, so the source list is current
    func menuNeedsUpdate(_ menu: NSMenu) { fill(menu) }

    /// The menu bar icon's menu, and the one under the dots on the deck
    private func fill(_ menu: NSMenu) {
        menu.removeAllItems()
        model.refreshSources()

        let expanded = controller?.isExpanded ?? false
        menu.addItem(ActionItem(expanded ? "Hide Deck" : "Show Deck") { [weak self] in self?.controller?.toggle() })
        menu.addItem(ActionItem(expanded && model.pinned ? "Unpin Deck" : "Pin Deck") { [weak self] in self?.controller?.togglePin() })
        menu.addItem(.separator())

        let header = NSMenuItem(title: "Source", action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)
        if model.sources.isEmpty {
            let none = NSMenuItem(title: "No apps are producing sound", action: nil, keyEquivalent: "")
            none.isEnabled = false
            menu.addItem(none)
        }
        for source in model.sources {
            let active = model.activeSourceID == source.id
            let item = ActionItem(source.name) { [weak self] in
                guard let self else { return }
                if active { self.model.stop() } else { self.model.pick(source) }
            }
            item.state = active ? .on : .off
            if let icon = source.icon?.copy() as? NSImage {
                icon.size = NSSize(width: 16, height: 16)
                item.image = icon
            }
            menu.addItem(item)
        }
        if model.isRunning {
            menu.addItem(ActionItem("Stop Capturing") { [weak self] in self?.model.stop() })
        }
        menu.addItem(.separator())

        if let updates, let version = updates.waiting {
            menu.addItem(ActionItem("Update to Nightshift \(version)…") { updates.check() })
        }
        let settings = ActionItem("Settings…") { [weak self] in self?.settings?.show() }
        settings.keyEquivalent = ","
        menu.addItem(settings)
        menu.addItem(ActionItem("Quit Nightshift") { NSApp.terminate(nil) })
    }

    /// Collapsed capture, open the deck, expanded capture, close it again, then quit. Captures nothing but our own panel.
    private func runDebugCapture(_ controller: NotchController, path: String) {
        func after(_ seconds: Double, _ work: @escaping @MainActor () -> Void) {
            DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { MainActor.assumeIsolated(work) }
        }
        let base = (path as NSString).deletingPathExtension
        after(1.0) {
            print("collapsed: \(controller.debugDescription)")
            print("wrote \(base)-collapsed.png: \(controller.debugCapture(to: base + "-collapsed.png"))")
            controller.toggle()
        }
        after(2.5) {
            print("expanded: \(controller.debugDescription)")
            print("wrote \(base)-expanded.png: \(controller.debugCapture(to: base + "-expanded.png"))")
            controller.toggle()
        }
        after(3.5) {
            print("collapsed again: \(controller.debugDescription)")
            NSApp.terminate(nil)
        }
    }
}

/// A menu item that runs a closure
final class ActionItem: NSMenuItem {
    private let handler: () -> Void

    init(_ title: String, handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(run), keyEquivalent: "")
        target = self
    }

    @available(*, unavailable)
    required init(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    @objc private func run() { handler() }
}

/// Renders the island and console offscreen to a PNG: `Nightshift --snapshot out.png`.
/// For checking the design without launching the app.
@MainActor
enum Snapshot {
    /// A stand-in album cover: a warm sky, a sun and a dark horizon
    static let sampleCover = NSImage(size: NSSize(width: 64, height: 64), flipped: false) { r in
        NSGradient(colors: [NSColor(red: 0.98, green: 0.55, blue: 0.25, alpha: 1),
                            NSColor(red: 0.55, green: 0.2, blue: 0.55, alpha: 1)])?.draw(in: r, angle: -90)
        NSColor(red: 1, green: 0.85, blue: 0.4, alpha: 1).setFill()
        NSBezierPath(ovalIn: NSRect(x: 34, y: 30, width: 18, height: 18)).fill()
        NSColor(red: 0.1, green: 0.1, blue: 0.2, alpha: 1).setFill()
        NSRect(x: 0, y: 0, width: 64, height: 22).fill()
        return true
    }

    static func write(to path: String, theme: Theme) -> Bool {
        _ = NSApplication.shared
        let notch = CGSize(width: 190, height: 34)
        let island = CGSize(width: NotchController.virtualWidth, height: 24)

        let live = DeckModel()
        live.loadPreview()
        let idle = DeckModel()
        let mix = DeckModel()
        mix.loadPreview(mix: true)
        let drum = DeckModel()
        drum.loadPreview()
        drum.drumMode = true
        for model in [live, idle, mix, drum] { model.theme = theme }

        func state(_ size: CGSize, virtual: Bool, expanded: Bool) -> PanelState {
            let s = PanelState()
            s.notch = size
            s.isVirtual = virtual
            s.expanded = expanded
            s.showConsole = expanded
            return s
        }
        let rowWidth = Layout.width + 60
        func caption(_ text: String) -> some View {
            Text(text).font(.system(size: 11, weight: .medium)).foregroundStyle(.white.opacity(0.75))
        }

        let content = VStack(spacing: 14) {
            caption("MacBook with a notch — capturing, collapsed")
            fakeNotch(notch, NotchRootView(state: state(notch, virtual: false, expanded: false)).environmentObject(live))
                .frame(width: rowWidth, height: 44)
            caption("MacBook with a notch — open")
            fakeNotch(notch, NotchRootView(state: state(notch, virtual: false, expanded: true)).environmentObject(live))
                .frame(width: rowWidth, height: Layout.height(header: notch.height) + 24)
            caption("MIX mode")
            fakeNotch(notch, NotchRootView(state: state(notch, virtual: false, expanded: true)).environmentObject(mix))
                .frame(width: rowWidth, height: Layout.height(header: notch.height) + 24)
            caption("SCRATCH with the drum machine")
            fakeNotch(notch, NotchRootView(state: state(notch, virtual: false, expanded: true)).environmentObject(drum))
                .frame(width: rowWidth, height: Layout.height(header: notch.height) + 24)
            caption("Collapsed island: live · behind live · MIX waiting · player paused")
            HStack(spacing: 18) {
                ForEach(Array([IslandMeter.State.level(0.6, live: true), .level(0.3, live: false), .building(42), .paused].enumerated()), id: \.offset) { i, st in
                    HStack(spacing: 0) {
                        IconMark(cover: i % 2 == 0 ? Self.sampleCover : nil, angle: .degrees(Double(i) * 70)).frame(width: NotchController.earWidth)
                        Spacer(minLength: 60)
                        IslandMeter(state: st).frame(width: NotchController.earWidth)
                    }
                    .frame(width: 60 + NotchController.earWidth * 2, height: 30)
                    .background(Capsule().fill(Color.black))
                }
            }
            .frame(width: rowWidth, height: 40)
            caption("No notch — idle island, and the island while capturing")
            HStack(spacing: 0) {
                NotchRootView(state: state(island, virtual: true, expanded: false)).environmentObject(idle)
                NotchRootView(state: state(island, virtual: true, expanded: false)).environmentObject(live)
            }
            .frame(width: rowWidth, height: 36)
            caption("No notch — open")
            NotchRootView(state: state(island, virtual: true, expanded: true)).environmentObject(idle)
                .frame(width: rowWidth, height: Layout.height(header: island.height) + 24)
        }
        .padding(.vertical, 14)
        .background(Color(red: 0.42, green: 0.46, blue: 0.55))
        .environment(\.isSnapshot, true)
        .environment(\.colorScheme, .dark)

        return save(content, scale: 2, to: path)
    }

    /// `--snapshot-deck`: MIX with two songs, on nothing, at four times its size
    static func writeDeck(to path: String, covers: [String], theme: Theme) -> Bool {
        _ = NSApplication.shared
        let art = covers.map { NSImage(contentsOfFile: $0) }
        let model = DeckModel()
        model.theme = theme
        model.loadPreview(mix: true, seconds: 240, songs: [
            DeckModel.Song(art: art[0], title: "Vending Machine Glow — Aisle Nine"),
            DeckModel.Song(art: art[1], title: "Rooftop Laundry — Slow Elevator"),
        ])
        let notch = CGSize(width: 190, height: 34)
        let state = PanelState()
        state.notch = notch
        state.expanded = true
        state.showConsole = true
        let deck = NotchRootView(state: state).environmentObject(model)
            .frame(width: Layout.width + 20, height: Layout.height(header: notch.height) + 2, alignment: .top)
            .environment(\.isSnapshot, true)
            .environment(\.colorScheme, .dark)
        return save(deck, scale: 4, to: path)
    }

    /// `--snapshot-settings`: every page of the settings window
    static func writeSettings(to path: String, theme: Theme) -> Bool {
        _ = NSApplication.shared
        let model = DeckModel()
        model.theme = theme
        let pages = HStack(alignment: .top, spacing: 20) {
            ForEach(SettingsPage.allCases, id: \.self) { page in
                SettingsView().environmentObject(model).environmentObject(AppSettings(page: page))
                    .clipShape(RoundedRectangle(cornerRadius: 10))
            }
        }
        .padding(20)
        .background(Color(red: 0.42, green: 0.46, blue: 0.55))
        return save(pages, scale: 2, to: path)
    }

    /// `--snapshot-welcome`: the deck under each tip, and the tips
    static func writeWelcome(to path: String, theme: Theme) -> Bool {
        _ = NSApplication.shared
        let notch = CGSize(width: 190, height: 34)
        func deck(_ heard: Double?, _ hint: Hint?) -> some View {
            let model = DeckModel()
            model.theme = theme
            if let heard { model.loadWaitingPreview(heard: heard) }
            model.hint = hint
            let state = PanelState()
            state.notch = notch
            state.isVirtual = false
            state.expanded = hint != .notch
            state.showConsole = hint != .notch
            return fakeNotch(notch, NotchRootView(state: state).environmentObject(model))
                .frame(width: Layout.width + 40, height: hint == .notch ? 60 : Layout.height(header: notch.height) + 20)
        }
        func card(_ card: Welcome.Card, touring: Bool = true) -> some View {
            WelcomeText(card: card, touring: touring, source: "Spotify") { _ in }
        }
        let content = HStack(alignment: .top, spacing: 0) {
            VStack(spacing: 14) {
                deck(nil, .source)
                card(.source)
                card(.permission)
                card(.silent, touring: false)
                card(.play)
                deck(20, .notch)
                card(.notch)
            }
            VStack(spacing: 14) {
                deck(18, .countdown)
                card(.wait)
                deck(57, nil)
                deck(18, .record)
                card(.record)
            }
        }
        .padding(.vertical, 20)
        .background(Color(red: 0.42, green: 0.46, blue: 0.55))
        .environment(\.isSnapshot, true)
        .environment(\.colorScheme, .dark)
        return save(content, scale: 2, to: path)
    }

    private static func save<V: View>(_ content: V, scale: CGFloat, to path: String) -> Bool {
        let renderer = ImageRenderer(content: content)
        renderer.scale = scale
        guard let image = renderer.nsImage, let tiff = image.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff), let png = rep.representation(using: .png, properties: [:]) else {
            print("Snapshot failed to render")
            return false
        }
        do {
            try png.write(to: URL(fileURLWithPath: path))
            print("Wrote \(path)")
            return true
        } catch {
            print("Snapshot failed: \(error.localizedDescription)")
            return false
        }
    }

    /// Draws a stand-in for the physical notch above the content
    private static func fakeNotch<V: View>(_ notch: CGSize, _ content: V) -> some View {
        ZStack(alignment: .top) {
            content
            UnevenRoundedRectangle(bottomLeadingRadius: 9, bottomTrailingRadius: 9)
                .fill(Color.black)
                .frame(width: notch.width, height: notch.height)
        }
    }
}
