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
            guard usesFahrenheit != oldValue else { return }
            // The old numbers are in the other unit.
            report = nil
            updatedAt = nil
            Task { await refresh() }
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
                message = localized("No place called %@ was found.", city)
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
        let fahrenheit = usesFahrenheit
        guard let place, let url = OpenMeteo.forecastURL(for: place, fahrenheit: fahrenheit) else { return }
        do {
            let report = try OpenMeteo.report(from: await fetch(URLRequest(url: url)), now: Date())
            // Either may have changed while this was waiting.
            guard fahrenheit == usesFahrenheit, place == self.place else { return }
            self.report = report
            updatedAt = Date()
            message = nil
        } catch {
            // Closing the notch cancels this, which is not a problem to show.
            if Task.isCancelled { return }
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
        guard let url = Lyrics.searchURL(for: newTrack) else { return }
        let data = try? await fetch(URLRequest(url: url))
        guard track?.isSameTrack(as: newTrack) == true else { return }
        guard let data else {
            // Not finished, so the next look at this song tries again.
            track = nil
            return
        }
        lyrics = Lyrics.decode(data)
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
