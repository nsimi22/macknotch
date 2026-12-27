import Foundation
import Observation
import PerchCore

/// Claude Code's permission prompts. They reach Perch through a hook that the user installs with
/// a button, and that only covers sessions on this Mac.
@MainActor
@Observable
final class ApprovalsStore {
    var requests: [ApprovalRequest] = []
    var isInstalled = false
    var message: String?

    private static let folder = supportFolder.appendingPathComponent("approvals")
    private static let script = supportFolder.appendingPathComponent("claude-approvals.sh")
    /// The real file, so that a link to a dotfiles folder stays a link.
    private static var settings: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".claude/settings.json").resolvingSymlinksInPath()
    }

    @ObservationIgnored private var seen: Set<String> = []

    func start() {
        isInstalled = ApprovalHook.isInstalled(in: try? Data(contentsOf: Self.settings), script: Self.script.path)
        if isInstalled { listen() }
    }

    func setInstalled(_ install: Bool) {
        let files = FileManager.default
        do {
            let old = files.fileExists(atPath: Self.settings.path) ? try Data(contentsOf: Self.settings) : nil
            let new = try ApprovalHook.settings(old, installing: install, script: Self.script.path)
            if install {
                try Data(ApprovalHook.script(folder: Self.folder.path).utf8).write(to: Self.script, options: .atomic)
                try files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: Self.script.path)
            }
            // The first copy is the one from before Perch changed anything.
            let backup = Self.settings.appendingPathExtension("before-perch")
            if let old, !files.fileExists(atPath: backup.path) { try old.write(to: backup) }
            try files.createDirectory(at: Self.settings.deletingLastPathComponent(), withIntermediateDirectories: true)
            try new.write(to: Self.settings, options: .atomic)
            isInstalled = install
            message = nil
            if install {
                listen()
            } else {
                requests = []
                try? files.removeItem(at: Self.folder)
                try? files.removeItem(at: Self.script)
            }
        } catch is ApprovalHook.UnreadableSettings {
            message = localized("Claude Code's settings file could not be read, so nothing was changed.")
        } catch {
            message = error.localizedDescription
        }
    }

    /// The hook only waits while the process named in this file runs.
    private func listen() {
        let files = FileManager.default
        try? files.removeItem(at: Self.folder)
        try? files.createDirectory(
            at: Self.folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]
        )
        try? Data("\(ProcessInfo.processInfo.processIdentifier)".utf8)
            .write(to: Self.folder.appendingPathComponent("pid"), options: .atomic)
    }

    /// Looks for new requests, and for ones that ended or were answered in the terminal.
    func check() {
        guard isInstalled else { return }
        let files = (try? FileManager.default.contentsOfDirectory(
            at: Self.folder, includingPropertiesForKeys: [.contentModificationDateKey]
        )) ?? []
        var waiting: [ApprovalRequest] = []
        for file in files.sorted(by: { $0.path < $1.path }) where file.pathExtension == "request" {
            let id = file.deletingPathExtension().lastPathComponent
            guard !seen.contains(id), let input = try? Data(contentsOf: file),
                  let request = ApprovalRequest(id: id, hookInput: input) else { continue }
            let date = (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
            if let date, request.wasAnswered(after: date, log: logTail(URL(fileURLWithPath: request.log))) {
                try? FileManager.default.removeItem(at: file)
                continue
            }
            waiting.append(request)
        }
        if waiting != requests { requests = waiting }
    }

    func answer(_ request: ApprovalRequest, allow: Bool) {
        let file = Self.folder.appendingPathComponent("\(request.id).answer")
        do {
            try ApprovalRequest.answer(allow: allow).write(to: file, options: .atomic)
            seen.insert(request.id)
            requests.removeAll { $0.id == request.id }
        } catch {
            message = localized("The answer could not be sent. Please answer in the terminal.")
        }
    }
}

func logStart(_ file: URL) -> String {
    guard let handle = try? FileHandle(forReadingFrom: file) else { return "" }
    defer { try? handle.close() }
    return String(decoding: (try? handle.read(upToCount: 65_536)) ?? Data(), as: UTF8.self)
}

/// The end of a log. Logs can be very long, and only the end is needed.
func logTail(_ file: URL) -> String {
    guard let handle = try? FileHandle(forReadingFrom: file) else { return "" }
    defer { try? handle.close() }
    let size = (try? handle.seekToEnd()) ?? 0
    try? handle.seek(toOffset: size > 65_536 ? size - 65_536 : 0)
    return String(decoding: (try? handle.readToEnd()) ?? Data(), as: UTF8.self)
}
