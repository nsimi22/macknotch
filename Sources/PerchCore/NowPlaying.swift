import Foundation

public struct NowPlaying: Equatable, Sendable {
    public var player: MediaPlayer
    public var isPlaying: Bool
    public var title: String
    public var artist: String
    public var album: String
    public var duration: TimeInterval
    /// Playback position when the player was asked.
    public var position: TimeInterval
    public var artworkURL: URL?
    public var capturedAt: Date

    /// Reads the output of `MediaPlayer.statusScript`. Returns nil when nothing is loaded.
    public init?(player: MediaPlayer, scriptOutput: String, capturedAt: Date) {
        let fields = scriptOutput
            .trimmingCharacters(in: .newlines)
            .components(separatedBy: "\u{1F}")
        guard fields.count == 7, !fields[1].isEmpty else { return nil }
        self.player = player
        self.isPlaying = fields[0] == "playing"
        self.title = fields[1]
        self.artist = fields[2]
        self.album = fields[3]
        self.duration = Self.number(fields[4]) / player.durationUnitsPerSecond
        self.position = Self.number(fields[5])
        self.artworkURL = fields[6].hasPrefix("https://") ? URL(string: fields[6]) : nil
        self.capturedAt = capturedAt
    }

    /// "Artist · Album", leaving out whichever is missing.
    public var subtitle: String {
        [artist, album].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    public func isSameTrack(as other: NowPlaying) -> Bool {
        (player, title, artist, album) == (other.player, other.title, other.artist, other.album)
    }

    /// The position now, carried forward from the last time the player was asked.
    public func position(at date: Date) -> TimeInterval {
        let elapsed = isPlaying ? max(0, date.timeIntervalSince(capturedAt)) : 0
        return min(max(0, position + elapsed), duration)
    }

    public func progress(at date: Date) -> Double {
        duration > 0 ? position(at: date) / duration : 0
    }

    /// When several players are open, the one that is playing wins.
    public static func preferred(among candidates: [NowPlaying]) -> NowPlaying? {
        candidates.first(where: \.isPlaying) ?? candidates.first
    }

    /// AppleScript writes numbers in the system's format, so "12,5" is as likely as "12.5".
    static func number(_ text: String) -> Double {
        let value = Double(text.replacingOccurrences(of: ",", with: ".")) ?? 0
        return value.isFinite ? max(0, value) : 0
    }
}

/// Formats seconds as "3:07" or "1:02:03".
public func playbackTime(_ seconds: TimeInterval) -> String {
    let total = Int(max(0, seconds))
    let (hours, minutes, rest) = (total / 3600, total / 60 % 60, total % 60)
    return hours > 0
        ? String(format: "%d:%02d:%02d", hours, minutes, rest)
        : String(format: "%d:%02d", minutes, rest)
}
