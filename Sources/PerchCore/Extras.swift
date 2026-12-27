import Foundation

/// A notification another app showed, as macOS stores it.
public struct DeliveredNotification: Equatable, Identifiable, Sendable {
    public var id: Int64
    /// The app's bundle identifier.
    public var app: String
    public var title: String
    public var text: String
    public var date: Date

    public init(id: Int64, app: String, title: String, text: String, date: Date) {
        self.id = id
        self.app = app
        self.title = title
        self.text = text
        self.date = date
    }

    /// `record` is the property list from one database row. `delivered` counts seconds since 2001.
    public init?(id: Int64, app: String, record: Data, delivered: Double) {
        guard let root = try? PropertyListSerialization.propertyList(from: record, format: nil) as? [String: Any],
              let request = root["req"] as? [String: Any] else { return nil }
        let parts = ["titl", "subt", "body"].map { request[$0] as? String ?? "" }
        let lines = parts.dropFirst().filter { !$0.isEmpty }
        guard !parts[0].isEmpty || !lines.isEmpty else { return nil }
        self.init(
            id: id, app: app, title: parts[0], text: lines.joined(separator: "\n"),
            date: Date(timeIntervalSinceReferenceDate: delivered)
        )
    }
}

/// A named set of modules, which can switch on by the clock.
public struct ModuleProfile: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var modules: Set<NotchModule>
    public var isScheduled = false
    public var startHour = 9
    public var endHour = 17

    public init(id: UUID = UUID(), name: String, modules: Set<NotchModule>) {
        self.id = id
        self.name = name
        self.modules = modules
    }

    /// An end before the start runs past midnight.
    public func isDue(at hour: Int) -> Bool {
        guard isScheduled, startHour != endHour else { return false }
        return startHour < endHour
            ? (startHour..<endHour).contains(hour) : hour >= startHour || hour < endHour
    }
}

/// What an iPhone shortcut wrote to a text file, one "Name: value" on each line.
public struct PhoneHealth: Equatable, Sendable {
    public struct Entry: Equatable, Identifiable, Sendable {
        public var name: String
        public var value: String
        public var id: String { name }
    }

    public var entries: [Entry]

    public init(text: String, limit: Int = 4) {
        var entries: [Entry] = []
        for line in text.split(whereSeparator: \.isNewline) {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let name = line[..<colon].trimmingCharacters(in: .whitespaces)
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty, !value.isEmpty, !entries.contains(where: { $0.name == name }) else { continue }
            entries.append(Entry(name: name, value: value))
        }
        self.entries = Array(entries.prefix(limit))
    }
}

/// The newest version on GitHub.
public struct AppRelease: Equatable, Sendable {
    public var version: String
    public var page: URL

    public static func decode(_ data: Data) throws -> AppRelease {
        struct Response: Decodable {
            var tag_name: String
            var html_url: URL
        }
        let response = try JSONDecoder().decode(Response.self, from: data)
        let tag = response.tag_name
        return AppRelease(version: tag.hasPrefix("v") ? String(tag.dropFirst()) : tag, page: response.html_url)
    }

    public func isNewer(than installed: String) -> Bool {
        version.compare(installed, options: .numeric) == .orderedDescending
    }
}

/// A volume or brightness key, as macOS reports it in a system event.
public enum MediaKey: Int, Sendable {
    case volumeUp = 0
    case volumeDown = 1
    case brightnessUp = 2
    case brightnessDown = 3
    case mute = 7

    public init?(eventData: Int) {
        self.init(rawValue: (eventData & 0xFFFF_0000) >> 16)
    }

    public static func isPress(eventData: Int) -> Bool { (eventData & 0xFF00) >> 8 == 0x0A }

    /// Moves in sixteenths like macOS, or in quarters of that with Shift and Option held.
    public static func level(_ level: Double, up: Bool, fine: Bool) -> Double {
        let steps = fine ? 64.0 : 16.0
        let moved = (level * steps).rounded() + (up ? 1 : -1)
        return min(1, max(0, moved / steps))
    }
}
