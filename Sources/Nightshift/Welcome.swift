import AppKit
import Combine
import SwiftUI

/// What a tip points at: it stays lit while the rest of the deck dims
enum Hint: Hashable {
    case source, countdown, record, notch
}

/// Where on the deck each of them is
struct HintFrames: PreferenceKey {
    static let defaultValue: [Hint: Anchor<CGRect>] = [:]
    static func reduce(value: inout [Hint: Anchor<CGRect>], nextValue: () -> [Hint: Anchor<CGRect>]) {
        value.merge(nextValue()) { $1 }
    }
}

/// Dims the deck but for the tip's target, with a ring of light around that. It takes no clicks
struct HintLight: View {
    let hint: Hint
    let target: CGRect

    var body: some View {
        let hole = hint == .source ? target.insetBy(dx: -2, dy: -2) : target.insetBy(dx: 1, dy: 1)
        let radius = hole.height / 2
        ZStack(alignment: .topLeading) {
            GeometryReader { geo in
                Path { p in
                    p.addRect(CGRect(origin: .zero, size: geo.size))
                    p.addRoundedRect(in: hole, cornerSize: CGSize(width: radius, height: radius))
                }
                .fill(Color.black.opacity(hint == .source ? 0.7 : 0.5), style: FillStyle(eoFill: true))
            }
            if hint != .countdown {   // The countdown has a light of its own
                Capsule(style: .circular).stroke(Skin.light, lineWidth: 1.6)
                    .shadow(color: Color(hex: 0xdcebf0).opacity(0.8), radius: 5)
                    .shadow(color: Color(hex: 0xdcebf0).opacity(0.4), radius: 12)
                    .frame(width: hole.width, height: hole.height)
                    .offset(x: hole.minX, y: hole.minY)
            }
        }
    }
}

/// The first minutes with Nightshift: a few tips on the real deck, each done by doing it, and the way through macOS's
/// audio permission. Someone who already had an earlier version sees none of it.
@MainActor
final class Welcome: ObservableObject {
    enum Card { case source, permission, silent, play, wait, record, notch }

    @Published private(set) var card: Card?
    /// The tips are running; without them a card can still come up about the permission
    @Published private(set) var touring = false
    @Published private(set) var sourceName = ""

    var isRunning: Bool { model.isRunning }

    private let model: DeckModel
    private let controller: NotchController
    private var panel: NSPanel?
    private var timer: Timer?
    private var cancellables: Set<AnyCancellable> = []
    /// The source chosen by hand, kept so that Try Again can start it
    private var source: AudioSource?
    /// Since when macOS may be showing its question. The deck is closed then: it would cover it
    private var asking: Date?
    /// For how long the source has been playing with nothing to hear, in ticks
    private var silentTicks = 0
    private var touched = false
    /// The hourglass has run while its tip was up
    private var counted = false

    private static let doneKey = "welcomeDone", askedKey = "askedToRecord", heardKey = "heardSource"
    private static let tick = 0.5

    private var heard: Bool {
        get { UserDefaults.standard.bool(forKey: Self.heardKey) }
        set { UserDefaults.standard.set(newValue, forKey: Self.heardKey) }
    }

    /// Call it before anything else has saved a setting: whether there are any tells a new Mac from an update
    static func shouldRun() -> Bool {
        let defaults = UserDefaults.standard
        if let done = defaults.object(forKey: doneKey) as? Bool { return !done }
        let saved = Bundle.main.bundleIdentifier.flatMap { defaults.persistentDomain(forName: $0) } ?? [:]
        let ours = ["islandAlwaysVisible", "autoHandoff", "warmUpBeat", "theme", "sensitivity", "reverseDirection"]
        let known = saved.keys.contains { ours.contains($0) || $0.hasPrefix("SU") }   // SU: the updater's
        defaults.set(known, forKey: doneKey)
        if known { defaults.set(true, forKey: askedKey) }
        return !known
    }

    init(model: DeckModel, controller: NotchController) {
        self.model = model
        self.controller = controller
        model.pick = { [weak self] in self?.pick($0) }
        model.showTips = { [weak self] in self?.start() }
        controller.state.$expanded.dropFirst().receive(on: RunLoop.main).sink { [weak self] in self?.deck(open: $0) }.store(in: &cancellables)
        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .receive(on: RunLoop.main).sink { [weak self] _ in self?.place() }.store(in: &cancellables)
        watch()
    }

    // MARK: Steps

    func start() {
        touring = true
        UserDefaults.standard.set(false, forKey: Self.doneKey)
        watch()
        if model.isRunning && model.hearsSource { afterSound() } else { show(.source) }
    }

    /// On to the next tip, whether or not this one has been tried. Nothing chosen yet: macOS's question comes with the
    /// first source, whenever that is
    func next() {
        switch card {
        case .source, .play: touring ? show(.wait) : show(nil)
        case .wait: show(.record)
        case .record: show(.notch)
        default: finish()
        }
    }

    /// Closed, or done
    func finish() {
        if touring { UserDefaults.standard.set(true, forKey: Self.doneKey) }
        touring = false
        asking = nil
        show(nil)
    }

    private func pick(_ source: AudioSource) {
        self.source = source
        sourceName = source.name
        silentTicks = 0
        if !heard && !UserDefaults.standard.bool(forKey: Self.askedKey) {
            show(.permission)
        } else {
            model.start(source)
        }
    }

    /// Continue: macOS asks as soon as the capture starts, in the middle of the screen, so the deck makes room first
    func ask() {
        guard let source else { return show(touring ? .source : nil) }
        UserDefaults.standard.set(true, forKey: Self.askedKey)
        show(nil)
        controller.collapse()
        silentTicks = 0
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            guard let self else { return }
            self.asking = Date()
            self.model.start(source)
        }
    }

    func notNow() {
        if touring { show(.source) } else { finish() }
    }

    /// The list Nightshift is on is the second one of that page, System Audio Recording Only
    static func openRecordingSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AudioCapture") {
            NSWorkspace.shared.open(url)
        }
    }

    func openSystemSettings() {
        Self.openRecordingSettings()
        controller.collapse()   // Out of its way. The card is there again when the deck opens
    }

    func openShortcuts() {
        finish()
        model.openSettings(.shortcuts)
    }

    private func afterSound() {
        guard touring else {
            controller.expand()   // It made room for macOS's question
            return show(nil)
        }
        show(model.mixMode && model.mix.building != nil ? .wait : .record)
    }

    // MARK: Watching

    private func watch() {
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: Self.tick, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.look() }
        }
    }

    private func look() {
        if model.isRunning && model.hearsSource {
            if !heard { heard = true }
            if asking != nil || card == .silent || card == .play || card == .source || card == .permission {
                asking = nil
                afterSound()
            }
        }
        if !touring && heard && card == nil && asking == nil {
            timer?.invalidate()
            timer = nil
            return
        }
        switch card {
        case .wait:
            if model.isRunning && model.hint == .record { show(.wait) }   // A source, with the tip already up: now it can count
            if model.isRunning && model.mixMode && model.mix.building != nil { counted = true } else if counted { return show(.record) }
        case .record:
            if model.touchingA { touched = true } else if touched { show(.notch) }
        default:
            break
        }
        if !heard && card != .silent && card != .permission { listen() }
    }

    /// Nothing has ever been heard. macOS doesn't say when it was told not to allow it: the sound is just silence. So a
    /// source that plays while nothing arrives is all there is to go by, and a paused one can look the same
    private func listen() {
        if let since = asking {
            if !model.isRunning { asking = nil; return show(.silent) }
            guard Date().timeIntervalSince(since) > 15 else { return }   // Time to answer macOS
            asking = nil
            if !sourcePlays { return show(.play) }
            return giveUp()
        }
        guard model.isRunning, source != nil else { return }
        silentTicks = sourcePlays ? silentTicks + 1 : 0
        if Double(silentTicks) * Self.tick >= 8 { giveUp() }
    }

    /// Stop, too: the player is muted while it is captured, and would stay silent for no reason
    private func giveUp() {
        silentTicks = 0
        model.stop()
        show(.silent)
    }

    private var sourcePlays: Bool {
        AudioSources.list().first { $0.id == source?.id }?.isPlaying ?? false
    }

    // MARK: The card

    private func show(_ card: Card?) {
        self.card = card
        touched = false
        counted = false
        switch card {
        case .source, .permission, .silent, .play: model.hint = .source
        case .wait: model.hint = model.isRunning ? .countdown : .record
        case .record: model.hint = .record
        case .notch: model.hint = .notch
        case nil: model.hint = nil
        }
        controller.hold = card != nil && card != .notch
        if card == .notch {
            model.pinned = false
            controller.collapse()
        } else if card != nil {
            controller.expand()
        }
        place()
    }

    /// Closed by hand, the deck takes the card along; opened again, it is back. Opening it is also what the last one asks for
    private func deck(open: Bool) {
        if open && card == .notch { finish() } else { place() }
    }

    private func place() {
        guard let card, card == .notch || controller.isExpanded else {
            panel?.orderOut(nil)
            return
        }
        let panel = self.panel ?? make()
        self.panel = panel
        let top = controller.underside
        panel.setFrameTopLeftPoint(NSPoint(x: (top.x - panel.frame.width / 2).rounded(), y: top.y))
        guard !panel.isVisible else { return }
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup {   // Once the deck is about open
            $0.duration = 0.35
            panel.animator().alphaValue = 1
        }
    }

    private func make() -> NSPanel {
        let size = WelcomeCard.room
        let panel = NSPanel(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.isMovable = false
        panel.hidesOnDeactivate = false
        panel.level = controller.level
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        panel.isReleasedWhenClosed = false
        let hosting = FirstMouseHostingView(rootView: WelcomeCard().environmentObject(self))
        hosting.sizingOptions = []
        panel.contentView = hosting
        return panel
    }
}

/// A tip, under the deck or under the notch
struct WelcomeCard: View {
    @EnvironmentObject var welcome: Welcome
    /// The window's size: the card is at its top, with room for its shadow
    static let room = CGSize(width: 460, height: 220)

    var body: some View {
        Group {
            if let card = welcome.card {
                WelcomeText(card: card, touring: welcome.touring, source: welcome.sourceName, running: welcome.isRunning) { action in
                    switch action {
                    case .close, .done: welcome.finish()
                    case .next: welcome.next()
                    case .notNow: welcome.notNow()
                    case .ask: welcome.ask()
                    case .settings: welcome.openSystemSettings()
                    case .shortcuts: welcome.openShortcuts()
                    }
                }
                .padding(.top, 14)
            }
        }
        .frame(width: Self.room.width, height: Self.room.height, alignment: .top)
        .environment(\.colorScheme, .dark)
    }
}

struct WelcomeText: View {
    enum Action { case close, next, notNow, ask, settings, shortcuts, done }
    let card: Welcome.Card
    let touring: Bool
    let source: String
    var running = true
    let act: (Action) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.system(size: 14.5, weight: .semibold)).foregroundStyle(Skin.light)
            Text(text).font(.system(size: 12)).lineSpacing(2.5).foregroundStyle(Skin.offWhite.opacity(0.78))
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                if touring, let step {
                    HStack(spacing: 4.5) {
                        ForEach(1...4, id: \.self) { n in
                            RoundedRectangle(cornerRadius: 1.2).fill(n <= step ? Skin.light : Color.white.opacity(0.14))
                                .shadow(color: n <= step ? Color(hex: 0xdcebf0).opacity(0.8) : .clear, radius: 2.5)
                                .frame(width: 6.5, height: 6.5)
                        }
                    }
                    .accessibilityElement()
                    .accessibilityLabel("Step \(step) of 4")
                }
                Spacer(minLength: 0)
                keys
            }
            .buttonStyle(.plain)
            .frame(height: 22)
            .padding(.top, 5)
        }
        .padding(.horizontal, 18)
        .padding(.top, 14)
        .padding(.bottom, 12)
        .frame(width: 400)
        .overlay(alignment: .topTrailing) {
            if touring && card != .notch {
                Button { act(.close) } label: {
                    Image(systemName: "xmark").font(.system(size: 9, weight: .semibold)).foregroundStyle(Skin.label)
                        .frame(width: 24, height: 24).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(8)
                .help("Close the tips. Show Tips on the settings' About page brings them back.")
                .accessibilityLabel("Close the tips")
            }
        }
        .background {
            RoundedRectangle(cornerRadius: 16)
                .fill(LinearGradient(colors: [Color(hex: 0x26272a), Color(hex: 0x18191b)], startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Color.white.opacity(0.11), lineWidth: 1))
                .shadow(color: .black.opacity(0.4), radius: 12, y: 8)
        }
    }

    @ViewBuilder private var keys: some View {
        switch card {
        case .source, .record:
            key("Next", .next)
        case .play:
            key(touring ? "Next" : "OK", .next)
        case .permission:
            quiet("Not Now", .notNow)
            key("Continue", .ask, lit: true)
        case .silent:
            quiet("Not Now", .notNow)
            key("Try Again", .ask)
            key("Open System Settings", .settings, lit: true)
        case .wait:
            if running { Text("Can’t wait? Press Live").font(.system(size: 11)).foregroundStyle(Skin.label) }
            key("Next", .next)
        case .notch:
            key("All Shortcuts", .shortcuts)
            key("Done", .done, lit: true)
        }
    }

    private func quiet(_ title: String, _ action: Action) -> some View {
        Button { act(action) } label: {
            Text(title).font(.system(size: 11)).foregroundStyle(Skin.label).padding(.horizontal, 4).frame(height: 22).contentShape(Rectangle())
        }
    }

    private func key(_ title: String, _ action: Action, lit: Bool = false) -> some View {
        Button { act(action) } label: { KeyLabel(title: title, on: lit) }
    }

    private var step: Int? {
        switch card {
        case .source: return 1
        case .wait: return 2
        case .record: return 3
        case .notch: return 4
        case .permission, .silent, .play: return nil   // They only come up where they are needed
        }
    }

    private var name: String { source.isEmpty ? "the app" : source }

    private var title: String {
        switch card {
        case .source: return "Pick what’s playing"
        case .permission: return "One question from macOS"
        case .silent: return "No sound?"
        case .play: return "Press play"
        case .wait: return "Give it a minute"
        case .record: return "Put two fingers on the record"
        case .notch: return "It’s always up here"
        }
    }

    private var text: String {
        switch card {
        case .source:
            return "Start a song in Spotify, Music or a browser, then choose that app here."
        case .permission:
            return "Next, macOS asks if Nightshift may record audio. Click Allow: that is how the song gets onto the record. It is never saved and never leaves your Mac."
        case .silent:
            return "If \(name) is playing, Nightshift may not be allowed to hear it. Turn it on under System Audio Recording Only, then try again."
        case .play:
            return "Nothing is coming from \(name) yet. Start a song there and the record fills up."
        case .wait:
            return running ? "Nightshift is listening one minute ahead, so you have time to mix in the next song. When the time is up, the record starts by itself."
                : "Pick a song and Nightshift first listens one minute ahead, so you have time to mix in the next one. The record counts down, then starts by itself."
        case .record:
            return "Rest them to hold it, swipe to scratch, lift to let go. With a mouse, click and drag."
        case .notch:
            return "Move away and the deck closes. Point at the notch and it’s back."
        }
    }
}
