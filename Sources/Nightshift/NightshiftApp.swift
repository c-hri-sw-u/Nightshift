import AppKit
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
        if let i = args.firstIndex(of: "--snapshot"), i + 1 < args.count {
            exit(Snapshot.write(to: args[i + 1]) ? 0 : 1)
        }

        let app = NSApplication.shared
        let delegate = AppDelegate()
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

    func applicationDidFinishLaunching(_ notification: Notification) {
        controller = NotchController(model: model)

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "opticaldisc", accessibilityDescription: "Nightshift")
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        statusItem = item
    }

    func applicationWillTerminate(_ notification: Notification) {
        model.stop()
    }

    // Rebuilt every time it opens, so the source list is current
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        model.refreshSources()

        let expanded = controller?.isExpanded ?? false
        menu.addItem(ActionItem(expanded ? "Hide Deck" : "Show Deck") { [weak self] in self?.controller?.toggle() })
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
                if active { self.model.stop() } else { self.model.start(source) }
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

        let reverse = ActionItem("Reverse Scratch Direction") { [weak self] in self?.model.reverseDirection.toggle() }
        reverse.state = model.reverseDirection ? .on : .off
        menu.addItem(reverse)
        menu.addItem(.separator())
        menu.addItem(ActionItem("Quit Nightshift") { NSApp.terminate(nil) })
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

/// Renders the console offscreen to a PNG: `Nightshift --snapshot out.png`. For checking the design without launching the app.
@MainActor
enum Snapshot {
    static func write(to path: String) -> Bool {
        _ = NSApplication.shared
        let notch = CGSize(width: 190, height: 34)

        let live = DeckModel()
        live.loadPreview()
        let open = PanelState()
        open.hasNotch = true
        open.notch = notch
        open.expanded = true
        open.showConsole = true

        let closed = PanelState()
        closed.hasNotch = true
        closed.notch = notch

        let idle = DeckModel()
        let card = PanelState()
        card.expanded = true
        card.showConsole = true

        let content = VStack(spacing: 24) {
            fakeNotch(notch, NotchRootView(state: closed).environmentObject(live))
                .frame(width: Layout.width + 60, height: 60)
            fakeNotch(notch, NotchRootView(state: open).environmentObject(live))
                .frame(width: Layout.width + 60, height: Layout.height(header: notch.height) + 30)
            NotchRootView(state: card).environmentObject(idle)
                .frame(width: Layout.width + 60, height: Layout.height(header: Layout.minHeaderHeight) + 30)
        }
        .padding(.bottom, 20)
        .background(Color(red: 0.42, green: 0.46, blue: 0.55))
        .environment(\.isSnapshot, true)
        .environment(\.colorScheme, .dark)

        let renderer = ImageRenderer(content: content)
        renderer.scale = 2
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
