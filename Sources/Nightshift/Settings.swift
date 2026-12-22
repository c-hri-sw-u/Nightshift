import AppKit
import SwiftUI

/// The pages of the settings window
enum SettingsPage: String, CaseIterable {
    case general, shortcuts, about

    var title: String { rawValue.capitalized }
    var symbol: String {
        switch self {
        case .general: return "slider.horizontal.3"
        case .shortcuts: return "keyboard"
        case .about: return "opticaldisc"
        }
    }
    /// Each page has the size it needs; the window follows. No higher than fits between the open deck and the Dock on a
    /// 14-inch MacBook, so ? never puts the tabs behind the deck
    var size: CGSize {
        switch self {
        case .general: return CGSize(width: 480, height: 584)
        case .shortcuts: return CGSize(width: 824, height: 576)
        case .about: return CGSize(width: 480, height: 400)
        }
    }
}

/// What the settings window shows and changes. Some of it is kept elsewhere (macOS has the login item, Sparkle its own
/// setting), so it is read from there each time, and `refresh` looks again.
@MainActor
final class AppSettings: ObservableObject {
    @Published var page: SettingsPage
    private weak var controller: NotchController?
    private weak var updates: Updates?

    init(page: SettingsPage = .general, controller: NotchController? = nil, updates: Updates? = nil) {
        self.page = page
        self.controller = controller
        self.updates = updates
    }

    func refresh() { objectWillChange.send() }

    var alwaysShow: Bool {
        get { controller?.alwaysShow ?? true }
        set { objectWillChange.send(); controller?.alwaysShow = newValue }
    }
    var launchAtLogin: Bool {
        get { LoginItem.isOn }
        set { if newValue != LoginItem.isOn { LoginItem.toggle() }; objectWillChange.send() }
    }
    var canUpdate: Bool { updates?.available ?? false }
    var automaticUpdates: Bool {
        get { updates?.automatic ?? true }
        set { objectWillChange.send(); updates?.automatic = newValue }
    }
    func checkForUpdates() { updates?.check() }
    func openRecordingSettings() { Welcome.openRecordingSettings() }

    static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "development build"
    }
}

// MARK: - The window

/// Takes the keyboard without activating the app, like the deck: macOS may refuse to bring an app without a Dock icon
/// forward, and this way the app in use stays the active one and has the keyboard again when the window closes.
/// Esc, ? and ⌘W close it: the app has no main menu that would answer to them.
private final class SettingsPanel: NSPanel {
    override var canBecomeKey: Bool { true }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 || event.characters == "?" {
            if !event.isARepeat { performClose(nil) }   // The ? that opened it may still be held
        } else {
            super.keyDown(with: event)
        }
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.modifierFlags.intersection([.command, .shift, .option, .control]) == .command,
           event.charactersIgnoringModifiers == "w" {
            performClose(nil)
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
}

/// Owns the settings window. It is made the first time it is asked for, and kept.
@MainActor
final class SettingsWindow: NSObject, NSWindowDelegate {
    private let model: DeckModel
    private let controller: NotchController
    private let settings: AppSettings
    private var window: NSWindow?

    init(model: DeckModel, controller: NotchController, updates: Updates?) {
        self.model = model
        self.controller = controller
        settings = AppSettings(controller: controller, updates: updates)
    }

    func show(_ page: SettingsPage? = nil) {
        let window = self.window ?? make()
        self.window = window
        if let page { settings.page = page }
        settings.refresh()
        fit(settings.page, animate: false)
        if !window.isVisible { place(window) }
        window.orderFrontRegardless()
        window.makeKey()
    }

    private func make() -> NSWindow {
        let window = SettingsPanel(contentRect: NSRect(origin: .zero, size: settings.page.size),
                                   styleMask: [.titled, .closable, .fullSizeContentView, .nonactivatingPanel], backing: .buffered, defer: false)
        window.title = "Nightshift Settings"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.hidesOnDeactivate = false
        window.becomesKeyOnlyIfNeeded = false
        window.appearance = NSAppearance(named: .darkAqua)
        window.backgroundColor = NSColor(Color(hex: 0x1a1b1d))
        window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        window.delegate = self
        let view = SettingsView { [weak self] in self?.fit($0, animate: true) }
            .environmentObject(model).environmentObject(settings)
        let hosting = NSHostingView(rootView: view)
        hosting.sizingOptions = []   // `fit` sizes the window
        window.contentView = hosting
        return window
    }

    /// The page's size, with the top edge and the middle where they were
    private func fit(_ page: SettingsPage, animate: Bool) {
        guard let window else { return }
        let old = window.frame
        let size = window.frameRect(forContentRect: NSRect(origin: .zero, size: page.size)).size
        guard size != old.size else { return }
        let frame = NSRect(x: (old.midX - size.width / 2).rounded(), y: old.maxY - size.height, width: size.width, height: size.height)
        window.setFrame(window.constrainFrameRect(frame, to: window.screen), display: true, animate: animate && window.isVisible)
    }

    /// In the middle of the deck's screen, and below the open deck where there is room, so both can be seen
    private func place(_ window: NSWindow) {
        let deck = controller.openFrame
        guard let visible = (NSScreen.screens.first { $0.frame.intersects(deck) } ?? NSScreen.main)?.visibleFrame else { return window.center() }
        let size = window.frame.size
        let top = max(visible.minY + size.height, min(visible.maxY, deck.minY) - 16)
        window.setFrameOrigin(NSPoint(x: (visible.midX - size.width / 2).rounded(), y: min(top, visible.maxY) - size.height))
    }

    func windowDidBecomeKey(_ notification: Notification) { settings.refresh() }   // System Settings may have changed something
}

// MARK: - What is in it

struct SettingsView: View {
    var onPage: (SettingsPage) -> Void = { _ in }

    @EnvironmentObject var settings: AppSettings

    var body: some View {
        VStack(spacing: 0) {
            tabs
            Rectangle().fill(Color.black.opacity(0.5)).frame(height: 1)
            Rectangle().fill(Color.white.opacity(0.05)).frame(height: 1)
            Group {
                switch settings.page {
                case .general: GeneralPage()
                case .shortcuts: ShortcutsPage()
                case .about: AboutPage()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .frame(width: settings.page.size.width, height: settings.page.size.height, alignment: .top)
        .background {
            LinearGradient(colors: Metal.black.sheet, startPoint: .topLeading, endPoint: .bottomTrailing)
                .overlay(Metal.black.grain.resizable(resizingMode: .tile))
        }
        .ignoresSafeArea()
        .environment(\.metal, .black)
        .environment(\.colorScheme, .dark)
    }

    private var tabs: some View {
        HStack(spacing: 4) {
            ForEach(SettingsPage.allCases, id: \.self) { page in
                let on = settings.page == page
                Button {
                    guard !on else { return }
                    settings.page = page
                    onPage(page)
                } label: {
                    VStack(spacing: 5) {
                        Image(systemName: page.symbol).font(.system(size: 17)).frame(height: 20)
                        Text(page.title).font(.system(size: 11, weight: .medium))
                    }
                    .foregroundStyle(on ? Skin.light : Skin.label)
                    .shadow(color: on ? Color(hex: 0xdcebf0).opacity(0.45) : .clear, radius: 4)
                    .frame(width: 84, height: 52)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Color.black.opacity(on ? 0.28 : 0)))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(.top, 12)
        .padding(.bottom, 8)
        .frame(maxWidth: .infinity)
    }
}

// MARK: General

private struct GeneralPage: View {
    @EnvironmentObject var model: DeckModel
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            section("Look") {
                HStack(spacing: 12) {
                    ForEach(Theme.allCases, id: \.self) { theme in
                        ThemeKey(theme: theme, on: model.theme == theme) { model.choose(theme) }
                    }
                }
                Row("Island", "The black tab at the top of the screen") {
                    Choice(options: [("Always", true), ("While capturing", false)], selection: $settings.alwaysShow)
                }
            }
            section("Scratching") {
                Row("Sensitivity", "How far a swipe moves the record") {
                    Choice(options: [("Fine", 1.5), ("Normal", 3), ("Fast", 5), ("Very fast", 8)], selection: $model.sensitivity)
                }
                Row("Reverse direction", "Swipe the other way to push the record forward") { Switch("Reverse direction", $model.reverseDirection) }
            }
            section("Mixing") {
                Row("Auto hand-off", "The other deck starts the next song by itself") { Switch("Auto hand-off", $model.autoHandoff) }
                Row("Warm-up beat", "Drums play along until Deck A comes in") { Switch("Warm-up beat", $model.warmUpBeat) }
            }
            section("App") {
                Row("No sound? Allow system audio recording") {
                    Button { settings.openRecordingSettings() } label: { KeyLabel(title: "Open System Settings") }.buttonStyle(.plain)
                }
                Row("Launch at login") { Switch("Launch at login", $settings.launchAtLogin) }
                if settings.canUpdate {
                    Row("Check for updates automatically") {
                        Button { settings.checkForUpdates() } label: { KeyLabel(title: "Check Now") }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Check for updates now")
                        Switch("Check for updates automatically", $settings.automaticUpdates)
                    }
                }
            }
        }
        .padding(.horizontal, 28)
        .padding(.top, 16)
    }

    private func section<Content: View>(_ title: String, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(title).font(.system(size: 11, weight: .semibold)).foregroundStyle(Skin.label)
            content()
        }
    }
}

/// A setting: what it is called, what it does, and its control at the right
private struct Row<Control: View>: View {
    let title: String
    let detail: String?
    let control: Control

    init(_ title: String, _ detail: String? = nil, @ViewBuilder control: () -> Control) {
        self.title = title
        self.detail = detail
        self.control = control()
    }

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13)).foregroundStyle(Skin.offWhite)
                if let detail { Text(detail).font(.system(size: 11)).foregroundStyle(Skin.label) }
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            control
        }
    }
}

/// On and off: lit from behind while on, like the console's keys
private struct Switch: View {
    let title: String
    @Binding var on: Bool

    init(_ title: String, _ on: Binding<Bool>) {
        self.title = title
        _on = on
    }

    var body: some View {
        Button { on.toggle() } label: {
            Capsule().fill(on ? Skin.light : Metal.black.window)
                .overlay(Capsule().strokeBorder(Color.white.opacity(on ? 0 : 0.12), lineWidth: 1))
                .shadow(color: on ? Color(hex: 0xdcebf0).opacity(0.4) : .clear, radius: 5)
                .overlay(alignment: on ? .trailing : .leading) {
                    Circle().fill(LinearGradient(colors: on ? Metal.black.key : [Color(hex: 0x74797c), Color(hex: 0x55595c)],
                                                 startPoint: .topLeading, endPoint: .bottomTrailing))
                        .padding(3)
                }
                .frame(width: 34, height: 20)
                .contentShape(Capsule())
                .animation(.easeOut(duration: 0.14), value: on)
        }
        .buttonStyle(.plain)
        .accessibilityRepresentation { Toggle(title, isOn: $on) }
    }
}

/// A key with a word on it, lit from behind while on
struct KeyLabel: View {
    let title: String
    var on = false

    var body: some View {
        Text(title)
            .font(.system(size: 11, weight: .medium))
            .keyPrint(.black, lit: on)
            .fixedSize()
            .padding(.horizontal, 9)
            .frame(height: 22)
            .background(KeyFace(corner: 5, lit: on ? 1 : 0))
            .contentShape(Rectangle())
    }
}

/// One of a few: a row of keys, the chosen one lit
private struct Choice<Value: Equatable>: View {
    let options: [(title: String, value: Value)]
    @Binding var selection: Value

    var body: some View {
        HStack(spacing: 5) {
            ForEach(Array(options.enumerated()), id: \.offset) { _, option in
                let on = selection == option.value
                Button { selection = option.value } label: {
                    KeyLabel(title: option.title, on: on)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }
}

/// A theme as a small console: deck, mixer, deck
private struct ThemeKey: View {
    let theme: Theme
    let on: Bool
    let choose: () -> Void

    var body: some View {
        Button(action: choose) {
            VStack(spacing: 7) {
                HStack(spacing: 1.5) {
                    deck
                    sheet(theme.mixer).frame(width: 30)
                        .overlay {
                            HStack(alignment: .bottom, spacing: 3) {
                                ForEach([14, 22, 18], id: \.self) { h in
                                    Rectangle().fill(Skin.light.opacity(0.9)).frame(width: 3, height: CGFloat(h))
                                }
                            }
                        }
                    deck
                }
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .padding(4)
                .background(RoundedRectangle(cornerRadius: 10).fill(Color.black))
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(on ? Skin.light : Color.white.opacity(0.1), lineWidth: on ? 1.5 : 1))
                .shadow(color: on ? Color(hex: 0xdcebf0).opacity(0.35) : .clear, radius: 5)
                .frame(height: 56)
                Text(theme == .duo ? "Silver mixer" : theme.name)
                    .font(.system(size: 11, weight: on ? .medium : .regular))
                    .foregroundStyle(on ? Skin.light : Skin.label)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(theme.name)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private var deck: some View {
        sheet(theme.deck).overlay {
            Circle().fill(Color(hex: 0x0c0d0e)).overlay(Circle().fill(Color(hex: 0x55595c)).frame(width: 8, height: 8))
                .frame(width: 30, height: 30)
        }
    }

    private func sheet(_ metal: Metal) -> some View {
        LinearGradient(colors: metal.sheet, startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

// MARK: Shortcuts

/// Every shortcut, in two columns, large enough to read
private struct ShortcutsPage: View {
    var body: some View {
        let groups = Shortcuts.groups
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 32) {
                column([groups[0], groups[1], groups[4], groups[7]])     // Record, decks, MIX, window
                column([groups[2], groups[3], groups[5], groups[6]])     // Crossfader, volume, SCRATCH, knobs
            }
            Text("The keys work once you have clicked the deck or touched a record.")
                .font(.system(size: 11)).foregroundStyle(Skin.label)
        }
        .padding(.horizontal, 28)
        .padding(.top, 16)
    }

    private func column(_ part: [Shortcuts.Group]) -> some View {
        VStack(alignment: .leading, spacing: 13) {
            ForEach(Array(part.enumerated()), id: \.offset) { _, group in
                VStack(alignment: .leading, spacing: 4.5) {
                    Text(group.title).font(.system(size: 11, weight: .semibold)).foregroundStyle(Skin.label)
                        .padding(.bottom, 1)
                    ForEach(Array(group.rows.enumerated()), id: \.offset) { _, row in
                        HStack(alignment: .top, spacing: 10) {
                            KeyCaps(keys: row.keys).frame(width: 126, height: 17, alignment: .leading)
                            Text(row.effect).font(.system(size: 11.5)).foregroundStyle(Skin.offWhite)
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(.top, 1)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }
}

/// "Hold ← or A", with the keys drawn as keys and the words left as words
private struct KeyCaps: View {
    let keys: String

    var body: some View {
        HStack(spacing: 3) {
            ForEach(Array(keys.split(separator: " ").enumerated()), id: \.offset) { _, part in
                let word = String(part)
                if Self.isKey(word) {
                    Text(word).font(.system(size: 10, weight: .semibold)).foregroundStyle(Skin.offWhite)
                        .padding(.horizontal, 4)
                        .frame(minWidth: 17, minHeight: 17)
                        .background(KeyFace(corner: 3.5, lit: 0))
                } else {
                    Text(word).font(.system(size: 11)).foregroundStyle(Skin.label)
                }
            }
        }
        .lineLimit(1)
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(keys)
    }

    private static func isKey(_ word: String) -> Bool {
        ["Return", "Space", "Esc"].contains(word) || (word.count == 1 && word != "+" && word != "·")
    }
}

// MARK: About

private struct AboutPage: View {
    @EnvironmentObject var model: DeckModel
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        VStack(spacing: 0) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 104, height: 104)
            Text("Nightshift").font(.system(size: 20, weight: .semibold)).foregroundStyle(Skin.light).padding(.top, 8)
            Text("Version \(AppSettings.version)").font(.system(size: 11)).monospacedDigit().foregroundStyle(Skin.label)
                .textSelection(.enabled).padding(.top, 3)
            Text("A DJ deck in your Mac’s notch, for any app that plays sound.")
                .font(.system(size: 12)).foregroundStyle(Skin.offWhite).padding(.top, 12)
            HStack(spacing: 8) {
                if settings.canUpdate {
                    Button { settings.checkForUpdates() } label: { Text("Check for Updates…").modifier(Pill()) }
                }
                Button { model.showTips() } label: { Text("Show Tips").modifier(Pill()) }
                    .help("The tips from the first launch, again")
                link("Website", "https://gochris.work/Nightshift/")
                link("GitHub", "https://github.com/c-hri-sw-u/Nightshift")
            }
            .buttonStyle(.plain)
            .padding(.top, 16)
            Text("© 2026 \(Text("[Chris Wu](https://gochris.work)").underline()). Free software under the GPL 3.0.\nUpdates by Sparkle (MIT). Song names in Fusion Pixel (SIL OFL 1.1).")
                .font(.system(size: 10.5)).foregroundStyle(Skin.label).tint(Skin.offWhite)
                .multilineTextAlignment(.center).lineSpacing(3)
                .padding(.top, 22)
        }
        .padding(.top, 20)
        .frame(maxWidth: .infinity)
    }

    private func link(_ title: String, _ address: String) -> some View {
        Button { if let url = URL(string: address) { NSWorkspace.shared.open(url) } } label: { Text(title).modifier(Pill()) }
            .accessibilityAddTraits(.isLink)
    }
}
