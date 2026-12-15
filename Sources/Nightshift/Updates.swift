import AppKit
import Combine
import Sparkle

/// New versions, through Sparkle: it looks once a day, shows what is new, and installs it when asked.
/// An update found by itself never gets in the way of the music: while an app is captured it only shows in the menu,
/// and its window waits until the decks have been stopped for a moment.
@MainActor
final class Updates: NSObject, SPUUpdaterDelegate, SPUStandardUserDriverDelegate {
    private var controller: SPUStandardUpdaterController?
    private var watching: AnyCancellable?
    private var busy = false
    private var quiet: DispatchWorkItem?
    /// How long the decks must have been stopped. Changing the source stops them too, for an instant
    private let pause: TimeInterval
    /// The version found while the decks were in use, not shown yet
    private(set) var waiting: String?
    var log: ((String) -> Void)?

    /// `busy`: whether the decks are in use
    init(busy: AnyPublisher<Bool, Never>, pause: TimeInterval = 20) {
        self.pause = pause
        super.init()
        // Not in a bare binary from `swift run`, which has no version or feed to go by
        guard Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") != nil else { return }
        watching = busy.removeDuplicates().sink { [weak self] on in
            MainActor.assumeIsolated { self?.decks(inUse: on) }
        }
        controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: self, userDriverDelegate: self)
    }

    var available: Bool { controller != nil }
    var automatic: Bool {
        get { controller?.updater.automaticallyChecksForUpdates ?? false }
        set { controller?.updater.automaticallyChecksForUpdates = newValue }
    }

    /// Asked for from the menu: answers at once, also when there is nothing new. Brings up the one that is waiting, too
    func check() {
        log?("check")
        controller?.checkForUpdates(nil)
    }

    private func decks(inUse: Bool) {
        busy = inUse
        quiet?.cancel()
        quiet = nil
        guard !inUse, waiting != nil else { return }
        let show = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self, !self.busy, self.waiting != nil else { return }
                self.check()
            }
        }
        quiet = show
        DispatchQueue.main.asyncAfter(deadline: .now() + pause, execute: show)
    }

    // MARK: Sparkle

    nonisolated var supportsGentleScheduledUpdateReminders: Bool { true }

    nonisolated func standardUserDriverShouldHandleShowingScheduledUpdate(_ update: SUAppcastItem, andInImmediateFocus immediateFocus: Bool) -> Bool {
        MainActor.assumeIsolated { !busy }
    }

    nonisolated func standardUserDriverWillHandleShowingUpdate(_ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem, state: SPUUserUpdateState) {
        let version = update.displayVersionString
        MainActor.assumeIsolated {
            waiting = handleShowingUpdate ? nil : version
            log?(handleShowingUpdate ? "showing \(version)" : "waiting with \(version)")
        }
    }

    nonisolated func standardUserDriverDidReceiveUserAttention(forUpdate update: SUAppcastItem) {
        MainActor.assumeIsolated { waiting = nil }
    }

    nonisolated func standardUserDriverWillFinishUpdateSession() {
        MainActor.assumeIsolated {
            waiting = nil
            log?("finished")
        }
    }
}
