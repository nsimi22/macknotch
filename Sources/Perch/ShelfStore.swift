import AppKit
import Observation
import PerchCore

/// Keeps the shelf between launches and acts on its files.
@MainActor
@Observable
final class ShelfStore {
    private static let key = "shelfPaths"

    private(set) var list: ShelfList {
        didSet { UserDefaults.standard.set(list.paths, forKey: Self.key) }
    }

    init() {
        list = ShelfList(paths: UserDefaults.standard.stringArray(forKey: Self.key) ?? [])
    }

    func add(_ urls: [URL]) { list.add(urls) }
    func remove(_ url: URL) { list.remove(url) }
    func removeAll() { list.removeAll() }

    func removeMissing() {
        list.removeMissing { FileManager.default.fileExists(atPath: $0.path) }
    }

    func revealInFinder(_ url: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    func airDrop() {
        NSApp.activate(ignoringOtherApps: true)
        NSSharingService(named: .sendViaAirDrop)?.perform(withItems: list.files)
    }
}
