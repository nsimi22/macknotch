import AppKit
import PerchCore

/// Carries out what the user chose for dropped files.
@MainActor
enum FileActions {
    static func perform(_ action: DropAction, on files: [URL], model: AppModel) {
        switch action {
        case .shelf:
            model.shelf.add(files)
        case .airDrop:
            airDrop(files)
        case .zip:
            Task { report(await zip(files), success: localized("Zipped"), model: model) }
        case .convertToPNG:
            Task { report(await convertToPNG(files), success: localized("Done"), model: model) }
        case .trash:
            NSWorkspace.shared.recycle(files) { _, error in
                Task { @MainActor in report(error == nil, success: localized("Trashed"), model: model) }
            }
        }
    }

    static func airDrop(_ files: [URL]) {
        NSApp.activate(ignoringOtherApps: true)
        NSSharingService(named: .sendViaAirDrop)?.perform(withItems: files)
    }

    private static func report(_ succeeded: Bool, success: String, model: AppModel) {
        model.showNotice(
            symbol: succeeded ? "checkmark.circle.fill" : "exclamationmark.triangle.fill",
            text: succeeded ? success : localized("Failed"), seconds: 3
        )
    }

    nonisolated private static func exists(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path) }

    /// Makes one zip next to the first file. Not on the main thread, because copying can be slow.
    nonisolated private static func zip(_ files: [URL]) async -> Bool {
        guard let first = files.first else { return false }
        let folder = first.deletingLastPathComponent()
        let name = files.count == 1 ? first.deletingPathExtension().lastPathComponent : localized("Archive")
        let archive = availableURL(in: folder, name: name, extension: "zip", exists: exists)
        if files.count == 1 {
            return await runTool("/usr/bin/ditto", ["-c", "-k", "--keepParent", first.path, archive.path]).succeeded
        }
        // ditto packs one folder, so several files are gathered in a temporary one first.
        let staging = FileManager.default.temporaryDirectory.appendingPathComponent("perch-zip-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: staging) }
        do {
            try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
            for file in files {
                let copy = file.pathExtension.isEmpty
                    ? staging.appendingPathComponent(file.lastPathComponent)
                    : availableURL(
                        in: staging, name: file.deletingPathExtension().lastPathComponent,
                        extension: file.pathExtension, exists: exists
                    )
                try FileManager.default.copyItem(at: file, to: copy)
            }
        } catch {
            return false
        }
        return await runTool("/usr/bin/ditto", ["-c", "-k", staging.path, archive.path]).succeeded
    }

    /// Writes PNG copies next to the originals, which stay as they are.
    private static func convertToPNG(_ files: [URL]) async -> Bool {
        let images = DropAction.convertible(files)
        var succeeded = !images.isEmpty
        for image in images {
            let target = availableURL(
                in: image.deletingLastPathComponent(), name: image.deletingPathExtension().lastPathComponent,
                extension: "png", exists: exists
            )
            let result = await runTool("/usr/bin/sips", ["-s", "format", "png", image.path, "--out", target.path])
            succeeded = succeeded && result.succeeded
        }
        return succeeded
    }
}
