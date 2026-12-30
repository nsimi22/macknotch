import Foundation

/// A music app that Perch controls through AppleScript.
public enum MediaPlayer: String, CaseIterable, Sendable {
    case spotify
    case appleMusic

    public enum Command: String, Sendable {
        case playPause = "playpause"
        case next = "next track"
        case previous = "previous track"
    }

    public var name: String {
        switch self {
        case .spotify: "Spotify"
        case .appleMusic: "Music"
        }
    }

    public var bundleID: String {
        switch self {
        case .spotify: "com.spotify.client"
        case .appleMusic: "com.apple.Music"
        }
    }

    /// The system-wide notification the player posts when its track or state changes.
    public var changeNotification: String {
        switch self {
        case .spotify: "com.spotify.client.PlaybackStateChanged"
        case .appleMusic: "com.apple.Music.playerInfo"
        }
    }

    /// Spotify reports milliseconds, Music reports seconds.
    var durationUnitsPerSecond: Double {
        switch self {
        case .spotify: 1000
        case .appleMusic: 1
        }
    }

    /// Ends a script early when the player is closed. A player announces a change as it quits, so
    /// it can be open when Perch checks and gone once the script runs, and `tell` would reopen it.
    private var stopIfClosed: String {
        "if application id \"\(bundleID)\" is not running then return \"stopped\""
    }

    public func script(for command: Command) -> String {
        """
        \(stopIfClosed)
        tell application id "\(bundleID)" to \(command.rawValue)
        """
    }

    /// Saves the current track's cover to a file. Only Music needs this, since Spotify gives a
    /// web address instead. Fails without creating the file when the track has no cover.
    public static func appleMusicArtworkScript(savingTo path: String) -> String {
        let escaped = path
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        return """
        \(MediaPlayer.appleMusic.stopIfClosed)
        tell application id "\(MediaPlayer.appleMusic.bundleID)" to set cover to raw data of artwork 1 of current track
        set output to open for access POSIX file "\(escaped)" with write permission
        write cover to output
        close access output
        """
    }

    /// Prints the fields `NowPlaying.init(player:scriptOutput:capturedAt:)` reads, or just
    /// "stopped", also when the player is closed.
    public var statusScript: String {
        let artwork = self == .spotify ? "artwork url of current track" : "\"\""
        return """
        \(stopIfClosed)
        set sep to character id 31
        tell application id "\(bundleID)"
            if player state is stopped then return "stopped"
            set stateText to "paused"
            if player state is playing then set stateText to "playing"
            set t to current track
            return stateText & sep & (name of t) & sep & (artist of t) & sep & (album of t) & sep & ((duration of t) as text) & sep & ((player position) as text) & sep & (\(artwork))
        end tell
        """
    }
}
