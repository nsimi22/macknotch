import Foundation

/// A connected Bluetooth device, read from `system_profiler SPBluetoothDataType -json`.
public struct BluetoothDevice: Equatable, Identifiable, Sendable {
    public struct Battery: Equatable, Sendable {
        public var part: String
        public var percent: Int
    }

    public var name: String
    public var kind: String
    public var batteries: [Battery]
    public var id: String { name }

    public var symbolName: String {
        let text = "\(kind) \(name)".lowercased()
        if text.contains("airpods") { return "airpods" }
        if text.contains("head") { return "headphones" }
        if text.contains("keyboard") { return "keyboard" }
        if text.contains("mouse") { return "computermouse" }
        if text.contains("trackpad") { return "rectangle.and.hand.point.up.left" }
        if text.contains("speaker") { return "hifispeaker" }
        if text.contains("gamepad") || text.contains("controller") { return "gamecontroller" }
        return "dot.radiowaves.left.and.right"
    }

    public static func parse(_ data: Data) -> [BluetoothDevice] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let sections = root["SPBluetoothDataType"] as? [[String: Any]] else { return [] }
        let parts = [
            ("", "device_batteryLevelMain"), ("Left", "device_batteryLevelLeft"),
            ("Right", "device_batteryLevelRight"), ("Case", "device_batteryLevelCase"),
        ]
        return sections
            .flatMap { $0["device_connected"] as? [[String: Any]] ?? [] }
            .flatMap { entry in
                entry.compactMap { name, value -> BluetoothDevice? in
                    guard let details = value as? [String: Any] else { return nil }
                    let batteries = parts.compactMap { part, key -> Battery? in
                        let digits = (details[key] as? String)?.filter(\.isNumber)
                        return digits.flatMap { Int($0) }.map { Battery(part: part, percent: $0) }
                    }
                    return BluetoothDevice(
                        name: name, kind: details["device_minorType"] as? String ?? "", batteries: batteries
                    )
                }
            }
            .sorted { $0.name < $1.name }
    }
}

/// A pull request from GitHub's search API.
public struct PullRequest: Equatable, Identifiable, Sendable {
    public var id: Int
    public var title: String
    public var repository: String
    public var author: String
    public var url: URL

    public static func searchURL(_ filter: String) -> URL? {
        var parts = URLComponents(string: "https://api.github.com/search/issues")
        parts?.queryItems = [
            URLQueryItem(name: "q", value: "is:open is:pr archived:false \(filter)"),
            URLQueryItem(name: "sort", value: "updated"),
            URLQueryItem(name: "per_page", value: "20"),
        ]
        return parts?.url
    }

    public static func decode(_ data: Data) throws -> [PullRequest] {
        struct Response: Decodable {
            struct Item: Decodable {
                struct User: Decodable { var login: String }
                var id: Int
                var title: String
                var html_url: URL
                var repository_url: String
                var user: User?
            }
            var items: [Item]
        }
        return try JSONDecoder().decode(Response.self, from: data).items.map { item in
            PullRequest(
                id: item.id, title: item.title,
                repository: item.repository_url.components(separatedBy: "/").suffix(2).joined(separator: "/"),
                author: item.user?.login ?? "", url: item.html_url
            )
        }
    }
}

/// A Claude Code session, read from the end of its log in `~/.claude/projects`.
public struct AgentSession: Equatable, Identifiable, Sendable {
    public var id: String
    public var folder: String
    public var lastMessage: String
    public var updatedAt: Date

    public var project: String { (folder as NSString).lastPathComponent }

    /// `log` may begin partway through a line, so lines that do not parse are skipped.
    public init?(id: String, log: String, updatedAt: Date) {
        var folder: String?
        var message: String?
        for line in log.split(separator: "\n").reversed() {
            guard let entry = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any]
            else { continue }
            folder = folder ?? entry["cwd"] as? String
            if message == nil, entry["type"] as? String == "assistant" || entry["type"] as? String == "user" {
                message = Self.text(of: entry["message"] as? [String: Any])
            }
            if folder != nil, message != nil { break }
        }
        guard let folder else { return nil }
        self.id = id
        self.folder = folder
        self.lastMessage = message ?? ""
        self.updatedAt = updatedAt
    }

    private static func text(of message: [String: Any]?) -> String? {
        if let text = message?["content"] as? String { return text }
        for block in (message?["content"] as? [[String: Any]] ?? []).reversed() {
            if let text = block["text"] as? String, !text.isEmpty { return text }
            if block["type"] as? String == "tool_use", let name = block["name"] as? String { return "Using \(name)" }
        }
        return nil
    }
}

/// Requests to Ollama, which runs AI models on the Mac itself.
public enum Ollama {
    public static let host = "http://localhost:11434"

    public static func models(from data: Data) throws -> [String] {
        struct Response: Decodable {
            struct Model: Decodable { var name: String }
            var models: [Model]
        }
        return try JSONDecoder().decode(Response.self, from: data).models.map(\.name)
    }

    public static func chatBody(model: String, prompt: String) throws -> Data {
        struct Message: Encodable { var role = "user"; var content: String }
        struct Request: Encodable { var model: String; var messages: [Message]; var stream = false }
        return try JSONEncoder().encode(Request(model: model, messages: [Message(content: prompt)]))
    }

    public static func reply(from data: Data) throws -> String {
        struct Response: Decodable {
            struct Message: Decodable { var content: String }
            var message: Message
        }
        return try JSONDecoder().decode(Response.self, from: data).message.content
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func translationPrompt(_ text: String, to language: String) -> String {
        "Translate the text below into \(language). Reply with the translation only.\n\n\(text)"
    }
}
