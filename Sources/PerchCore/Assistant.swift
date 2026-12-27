import Foundation

public struct ChatMessage: Equatable, Sendable {
    public enum Role: String, Sendable { case user, assistant }

    public var role: Role
    public var text: String

    public init(role: Role, text: String) {
        self.role = role
        self.text = text
    }
}

/// The request that both Ollama and OpenAI take.
public enum ChatRequest {
    public static func body(model: String, messages: [ChatMessage]) throws -> Data {
        struct Message: Encodable { var role: String; var content: String }
        struct Request: Encodable { var model: String; var messages: [Message]; var stream = false }
        return try JSONEncoder().encode(Request(
            model: model, messages: messages.map { Message(role: $0.role.rawValue, content: $0.text) }
        ))
    }

    public static func translation(of text: String, to language: String) -> String {
        "Translate the text below into \(language). Reply with the translation only.\n\n\(text)"
    }
}

private struct Reply: Decodable { var content: String }

/// AI models that run on the Mac itself.
public enum Ollama {
    public static let host = "http://localhost:11434"

    public static func models(from data: Data) throws -> [String] {
        struct Response: Decodable {
            struct Model: Decodable { var name: String }
            var models: [Model]
        }
        return try JSONDecoder().decode(Response.self, from: data).models.map(\.name)
    }

    public static func reply(from data: Data) throws -> String {
        struct Response: Decodable { var message: Reply }
        return try JSONDecoder().decode(Response.self, from: data).message.content
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

public enum OpenAI {
    public static let host = "https://api.openai.com/v1"

    /// The account's chat models, the newest full-size one first. The list also has speech,
    /// image, and search models, pro models that do not work with chat, and dated copies.
    public static func models(from data: Data) throws -> [String] {
        struct Response: Decodable {
            struct Model: Decodable { var id: String }
            var data: [Model]
        }
        let others = ["audio", "realtime", "transcribe", "tts", "image", "instruct", "search", "codex", "pro"]
        func version(_ id: String) -> String { id.split(separator: "-").prefix(2).joined(separator: "-") }
        return try JSONDecoder().decode(Response.self, from: data).data.map(\.id)
            .filter { id in
                let parts = id.split(separator: "-").map(String.init)
                let isDated = parts.dropFirst(2).contains { $0.count >= 4 && Int($0) != nil }
                return parts.first == "gpt" && !isDated && !others.contains { parts.contains($0) }
            }
            .sorted {
                let order = version($0).compare(version($1), options: .numeric)
                return order == .orderedSame ? $0 < $1 : order == .orderedDescending
            }
    }

    public static func reply(from data: Data) throws -> String {
        struct Response: Decodable {
            struct Choice: Decodable { var message: Reply }
            var choices: [Choice]
        }
        return (try JSONDecoder().decode(Response.self, from: data).choices.first?.message.content ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// Asks the Claude Code that is installed on this Mac, with the user's own login.
public enum ClaudeCode {
    public static let models = ["default", "haiku", "sonnet", "opus"]

    /// Claude gets no tools, so it can only answer. Nothing is saved, and a session that is
    /// continued stays as it is: Claude answers from a copy.
    public static func arguments(model: String, session: String?) -> [String] {
        var arguments = [
            "--print", "--output-format", "json", "--tools", "", "--strict-mcp-config", "--no-session-persistence",
        ]
        if model != "default", models.contains(model) { arguments += ["--model", model] }
        if let session { arguments += ["--resume", session, "--fork-session"] }
        return arguments
    }

    /// Nothing is saved between questions, so each one carries the conversation so far.
    public static func prompt(for messages: [ChatMessage]) -> String {
        guard messages.count > 1, let last = messages.last else { return messages.last?.text ?? "" }
        let earlier = messages.dropLast()
            .map { "\($0.role == .user ? "Me" : "You"): \($0.text)" }
            .joined(separator: "\n\n")
        return "Our conversation so far:\n\n\(earlier)\n\nReply to my next message:\n\n\(last.text)"
    }

    public struct Failure: LocalizedError {
        public var errorDescription: String?

        public init(_ message: String) { errorDescription = message }
    }

    public static func reply(from data: Data) throws -> String {
        struct Response: Decodable {
            var is_error: Bool
            var result: String?
        }
        let response = try JSONDecoder().decode(Response.self, from: data)
        let text = (response.result ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if response.is_error { throw Failure(text.isEmpty ? localized("Claude Code gave no answer.") : text) }
        return text
    }
}
