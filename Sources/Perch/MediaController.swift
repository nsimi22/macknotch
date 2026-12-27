import AppKit
import Observation
import PerchCore

/// Follows and controls Spotify and Apple Music.
@MainActor
@Observable
final class MediaController {
    private(set) var nowPlaying: NowPlaying?
    /// True when macOS refused to let Perch control a player that is open.
    private(set) var isPermissionDenied = false

    @ObservationIgnored private var isRefreshing = false
    @ObservationIgnored private var needsAnotherRefresh = false
    @ObservationIgnored private var listener: PlayerListener?

    func start() {
        listener = PlayerListener { [weak self] in self?.refresh() }
        refresh()
    }

    func refresh() {
        guard !isRefreshing else {
            needsAnotherRefresh = true
            return
        }
        isRefreshing = true
        Task {
            repeat {
                needsAnotherRefresh = false
                await readPlayers()
            } while needsAnotherRefresh
            isRefreshing = false
        }
    }

    func send(_ command: MediaPlayer.Command) {
        guard let player = nowPlaying?.player, Self.isRunning(player) else { return }
        Task {
            _ = await runAppleScript(player.script(for: command))
            refresh()
        }
    }

    private func readPlayers() async {
        var found: [NowPlaying] = []
        var denied = false
        for player in MediaPlayer.allCases where Self.isRunning(player) {
            let result = await runAppleScript(player.statusScript)
            denied = denied || result.isPermissionDenied
            if let track = NowPlaying(player: player, scriptOutput: result.output, capturedAt: Date()) {
                found.append(track)
            }
        }
        nowPlaying = NowPlaying.preferred(among: found)
        isPermissionDenied = denied && found.isEmpty
    }

    private static func isRunning(_ player: MediaPlayer) -> Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: player.bundleID).isEmpty
    }
}

#if DEBUG
extension MediaController {
    func showSample(_ track: NowPlaying?) { nowPlaying = track }
}
#endif

/// Calls back when a player changes track or state, or quits.
@MainActor
private final class PlayerListener: NSObject {
    private let onChange: () -> Void

    init(onChange: @escaping () -> Void) {
        self.onChange = onChange
        super.init()
        for player in MediaPlayer.allCases {
            // Perch is almost never the active app, and by default macOS holds these
            // notifications back from inactive apps.
            DistributedNotificationCenter.default().addObserver(
                self,
                selector: #selector(playerChanged),
                name: Notification.Name(player.changeNotification),
                object: nil,
                suspensionBehavior: .deliverImmediately
            )
        }
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(playerChanged),
            name: NSWorkspace.didTerminateApplicationNotification,
            object: nil
        )
    }

    @objc private func playerChanged() { onChange() }
}

private struct ScriptResult: Sendable {
    var output: String
    var isPermissionDenied: Bool
}

/// Runs AppleScript in a separate process, so a slow player cannot freeze the notch.
private func runAppleScript(_ source: String) async -> ScriptResult {
    await withCheckedContinuation { continuation in
        let process = Process()
        let output = Pipe()
        let errors = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", source]
        process.standardOutput = output
        process.standardError = errors
        process.terminationHandler = { _ in
            let text = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            let errorText = String(decoding: errors.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            // -1743 is errAEEventNotPermitted.
            continuation.resume(returning: ScriptResult(
                output: text, isPermissionDenied: errorText.contains("-1743")
            ))
        }
        do {
            try process.run()
        } catch {
            process.terminationHandler = nil
            continuation.resume(returning: ScriptResult(output: "", isPermissionDenied: false))
        }
    }
}
