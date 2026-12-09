import AppKit
import Foundation

/// Fetches the album artwork of the track the captured player is playing, for the record label.
///
/// Spotify and Apple Music are asked over AppleScript, which makes macOS ask once per player for permission to
/// control it. Other sources (browsers and everything else) have no artwork; the label falls back to plain color.
/// All scripting happens on one background queue, never on the main thread and never near the audio path.
@MainActor
final class ArtworkProvider {
    enum Player {
        case spotify, music

        init?(bundleID: String) {
            switch bundleID {
            case "com.spotify.client": self = .spotify
            case "com.apple.Music": self = .music
            default: return nil
            }
        }
    }

    /// Called on the main thread whenever the artwork changes (nil = none)
    var onChange: ((NSImage?) -> Void)?
    /// Called on the main thread when the player moves to another track (not for the first one seen)
    var onTrackChange: (() -> Void)?

    private let queue = DispatchQueue(label: "local.nightshift.artwork", qos: .utility)
    private var timer: Timer?
    private var generation = 0
    private var busy = false
    private var lastTrack = ""

    func start(bundleID: String) {
        stop()
        guard let player = Player(bundleID: bundleID) else { return }
        let gen = generation
        poll(player, gen)
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll(player, gen) }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        generation += 1
        busy = false
        lastTrack = ""
        onChange?(nil)
    }

    private func poll(_ player: Player, _ gen: Int) {
        // One query at a time: the first one may sit behind the system's permission prompt for a while
        guard !busy, gen == generation else { return }
        busy = true
        let known = lastTrack
        queue.async {
            let result = Self.query(player, knownTrack: known)
            DispatchQueue.main.async {
                MainActor.assumeIsolated { [weak self] in
                    guard let self, gen == self.generation else { return }
                    self.busy = false
                    guard let result else { return }   // Same track as before, or the player didn't answer
                    let changed = !self.lastTrack.isEmpty
                    self.lastTrack = result.track
                    self.onChange?(result.image)
                    if changed { self.onTrackChange?() }
                }
            }
        }
    }

    private struct Result {
        let track: String
        let image: NSImage?
    }

    /// Runs on the artwork queue. Returns nil when nothing changed.
    private nonisolated static func query(_ player: Player, knownTrack: String) -> Result? {
        switch player {
        case .spotify:
            // "<track id>|<artwork url>"
            let source = """
            with timeout of 3 seconds
                tell application id "com.spotify.client"
                    if it is running then
                        try
                            return (id of current track) & "|" & (artwork url of current track)
                        end try
                    end if
                end tell
            end timeout
            return ""
            """
            guard let text = run(source)?.stringValue, let bar = text.firstIndex(of: "|") else { return nil }
            let track = String(text[..<bar])
            guard !track.isEmpty, track != knownTrack else { return nil }
            guard let url = URL(string: String(text[text.index(after: bar)...])), url.scheme == "https",
                  let data = try? Data(contentsOf: url) else {
                return Result(track: track, image: nil)
            }
            return Result(track: track, image: NSImage(data: data))

        case .music:
            let idSource = """
            with timeout of 3 seconds
                tell application id "com.apple.Music"
                    if it is running then
                        try
                            return persistent ID of current track
                        end try
                    end if
                end tell
            end timeout
            return ""
            """
            guard let track = run(idSource)?.stringValue, !track.isEmpty, track != knownTrack else { return nil }
            let artSource = """
            with timeout of 3 seconds
                tell application id "com.apple.Music"
                    try
                        return raw data of artwork 1 of current track
                    end try
                end tell
            end timeout
            return ""
            """
            guard let data = run(artSource)?.data, data.count > 64 else { return Result(track: track, image: nil) }
            return Result(track: track, image: NSImage(data: data))
        }
    }

    private nonisolated static func run(_ source: String) -> NSAppleEventDescriptor? {
        var error: NSDictionary?
        let result = NSAppleScript(source: source)?.executeAndReturnError(&error)
        return error == nil ? result : nil
    }
}
