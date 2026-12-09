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

    /// Called on the main thread whenever the track changes, with its artwork and "Title — Artist" (nil = none)
    var onChange: ((NSImage?, String?) -> Void)?
    /// Called on the main thread when the player moves to another track (not for the first one seen)
    var onTrackChange: (() -> Void)?

    private let queue = DispatchQueue(label: "com.chriswu.nightshift.artwork", qos: .utility)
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
        onChange?(nil, nil)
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
                    self.onChange?(result.image, result.title)
                    if changed { self.onTrackChange?() }
                }
            }
        }
    }

    private struct Result {
        let track: String
        let title: String?
        let image: NSImage?
    }

    /// Runs on the artwork queue. Returns nil when nothing changed.
    private nonisolated static func query(_ player: Player, knownTrack: String) -> Result? {
        switch player {
        case .spotify:
            // Track id, title, artist and artwork URL, separated by the unit separator character
            let source = """
            with timeout of 3 seconds
                tell application id "com.spotify.client"
                    if it is running then
                        try
                            set t to current track
                            set s to character id 31
                            return (id of t) & s & (name of t) & s & (artist of t) & s & (artwork url of t)
                        end try
                    end if
                end tell
            end timeout
            return ""
            """
            guard let text = run(source)?.stringValue else { return nil }
            let parts = text.components(separatedBy: "\u{1F}")
            guard parts.count == 4, !parts[0].isEmpty, parts[0] != knownTrack else { return nil }
            let title = Self.title(parts[1], parts[2])
            guard let url = URL(string: parts[3]), url.scheme == "https", let data = try? Data(contentsOf: url) else {
                return Result(track: parts[0], title: title, image: nil)
            }
            return Result(track: parts[0], title: title, image: NSImage(data: data))

        case .music:
            let idSource = """
            with timeout of 3 seconds
                tell application id "com.apple.Music"
                    if it is running then
                        try
                            set t to current track
                            set s to character id 31
                            return (persistent ID of t) & s & (name of t) & s & (artist of t)
                        end try
                    end if
                end tell
            end timeout
            return ""
            """
            guard let text = run(idSource)?.stringValue else { return nil }
            let parts = text.components(separatedBy: "\u{1F}")
            guard parts.count == 3, !parts[0].isEmpty, parts[0] != knownTrack else { return nil }
            let track = parts[0], title = Self.title(parts[1], parts[2])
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
            guard let data = run(artSource)?.data, data.count > 64 else { return Result(track: track, title: title, image: nil) }
            return Result(track: track, title: title, image: NSImage(data: data))
        }
    }

    private nonisolated static func title(_ name: String, _ artist: String) -> String? {
        if name.isEmpty { return nil }
        return artist.isEmpty ? name : "\(name) — \(artist)"
    }

    private nonisolated static func run(_ source: String) -> NSAppleEventDescriptor? {
        var error: NSDictionary?
        let result = NSAppleScript(source: source)?.executeAndReturnError(&error)
        return error == nil ? result : nil
    }
}
