import Foundation
import Observation
import PerchCore
import Security

@MainActor
@Observable
final class WeatherStore {
    var place: WeatherPlace? {
        didSet { Saved.save(place, "weatherPlace") }
    }
    var usesFahrenheit: Bool {
        didSet {
            UserDefaults.standard.set(usesFahrenheit, forKey: "usesFahrenheit")
            updatedAt = nil
        }
    }
    var report: WeatherReport?
    var message: String?

    @ObservationIgnored private var updatedAt: Date?

    init() {
        place = Saved.load(WeatherPlace?.self, "weatherPlace") ?? nil
        usesFahrenheit = UserDefaults.standard.object(forKey: "usesFahrenheit") as? Bool
            ?? (Locale.current.measurementSystem == .us)
    }

    func choose(city: String) async {
        guard let url = OpenMeteo.searchURL(for: city) else { return }
        do {
            guard let found = try OpenMeteo.place(from: await fetch(URLRequest(url: url))) else {
                message = "No place called \(city) was found."
                return
            }
            place = found
            report = nil
            updatedAt = nil
            await refresh()
        } catch {
            message = error.localizedDescription
        }
    }

    /// Asks for a new forecast at most every 15 minutes.
    func refresh() async {
        if let updatedAt, Date().timeIntervalSince(updatedAt) < 15 * 60 { return }
        guard let place, let url = OpenMeteo.forecastURL(for: place, fahrenheit: usesFahrenheit) else { return }
        do {
            report = try OpenMeteo.report(from: await fetch(URLRequest(url: url)), now: Date())
            updatedAt = Date()
            message = nil
        } catch {
            message = error.localizedDescription
        }
    }
}

/// Finds lyrics for the current track. Off until the user turns it on, because it sends song
/// titles to lrclib.net.
@MainActor
@Observable
final class LyricsStore {
    var lyrics: Lyrics?
    var isEnabled: Bool {
        didSet { UserDefaults.standard.set(isEnabled, forKey: "showsLyrics") }
    }

    @ObservationIgnored private var track: NowPlaying?

    init() {
        isEnabled = UserDefaults.standard.bool(forKey: "showsLyrics")
    }

    func load(for newTrack: NowPlaying?) async {
        guard isEnabled, let newTrack else {
            lyrics = nil
            track = nil
            return
        }
        if let track, track.isSameTrack(as: newTrack) { return }
        track = newTrack
        lyrics = nil
        guard let url = Lyrics.searchURL(for: newTrack), let data = try? await fetch(URLRequest(url: url)),
              track?.isSameTrack(as: newTrack) == true else { return }
        lyrics = Lyrics.decode(data)
    }
}

/// Pull requests on GitHub that wait for the user, or that they opened.
@MainActor
@Observable
final class ReviewsStore {
    var hasToken: Bool
    var toReview: [PullRequest] = []
    var mine: [PullRequest] = []
    var message: String?

    init() {
        hasToken = Keychain.read("github") != nil
    }

    func setToken(_ token: String?) {
        let saved = Keychain.save(token, "github")
        hasToken = token != nil && saved
        message = saved ? nil : "The token could not be saved in your keychain."
        toReview = []
        mine = []
    }

    func refresh() async {
        guard let token = Keychain.read("github") else { return }
        do {
            toReview = try await search("review-requested:@me", token: token)
            mine = try await search("author:@me", token: token)
            message = nil
        } catch let error as HTTPError where error.status == 401 {
            message = "GitHub did not accept the token."
        } catch {
            message = error.localizedDescription
        }
    }

    private func search(_ filter: String, token: String) async throws -> [PullRequest] {
        guard let url = PullRequest.searchURL(filter) else { return [] }
        var request = URLRequest(url: url)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        return try PullRequest.decode(await fetch(request))
    }
}

enum Keychain {
    private static func query(_ account: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "\(AppInfo.name) tokens",
            kSecAttrAccount as String: account,
        ]
    }

    static func read(_ account: String) -> String? {
        var item = query(account)
        item[kSecReturnData as String] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(item as CFDictionary, &result) == errSecSuccess, let data = result as? Data
        else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// Replaces the saved value, or deletes it when `value` is nil.
    static func save(_ value: String?, _ account: String) -> Bool {
        SecItemDelete(query(account) as CFDictionary)
        guard let value else { return true }
        var item = query(account)
        item[kSecValueData as String] = Data(value.utf8)
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
    }
}

/// Asks an AI model that runs on this Mac through Ollama.
@MainActor
@Observable
final class AssistantStore {
    enum Mode: String, CaseIterable {
        case ask = "Ask"
        case translate = "Translate"
    }

    static let languages = [
        "English", "Spanish", "French", "German", "Italian", "Portuguese", "Dutch", "Polish", "Japanese",
        "Korean", "Chinese",
    ]

    var mode: Mode = .ask
    var language: String {
        didSet { UserDefaults.standard.set(language, forKey: "translationLanguage") }
    }
    var model: String {
        didSet { UserDefaults.standard.set(model, forKey: "assistantModel") }
    }
    var models: [String] = []
    var isAvailable = false
    var prompt = ""
    var reply = ""
    var isBusy = false

    init() {
        language = UserDefaults.standard.string(forKey: "translationLanguage") ?? "Spanish"
        model = UserDefaults.standard.string(forKey: "assistantModel") ?? ""
    }

    func loadModels() async {
        guard let url = URL(string: "\(Ollama.host)/api/tags"),
              let found = try? Ollama.models(from: await fetch(URLRequest(url: url))) else {
            isAvailable = false
            return
        }
        models = found
        isAvailable = !found.isEmpty
        if !found.contains(model), let first = found.first { model = first }
    }

    func send() async {
        guard !isBusy, !prompt.isEmpty, let url = URL(string: "\(Ollama.host)/api/chat") else { return }
        isBusy = true
        defer { isBusy = false }
        do {
            var request = URLRequest(url: url, timeoutInterval: 180)
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try Ollama.chatBody(
                model: model, prompt: mode == .ask ? prompt : Ollama.translationPrompt(prompt, to: language)
            )
            reply = try Ollama.reply(from: await fetch(request))
        } catch {
            reply = "That did not work: \(error.localizedDescription)"
        }
    }
}
