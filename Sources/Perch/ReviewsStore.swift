import Foundation
import Observation
import PerchCore

/// Pull requests, merge requests, and Jira issues that wait for the user.
@MainActor
@Observable
final class ReviewsStore {
    var accounts: [ReviewAccount] { didSet { Saved.save(accounts, "reviewAccounts") } }
    var toReview: [PullRequest] = []
    var mine: [PullRequest] = []
    var issues: [PullRequest] = []
    var message: String?

    private struct Found {
        var toReview: [PullRequest] = []
        var mine: [PullRequest] = []
        var issues: [PullRequest] = []
    }

    /// The last answer of each service, kept when a later request fails.
    @ObservationIgnored private var results: [ReviewService: Found] = [:]

    init() {
        accounts = Saved.load([ReviewAccount].self, "reviewAccounts") ?? []
    }

    func connect(_ account: ReviewAccount, token: String) {
        guard Keychain.save(token, account.service.rawValue) else {
            message = localized("The token could not be saved in your keychain.")
            return
        }
        accounts.removeAll { $0.service == account.service }
        results[account.service] = nil
        accounts.append(account)
    }

    func disconnect(_ service: ReviewService) {
        _ = Keychain.save(nil, service.rawValue)
        accounts.removeAll { $0.service == service }
        results[service] = nil
    }

    func refresh() async {
        var problems: [String] = []
        for account in accounts {
            guard let token = Keychain.read(account.service.rawValue) else { continue }
            let client = Client(account: account, token: token)
            var found = Found()
            do {
                switch account.service {
                case .github:
                    let path = "/search/issues"
                    found.toReview += try PullRequest.fromGitHub(
                        await client.get(path, PullRequest.gitHubQuery("review-requested:@me"))
                    )
                    found.mine += try PullRequest.fromGitHub(
                        await client.get(path, PullRequest.gitHubQuery("author:@me"))
                    )
                case .gitlab:
                    let path = "/api/v4/merge_requests"
                    let user = try PullRequest.gitLabUser(await client.get("/api/v4/user"))
                    found.toReview += try PullRequest.fromGitLab(await client.get(
                        path, ["state": "opened", "scope": "all", "reviewer_username": user, "per_page": "20"]
                    ))
                    found.mine += try PullRequest.fromGitLab(await client.get(
                        path, ["state": "opened", "scope": "created_by_me", "per_page": "20"]
                    ))
                case .bitbucket:
                    let user = try PullRequest.bitbucketUser(await client.get("/2.0/user"))
                    found.mine += try PullRequest.fromBitbucket(await client.get(
                        "/2.0/workspaces/\(account.workspace)/pullrequests/\(user)", ["state": "OPEN"]
                    ))
                    found.toReview += try await client.bitbucketReviews(for: user)
                case .jira:
                    found.issues += try PullRequest.fromJira(
                        await client.get("/rest/api/3/search/jql", PullRequest.jiraQuery), account: account
                    )
                }
                // The account may have been removed while this was waiting.
                if accounts.contains(account) { results[account.service] = found }
            } catch let error as HTTPError where error.status == 401 {
                problems.append(localized("%@ did not accept the token.", account.service.title))
            } catch {
                // Closing the notch cancels this, which is not a problem to show.
                if Task.isCancelled { return }
                problems.append("\(account.service.title): \(error.localizedDescription)")
            }
        }
        let found = accounts.compactMap { results[$0.service] }
        toReview = found.flatMap(\.toReview)
        mine = found.flatMap(\.mine)
        issues = found.flatMap(\.issues)
        message = problems.isEmpty ? nil : problems.joined(separator: "\n")
    }

    private struct Client: Sendable {
        let account: ReviewAccount
        let token: String

        func get(_ path: String, _ query: [String: String] = [:]) async throws -> Data {
            guard let url = account.url(path, query) else { throw URLError(.badURL) }
            var request = URLRequest(url: url)
            account.headers(token: token).forEach { request.setValue($1, forHTTPHeaderField: $0) }
            return try await fetch(request)
        }

        /// Bitbucket cannot list reviews across repositories, so this asks the 15 most recently
        /// updated ones.
        func bitbucketReviews(for user: String) async throws -> [PullRequest] {
            let names = try PullRequest.bitbucketRepositories(await get(
                "/2.0/repositories/\(account.workspace)", ["role": "member", "sort": "-updated_on", "pagelen": "15"]
            ))
            return try await withThrowingTaskGroup(of: [PullRequest].self) { group in
                for name in names {
                    group.addTask {
                        try PullRequest.fromBitbucket(await get(
                            "/2.0/repositories/\(name)/pullrequests",
                            ["q": "state=\"OPEN\" AND reviewers.uuid=\"\(user)\""]
                        ))
                    }
                }
                return try await group.reduce(into: []) { $0 += $1 }
            }
        }
    }
}
