import Foundation

public enum ReviewService: String, CaseIterable, Codable, Identifiable, Sendable {
    case github, gitlab, bitbucket, jira

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .github: "GitHub"
        case .gitlab: "GitLab"
        case .bitbucket: "Bitbucket"
        case .jira: "Jira"
        }
    }

    public var needsHost: Bool { self == .gitlab || self == .jira }
    public var needsEmail: Bool { self == .bitbucket || self == .jira }
    public var needsWorkspace: Bool { self == .bitbucket }
}

/// Where to look for reviews. The token is kept apart from this, in the keychain.
public struct ReviewAccount: Codable, Equatable, Sendable {
    public var service: ReviewService
    public var host: String
    public var email: String
    public var workspace: String

    /// Takes a host as people paste it, such as "https://acme.atlassian.net/jira". Nil if something is missing.
    public init?(service: ReviewService, host: String = "", email: String = "", workspace: String = "") {
        func trim(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
        self.service = service
        self.email = trim(email)
        self.workspace = trim(workspace)
        switch service {
        case .github: self.host = "api.github.com"
        case .bitbucket: self.host = "api.bitbucket.org"
        case .gitlab, .jira:
            let text = trim(host)
            let address = text.contains("://") ? text : "https://\(text)"
            guard let parts = URLComponents(string: address), let name = parts.host, name.contains(".")
            else { return nil }
            self.host = parts.port.map { "\(name):\($0)" } ?? name
        }
        if service.needsEmail, self.email.isEmpty { return nil }
        if service.needsWorkspace, self.workspace.isEmpty { return nil }
    }

    /// Always HTTPS, so the token is never sent in the clear.
    public func url(_ path: String, _ query: [String: String] = [:]) -> URL? {
        var parts = URLComponents(string: "https://\(host)")
        parts?.path = path
        if !query.isEmpty {
            parts?.queryItems = query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        }
        // A plus sign would be read as a space.
        let encoded = parts?.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        parts?.percentEncodedQuery = encoded
        return parts?.url
    }

    public func headers(token: String) -> [String: String] {
        switch service {
        case .github: ["Authorization": "Bearer \(token)", "Accept": "application/vnd.github+json"]
        case .gitlab: ["PRIVATE-TOKEN": token]
        case .bitbucket, .jira:
            [
                "Authorization": "Basic \(Data("\(email):\(token)".utf8).base64EncodedString())",
                "Accept": "application/json",
            ]
        }
    }
}

/// A pull request, merge request, or Jira issue.
public struct PullRequest: Equatable, Identifiable, Sendable {
    public var title: String
    /// Where it belongs: a repository, or a Jira issue's key.
    public var repository: String
    /// Who opened it, or a Jira issue's status.
    public var author: String
    public var url: URL
    public var id: String { url.absoluteString }

    // MARK: GitHub

    public static func gitHubQuery(_ filter: String) -> [String: String] {
        ["q": "is:open is:pr archived:false \(filter)", "sort": "updated", "per_page": "20"]
    }

    public static func fromGitHub(_ data: Data) throws -> [PullRequest] {
        struct Response: Decodable {
            struct Item: Decodable {
                struct User: Decodable { var login: String }
                var title: String
                var html_url: URL
                var repository_url: String
                var user: User?
            }
            var items: [Item]
        }
        return try JSONDecoder().decode(Response.self, from: data).items.map { item in
            PullRequest(
                title: item.title,
                repository: item.repository_url.components(separatedBy: "/").suffix(2).joined(separator: "/"),
                author: item.user?.login ?? "", url: item.html_url
            )
        }
    }

    // MARK: GitLab

    public static func gitLabUser(_ data: Data) throws -> String {
        struct User: Decodable { var username: String }
        return try JSONDecoder().decode(User.self, from: data).username
    }

    public static func fromGitLab(_ data: Data) throws -> [PullRequest] {
        struct Item: Decodable {
            struct Author: Decodable { var username: String }
            struct References: Decodable { var full: String }
            var title: String
            var web_url: URL
            var references: References
            var author: Author?
        }
        return try JSONDecoder().decode([Item].self, from: data).map { item in
            PullRequest(
                title: item.title, repository: item.references.full.components(separatedBy: "!")[0],
                author: item.author?.username ?? "", url: item.web_url
            )
        }
    }

    // MARK: Bitbucket

    public static func bitbucketUser(_ data: Data) throws -> String {
        struct User: Decodable { var uuid: String }
        return try JSONDecoder().decode(User.self, from: data).uuid
    }

    /// Full names, such as "team/app".
    public static func bitbucketRepositories(_ data: Data) throws -> [String] {
        struct Response: Decodable {
            struct Repository: Decodable { var full_name: String }
            var values: [Repository]
        }
        return try JSONDecoder().decode(Response.self, from: data).values.map(\.full_name)
    }

    public static func fromBitbucket(_ data: Data) throws -> [PullRequest] {
        struct Response: Decodable {
            struct Item: Decodable {
                struct Author: Decodable { var display_name: String }
                struct Links: Decodable {
                    struct Link: Decodable { var href: URL }
                    var html: Link
                }
                struct Side: Decodable {
                    struct Repository: Decodable { var full_name: String }
                    var repository: Repository
                }
                var title: String
                var author: Author?
                var links: Links
                var destination: Side
            }
            var values: [Item]
        }
        return try JSONDecoder().decode(Response.self, from: data).values.map { item in
            PullRequest(
                title: item.title, repository: item.destination.repository.full_name,
                author: item.author?.display_name ?? "", url: item.links.html.href
            )
        }
    }

    // MARK: Jira

    public static let jiraQuery = [
        "jql": "assignee = currentUser() AND statusCategory != Done ORDER BY updated DESC",
        "fields": "summary,status", "maxResults": "20",
    ]

    public static func fromJira(_ data: Data, account: ReviewAccount) throws -> [PullRequest] {
        struct Response: Decodable {
            struct Issue: Decodable {
                struct Fields: Decodable {
                    struct Status: Decodable { var name: String }
                    var summary: String
                    var status: Status?
                }
                var key: String
                var fields: Fields
            }
            var issues: [Issue]
        }
        return try JSONDecoder().decode(Response.self, from: data).issues.compactMap { issue in
            account.url("/browse/\(issue.key)").map {
                PullRequest(
                    title: issue.fields.summary, repository: issue.key, author: issue.fields.status?.name ?? "", url: $0
                )
            }
        }
    }
}
