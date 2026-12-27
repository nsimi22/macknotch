import Foundation
import Observation
import PerchCore

/// Looks for a newer version on GitHub. It only tells the user: a build without an Apple
/// developer certificate cannot be replaced safely by itself.
@MainActor
@Observable
final class UpdatesStore {
    var available: AppRelease?
    var message: String?
    var checksDaily: Bool { didSet { UserDefaults.standard.set(checksDaily, forKey: "checksForUpdates") } }

    static var installed: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"
    }

    @ObservationIgnored private var lastCheck: Date?

    init() {
        checksDaily = UserDefaults.standard.bool(forKey: "checksForUpdates")
    }

    func checkIfDue(_ now: Date) async {
        guard checksDaily, now.timeIntervalSince(lastCheck ?? .distantPast) >= 24 * 3600 else { return }
        await check()
    }

    func check() async {
        lastCheck = Date()
        guard let account = ReviewAccount(service: .github),
              let url = account.url("/repos/\(AppInfo.repository)/releases/latest") else { return }
        var request = URLRequest(url: url)
        // The repository may be private, and then only the user's own token can see it.
        if let token = Keychain.read(ReviewService.github.rawValue) {
            account.headers(token: token).forEach { request.setValue($1, forHTTPHeaderField: $0) }
        }
        do {
            let release = try AppRelease.decode(await fetch(request))
            available = release.isNewer(than: Self.installed) ? release : nil
            message = available == nil ? localized("This is the newest version.") : nil
        } catch let error as HTTPError where error.status == 404 {
            message = localized("No release was found. If the repository is private, connect GitHub in Code Reviews first.")
        } catch {
            message = error.localizedDescription
        }
    }
}
