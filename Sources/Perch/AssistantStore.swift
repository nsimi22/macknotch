import Foundation
import Observation
import PerchCore

/// Answers questions with Claude Code, a model on this Mac, or OpenAI.
@MainActor
@Observable
final class AssistantStore {
    enum Mode: String, CaseIterable {
        case ask = "Ask"
        case translate = "Translate"
    }

    enum Provider: String, CaseIterable {
        case claude = "Claude Code"
        case ollama = "Ollama"
        case openAI = "OpenAI"
    }

    static let languages = [
        "English", "Spanish", "French", "German", "Italian", "Portuguese", "Dutch", "Polish", "Japanese",
        "Korean", "Chinese",
    ]

    var mode: Mode = .ask
    var language: String { didSet { UserDefaults.standard.set(language, forKey: "translationLanguage") } }
    var provider: Provider {
        didSet {
            UserDefaults.standard.set(provider.rawValue, forKey: "assistantProvider")
            guard provider != oldValue else { return }
            // What was said to one provider must not be sent to another.
            messages = []
            models = []
            isAvailable = false
            message = nil
        }
    }
    /// The chosen model of the current provider.
    var model: String {
        get { chosen[provider.rawValue] ?? models.first ?? "" }
        set {
            chosen[provider.rawValue] = newValue
            UserDefaults.standard.set(chosen, forKey: "assistantModels")
        }
    }
    var models: [String] = []
    var isAvailable = false
    var hasLoaded = false
    var hasOpenAIKey: Bool
    /// The Claude Code session to continue from. Nil starts fresh.
    var session: AgentSession? { didSet { if session?.id != oldValue?.id { messages = [] } } }
    var prompt = ""
    var messages: [ChatMessage] = []
    var message: String?
    var isBusy = false

    private var chosen: [String: String]
    @ObservationIgnored private var claude: (tool: String, path: String)?

    init() {
        let defaults = UserDefaults.standard
        language = defaults.string(forKey: "translationLanguage") ?? "Spanish"
        provider = defaults.string(forKey: "assistantProvider").flatMap(Provider.init) ?? .claude
        chosen = defaults.dictionary(forKey: "assistantModels") as? [String: String] ?? [:]
        hasOpenAIKey = Keychain.read("openai") != nil
    }

    func setOpenAIKey(_ key: String?) async {
        let saved = Keychain.save(key, "openai")
        hasOpenAIKey = key != nil && saved
        message = saved ? nil : localized("The key could not be saved in your keychain.")
        messages = []
        models = []
        isAvailable = false
        if hasOpenAIKey { await load() }
    }

    /// Finds out what the current provider offers.
    func load() async {
        let asked = provider
        var found: [String] = []
        var problem: String?
        do {
            switch asked {
            case .claude:
                if claude == nil { claude = await Self.findClaude() }
                found = claude == nil ? [] : ClaudeCode.models
            case .ollama:
                if let url = URL(string: "\(Ollama.host)/api/tags") {
                    found = (try? Ollama.models(from: await fetch(URLRequest(url: url)))) ?? []
                }
            case .openAI:
                if let request = Self.openAIRequest("models") { found = try OpenAI.models(from: await fetch(request)) }
            }
        } catch let error as HTTPError where error.status == 401 {
            problem = localized("OpenAI did not accept the key.")
        } catch {
            problem = error.localizedDescription
        }
        // Closing the notch cancels this, which says nothing about the provider.
        guard asked == provider, !Task.isCancelled else { return }
        models = found
        isAvailable = !found.isEmpty
        hasLoaded = true
        message = problem
        if let old = chosen[asked.rawValue], !found.isEmpty, !found.contains(old) { chosen[asked.rawValue] = nil }
    }

    func send() async {
        let text = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !isBusy, !text.isEmpty else { return }
        isBusy = true
        defer { isBusy = false }
        message = nil
        let isTranslation = mode == .translate
        if isTranslation { messages = [] }
        messages.append(ChatMessage(role: .user, text: text))
        prompt = ""
        let sent = isTranslation
            ? [ChatMessage(role: .user, text: ChatRequest.translation(of: text, to: language))] : messages
        do {
            let reply = try await answer(sent, session: isTranslation ? nil : session)
            messages.append(ChatMessage(role: .assistant, text: reply))
        } catch {
            message = error.localizedDescription
            // Back to the text field, so nothing has to be typed again.
            if !messages.isEmpty { messages.removeLast() }
            prompt = text
        }
    }

    private func answer(_ messages: [ChatMessage], session: AgentSession?) async throws -> String {
        switch provider {
        case .claude:
            return try await askClaude(messages, session: session)
        case .ollama:
            guard let url = URL(string: "\(Ollama.host)/api/chat") else { throw URLError(.badURL) }
            return try Ollama.reply(from: await fetch(Self.chat(URLRequest(url: url), model, messages)))
        case .openAI:
            guard let request = Self.openAIRequest("chat/completions") else { throw URLError(.userAuthenticationRequired) }
            return try OpenAI.reply(from: await fetch(Self.chat(request, model, messages)))
        }
    }

    private static func openAIRequest(_ path: String) -> URLRequest? {
        guard let key = Keychain.read("openai"), let url = URL(string: "\(OpenAI.host)/\(path)") else { return nil }
        var request = URLRequest(url: url)
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        return request
    }

    private static func chat(_ request: URLRequest, _ model: String, _ messages: [ChatMessage]) throws -> URLRequest {
        var request = request
        request.timeoutInterval = 180
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try ChatRequest.body(model: model, messages: messages)
        return request
    }

    // MARK: Claude Code

    private func askClaude(_ messages: [ChatMessage], session: AgentSession?) async throws -> String {
        guard let claude else { throw ClaudeCode.Failure(localized("Claude Code was not found on this Mac.")) }
        // Claude Code looks for a session among those of the folder it runs in.
        let folder = session.map { URL(fileURLWithPath: $0.startFolder) } ?? supportFolder
        let result = await runTool(
            claude.tool, ClaudeCode.arguments(model: model, session: session?.sessionID),
            input: ClaudeCode.prompt(for: messages), folder: folder, path: claude.path, timeout: 180
        )
        if let reply = try? ClaudeCode.reply(from: result.output) { return reply }
        if !result.output.isEmpty { return try ClaudeCode.reply(from: result.output) }
        let problem = result.errorText.trimmingCharacters(in: .whitespacesAndNewlines)
        throw ClaudeCode.Failure(problem.isEmpty ? localized("Claude Code gave no answer.") : problem)
    }

    /// Apps do not get the PATH from the user's terminal, so this asks their shell for it.
    private static func findClaude() async -> (tool: String, path: String)? {
        let shell = ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh"
        let mark = "perch-path:"
        let result = await runTool(shell, ["-l", "-i", "-c", "echo \"\(mark)$PATH\""], timeout: 10)
        let line = String(decoding: result.output, as: UTF8.self)
            .split(separator: "\n").last { $0.hasPrefix(mark) }
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        var folders = line.map { $0.dropFirst(mark.count).split(separator: ":").map(String.init) } ?? []
        for folder in ["\(home)/.local/bin", "/opt/homebrew/bin", "/usr/local/bin", "\(home)/.claude/local", "/usr/bin", "/bin"]
        where !folders.contains(folder) {
            folders.append(folder)
        }
        guard let folder = folders.first(where: { FileManager.default.isExecutableFile(atPath: "\($0)/claude") })
        else { return nil }
        return ("\(folder)/claude", folders.joined(separator: ":"))
    }
}
