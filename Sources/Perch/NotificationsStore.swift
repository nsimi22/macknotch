import AppKit
import Observation
import PerchCore
import SQLite3

/// Shows what other apps notified about. macOS has no official way to do this, so it reads the
/// Notification Center's own database, which needs Full Disk Access. It never writes to it.
@MainActor
@Observable
final class NotificationsStore {
    var isEnabled: Bool {
        didSet {
            UserDefaults.standard.set(isEnabled, forKey: "showsNotifications")
            items = []
            access = .notAsked
            newest = nil
        }
    }
    var access = Access.notAsked
    var items: [DeliveredNotification] = []

    @ObservationIgnored var onNew: (DeliveredNotification) -> Void = { _ in }
    /// The newest one seen, so that old ones are not announced on launch.
    @ObservationIgnored private var newest: Int64?
    @ObservationIgnored private var clearedUpTo: Int64
    @ObservationIgnored private var isReading = false

    init() {
        isEnabled = UserDefaults.standard.bool(forKey: "showsNotifications")
        clearedUpTo = Int64(UserDefaults.standard.integer(forKey: "clearedNotifications"))
    }

    func check() async {
        guard isEnabled, !isReading else { return }
        isReading = true
        defer { isReading = false }
        let found = await Task.detached(priority: .utility) { Self.read() }.value
        guard isEnabled else { return }
        guard let found else {
            access = .denied
            return
        }
        access = .granted
        let last = found.map(\.id).max() ?? 0
        if let newest, let latest = found.first(where: { $0.id > newest }) { onNew(latest) }
        newest = max(newest ?? 0, last)
        let shown = found.filter { $0.id > clearedUpTo }
        if shown != items { items = shown }
    }

    /// Hides them here. They stay in Notification Center.
    func clear() {
        clearedUpTo = max(clearedUpTo, items.map(\.id).max() ?? 0)
        UserDefaults.standard.set(Int(clearedUpTo), forKey: "clearedNotifications")
        items = []
    }

    func open(_ item: DeliveredNotification) {
        guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: item.app) else { return }
        NSWorkspace.shared.openApplication(at: app, configuration: .init())
    }

    static func appName(_ item: DeliveredNotification) -> String {
        guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: item.app) else { return item.app }
        return FileManager.default.displayName(atPath: app.path).replacingOccurrences(of: ".app", with: "")
    }

    static func icon(_ item: DeliveredNotification) -> NSImage {
        guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: item.app) else {
            return NSWorkspace.shared.icon(for: .applicationBundle)
        }
        return NSWorkspace.shared.icon(forFile: app.path)
    }

    /// The newest 30, newest first. Nil without permission.
    nonisolated private static func read() -> [DeliveredNotification]? {
        // macOS 15 moved the database.
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        var paths = ["\(home)/Library/Group Containers/group.com.apple.usernoted/db2/db"]
        var folder = [CChar](repeating: 0, count: Int(PATH_MAX))
        // _CS_DARWIN_USER_DIR
        if confstr(65536, &folder, folder.count) > 0 {
            paths.append(String(cString: folder) + "com.apple.notificationcenter/db2/db")
        }
        for path in paths {
            if let items = read(path) { return items }
        }
        return nil
    }

    nonisolated private static func read(_ path: String) -> [DeliveredNotification]? {
        var database: OpaquePointer?
        defer { sqlite3_close(database) }
        guard sqlite3_open_v2(path, &database, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else { return nil }
        sqlite3_busy_timeout(database, 500)
        let query = """
            SELECT record.rec_id, app.identifier, record.data, record.delivered_date
            FROM record JOIN app ON app.app_id = record.app_id
            WHERE record.delivered_date IS NOT NULL ORDER BY record.rec_id DESC LIMIT 30
            """
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        guard sqlite3_prepare_v2(database, query, -1, &statement, nil) == SQLITE_OK else { return nil }
        var items: [DeliveredNotification] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            guard let app = sqlite3_column_text(statement, 1), let bytes = sqlite3_column_blob(statement, 2)
            else { continue }
            let record = Data(bytes: bytes, count: Int(sqlite3_column_bytes(statement, 2)))
            if let item = DeliveredNotification(
                id: sqlite3_column_int64(statement, 0), app: String(cString: app), record: record,
                delivered: sqlite3_column_double(statement, 3)
            ) {
                items.append(item)
            }
        }
        return items
    }
}
