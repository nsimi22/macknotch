import AppKit
import PerchCore
import SwiftUI

// MARK: Notifications

struct NotificationsView: View {
    let notifications: NotificationsStore

    var body: some View {
        if !notifications.isEnabled {
            Placeholder(
                symbol: "bell",
                text: "See other apps' notifications here. Needs Full Disk Access, because\nmacOS keeps them in a protected file. They stay on your Mac.",
                actionTitle: "Turn On"
            ) { notifications.isEnabled = true }
        } else if notifications.access == .denied {
            VStack(spacing: 10) {
                Placeholder(
                    symbol: "lock",
                    text: "Allow \(AppInfo.name) under Full Disk Access, then quit and open it again.",
                    actionTitle: "Open System Settings"
                ) { openPrivacySettings("Privacy_AllFiles") }
                Button("Turn Off") { notifications.isEnabled = false }
            }
        } else if notifications.items.isEmpty {
            Placeholder(symbol: "bell", text: "No new notifications.", actionTitle: "Turn Off") {
                notifications.isEnabled = false
            }
        } else {
            VStack(alignment: .leading, spacing: 6) {
                ScrollView {
                    LazyVStack(spacing: 4) { ForEach(notifications.items) { row($0) } }
                }
                HStack {
                    Button("Clear") { notifications.clear() }
                    Button("Turn Off") { notifications.isEnabled = false }
                }
            }
        }
    }

    private func row(_ item: DeliveredNotification) -> some View {
        Button { notifications.open(item) } label: {
            HStack(spacing: 10) {
                Image(nsImage: NotificationsStore.icon(item)).resizable().frame(width: 28, height: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: item.title.isEmpty ? NotificationsStore.appName(item) : item.title)
                        .fontWeight(.semibold)
                    Text(verbatim: item.text).font(.caption).foregroundStyle(.secondary)
                }
                .lineLimit(1)
                Spacer()
                Text(item.date, style: .time).font(.caption).foregroundStyle(.secondary)
            }
            .padding(6)
            .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 9))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: Code reviews

struct ReviewsView: View {
    let reviews: ReviewsStore
    let isPreview: Bool
    @State private var isManaging = false

    var body: some View {
        if reviews.accounts.isEmpty || isManaging {
            ReviewAccountsView(reviews: reviews) { isManaging = false }
        } else {
            list.refresh(every: 300, unless: isPreview) { await reviews.refresh() }
        }
    }

    private var list: some View {
        let services = Set(reviews.accounts.map(\.service))
        return VStack(alignment: .leading, spacing: 6) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 4) {
                    if let message = reviews.message { Text(message).foregroundStyle(.red) }
                    if services != [.jira] {
                        section("Waiting for your review", reviews.toReview)
                        section("Opened by you", reviews.mine)
                    }
                    if services.contains(.jira) { section("Your Jira issues", reviews.issues) }
                }
            }
            Button("Manage Accounts") { isManaging = true }
        }
    }

    @ViewBuilder private func section(_ title: LocalizedStringKey, _ requests: [PullRequest]) -> some View {
        Text(title).font(.caption).foregroundStyle(.secondary).padding(.top, 4)
        if requests.isEmpty { Text("None") }
        ForEach(requests) { request in
            Button { NSWorkspace.shared.open(request.url) } label: {
                HStack {
                    Text(verbatim: request.title).lineLimit(1)
                    Spacer()
                    Text(verbatim: "\(request.repository) · \(request.author)").foregroundStyle(.secondary).lineLimit(1)
                }
                .frame(minHeight: 24)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }
}

private struct ReviewAccountsView: View {
    let reviews: ReviewsStore
    let onDone: () -> Void
    @State private var service = ReviewService.github
    @State private var host = ""
    @State private var email = ""
    @State private var workspace = ""
    @State private var token = ""

    private var isConnected: Bool { reviews.accounts.contains { $0.service == service } }

    private var account: ReviewAccount? {
        ReviewAccount(
            service: service, host: service == .gitlab && host.isEmpty ? "gitlab.com" : host, email: email,
            workspace: workspace
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Picker("Service", selection: $service) {
                    ForEach(ReviewService.allCases) { Text(verbatim: $0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 300)
                Spacer()
                if !reviews.accounts.isEmpty { Button("Done", action: onDone) }
            }
            if isConnected {
                Text("\(service.title) is connected.")
                Button("Disconnect") { reviews.disconnect(service) }
            } else {
                HStack {
                    if service.needsHost {
                        TextField(service == .jira ? "you.atlassian.net" : "gitlab.com", text: $host)
                    }
                    if service.needsEmail { TextField("Email", text: $email) }
                    if service.needsWorkspace { TextField("Workspace", text: $workspace) }
                    SecureField("Token", text: $token)
                }
                .textFieldStyle(.roundedBorder)
                HStack {
                    Button("Connect") {
                        guard let account else { return }
                        reviews.connect(account, token: token.trimmingCharacters(in: .whitespacesAndNewlines))
                        token = ""
                    }
                    .disabled(token.isEmpty || account == nil)
                    if let tokenPage { Link("Make a Token", destination: tokenPage) }
                }
                Text("Give the token read access only. It is kept in your keychain.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if let message = reviews.message { Text(message).font(.caption).foregroundStyle(.red) }
            Spacer(minLength: 0)
        }
    }

    private var tokenPage: URL? {
        switch service {
        case .github: URL(string: "https://github.com/settings/tokens")
        case .gitlab: account?.url("/-/user_settings/personal_access_tokens")
        case .bitbucket, .jira: URL(string: "https://id.atlassian.com/manage-profile/security/api-tokens")
        }
    }
}

// MARK: Claude Code

struct AgentsView: View {
    let agents: AgentsStore
    let approvals: ApprovalsStore
    let isPreview: Bool

    var body: some View {
        Group {
            if let request = approvals.requests.first {
                ApprovalCard(request: request, approvals: approvals).id(request.id)
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    if agents.sessions.isEmpty {
                        Placeholder(symbol: "terminal", text: "Claude Code sessions from the last day show up here.")
                    } else {
                        ScrollView {
                            LazyVStack(spacing: 6) { ForEach(agents.sessions) { row($0) } }
                        }
                    }
                    footer
                }
            }
        }
        .refresh(every: 5, unless: isPreview) { await agents.refresh() }
    }

    private var footer: some View {
        HStack {
            Button(approvals.isInstalled ? "Stop Answering Here" : "Answer Permission Prompts Here") {
                approvals.setInstalled(!approvals.isInstalled)
            }
            Text(approvals.message.map { "\($0)" } ?? (approvals.isInstalled
                ? "Claude Code's questions show up here and in the terminal."
                : "Adds a hook to Claude Code's settings, and keeps a copy of the old ones."))
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private func row(_ session: AgentSession) -> some View {
        let age = Date().timeIntervalSince(session.updatedAt)
        return HStack(spacing: 10) {
            Circle().fill(age < 30 ? .green : .gray).frame(width: 8, height: 8)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: session.project).fontWeight(.semibold)
                Text(verbatim: session.lastMessage).font(.caption).foregroundStyle(.secondary)
            }
            .lineLimit(1)
            Spacer()
            Text(age < 30 ? "Active" : "\(durationText(age)) ago").font(.caption).foregroundStyle(.secondary)
            Button("Show Folder") { NSWorkspace.shared.open(URL(fileURLWithPath: session.folder)) }
        }
        .padding(8)
        .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 9))
    }
}

private struct ApprovalCard: View {
    let request: ApprovalRequest
    let approvals: ApprovalsStore
    /// Requests can follow each other. A double click on one must not answer the next unread.
    @State private var isReady = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("\(request.project) wants to use \(request.tool)").fontWeight(.semibold)
                Spacer()
                if approvals.requests.count > 1 {
                    Text("\(approvals.requests.count - 1) more waiting").foregroundStyle(.secondary)
                }
            }
            ScrollView {
                Text(verbatim: request.detail)
                    .font(.callout.monospaced())
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
            }
            .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 9))
            HStack {
                Button("Deny") { approvals.answer(request, allow: false) }
                Button("Allow Once") { approvals.answer(request, allow: true) }
                Spacer()
                Text("You can also answer in the terminal.").font(.caption).foregroundStyle(.secondary)
            }
            .controlSize(.large)
            .disabled(!isReady)
        }
        .task {
            try? await Task.sleep(for: .milliseconds(700))
            isReady = true
        }
    }
}

// MARK: Assistant

struct AssistantView: View {
    @Bindable var assistant: AssistantStore
    let agents: AgentsStore
    let isPreview: Bool
    @State private var key = ""

    var body: some View {
        VStack(spacing: 8) {
            controls
            if assistant.isAvailable {
                conversation
                composer
            } else {
                setup.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .task(id: assistant.provider) {
            guard !isPreview else { return }
            await assistant.load()
            if assistant.provider == .claude { await agents.refresh() }
        }
    }

    private var controls: some View {
        HStack {
            Picker("Mode", selection: $assistant.mode) {
                ForEach(AssistantStore.Mode.allCases, id: \.self) { Text(LocalizedStringKey($0.rawValue)) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 150)
            if assistant.mode == .translate {
                Picker("To", selection: $assistant.language) {
                    ForEach(AssistantStore.languages, id: \.self) { Text(LocalizedStringKey($0)) }
                }
                .frame(width: 140)
            } else if assistant.provider == .claude {
                Picker("Chat", selection: Binding(
                    get: { assistant.session?.id },
                    set: { id in assistant.session = agents.sessions.first { $0.id == id } }
                )) {
                    Text("New chat").tag(String?.none)
                    ForEach(agents.sessions) { session in
                        Text(verbatim: "\(session.project): \(session.lastMessage.prefix(40))").tag(Optional(session.id))
                    }
                }
                .labelsHidden()
                .frame(width: 180)
                .help("Continue from a Claude Code session. The session itself stays as it is.")
            }
            Spacer()
            Picker("Provider", selection: $assistant.provider) {
                ForEach(AssistantStore.Provider.allCases, id: \.self) { Text(verbatim: $0.rawValue) }
            }
            .labelsHidden()
            .frame(width: 130)
            if assistant.isAvailable {
                Picker("Model", selection: $assistant.model) {
                    ForEach(assistant.models, id: \.self) { Text(verbatim: $0.capitalized) }
                }
                .labelsHidden()
                .frame(width: 120)
                if assistant.provider == .openAI {
                    Button("Remove Key") { Task { await assistant.setOpenAIKey(nil) } }
                }
            }
        }
        // An answer belongs to the chat it was asked in.
        .disabled(assistant.isBusy)
    }

    private var conversation: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 8) {
                ForEach(Array(assistant.messages.enumerated()), id: \.offset) { _, message in
                    Text(verbatim: message.text)
                        .textSelection(.enabled)
                        .foregroundStyle(message.role == .user ? .secondary : .primary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                if assistant.isBusy { Text("Thinking…").foregroundStyle(.secondary) }
                if let message = assistant.message { Text(message).foregroundStyle(.red) }
            }
        }
        .defaultScrollAnchor(assistant.messages.isEmpty ? .top : .bottom)
    }

    private var composer: some View {
        HStack {
            TextField(
                assistant.mode == .ask ? "Ask anything" : "Text to translate", text: $assistant.prompt, axis: .vertical
            )
            .lineLimit(1...3)
            .textFieldStyle(.roundedBorder)
            .onSubmit(send)
            Button("Send", action: send).disabled(assistant.prompt.isEmpty || assistant.isBusy)
            if !assistant.messages.isEmpty {
                Button("Clear") { assistant.messages = [] }.disabled(assistant.isBusy)
            }
        }
    }

    @ViewBuilder private var setup: some View {
        VStack(spacing: 10) {
            if let message = assistant.message { Text(message).foregroundStyle(.red) }
            switch assistant.provider {
            case .claude:
                Text(assistant.hasLoaded ? "Claude Code was not found on this Mac." : "Looking for Claude Code…")
                if assistant.hasLoaded { help("Get Claude Code", "https://code.claude.com/docs") }
            case .ollama:
                Text("Install Ollama, download a model, and leave it running.")
                help("Get Ollama", "https://ollama.com")
            case .openAI:
                if assistant.hasOpenAIKey {
                    Button("Remove Key") { Task { await assistant.setOpenAIKey(nil) } }
                } else {
                    HStack {
                        SecureField("OpenAI key", text: $key).textFieldStyle(.roundedBorder).frame(width: 260)
                        Button("Connect") {
                            let entered = key.trimmingCharacters(in: .whitespacesAndNewlines)
                            key = ""
                            Task { await assistant.setOpenAIKey(entered) }
                        }
                        .disabled(key.isEmpty)
                    }
                    Text("What you ask goes to OpenAI, which bills your account. The key is kept in your keychain.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }

    private func help(_ title: LocalizedStringKey, _ address: String) -> some View {
        HStack {
            if let url = URL(string: address) { Link(title, destination: url) }
            Button("Check Again") { Task { await assistant.load() } }
        }
    }

    private func send() { Task { await assistant.send() } }
}
