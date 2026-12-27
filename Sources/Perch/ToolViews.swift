import AppKit
import AVFoundation
import PerchCore
import SwiftUI

// MARK: Clipboard

struct ClipboardView: View {
    let clipboard: ClipboardStore

    var body: some View {
        if !clipboard.isEnabled {
            Placeholder(
                symbol: "doc.on.clipboard",
                text: "Keep the last things you copied. They are never saved to disk,\nand passwords from password managers are skipped.",
                actionTitle: "Turn On"
            ) { clipboard.isEnabled = true }
        } else if clipboard.history.items.isEmpty {
            Placeholder(symbol: "doc.on.clipboard", text: "Text you copy shows up here.", actionTitle: "Turn Off") {
                clipboard.isEnabled = false
            }
        } else {
            VStack(alignment: .leading, spacing: 6) {
                ScrollView {
                    LazyVStack(spacing: 4) {
                        ForEach(clipboard.history.items, id: \.self) { item in
                            Button { clipboard.copy(item) } label: {
                                Text(item.trimmingCharacters(in: .whitespacesAndNewlines))
                                    .lineLimit(1)
                                    .padding(.horizontal, 10)
                                    .frame(maxWidth: .infinity, minHeight: 28, alignment: .leading)
                                    .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 7))
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .help("Copy again")
                        }
                    }
                }
                HStack {
                    Button("Clear") { clipboard.history.removeAll() }
                    Button("Turn Off") { clipboard.isEnabled = false }
                }
            }
        }
    }
}

// MARK: System

struct SystemView: View {
    let system: SystemStore
    let isPreview: Bool

    var body: some View {
        HStack(spacing: 10) {
            gauge("Processor", "cpu", system.cpu, system.cpu.formatted(.percent.precision(.fractionLength(0))))
            gauge(
                "Memory", "memorychip", system.memoryUsed / max(1, system.memoryTotal),
                "\(size(system.memoryUsed)) of \(size(system.memoryTotal))"
            )
            gauge(
                "Storage", "internaldrive", 1 - system.diskFree / max(1, system.diskTotal),
                "\(size(system.diskFree)) free"
            )
            if let battery = system.battery {
                gauge(
                    "Battery", "battery.75percent", battery, battery.formatted(.percent.precision(.fractionLength(0))),
                    warnsWhenFull: false
                )
            }
        }
        .refresh(every: 2, unless: isPreview) { system.sample() }
    }

    private func size(_ bytes: Double) -> String { Int64(bytes).formatted(.byteCount(style: .memory)) }

    private func gauge(
        _ title: String, _ symbol: String, _ value: Double, _ detail: String, warnsWhenFull: Bool = true
    ) -> some View {
        VStack(spacing: 12) {
            ZStack {
                Ring(value: value, color: warnsWhenFull && value > 0.9 ? .red : .green)
                Image(systemName: symbol).font(.title2)
            }
            .frame(width: 80, height: 80)
            Text(title).fontWeight(.semibold)
            Text(detail).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
    }
}

// MARK: Bluetooth

struct DevicesView: View {
    let devices: DevicesStore
    let isPreview: Bool

    var body: some View {
        Group {
            if devices.devices.isEmpty {
                Placeholder(
                    symbol: "headphones",
                    text: devices.hasLoaded ? "No Bluetooth devices are connected." : "Looking for devices…"
                )
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) { ForEach(devices.devices) { device in card(device) } }
                }
            }
        }
        .refresh(every: 30, unless: isPreview) { await devices.refresh() }
    }

    private func card(_ device: BluetoothDevice) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: device.symbolName).font(.title)
            Text(device.name).fontWeight(.semibold).lineLimit(1)
            if device.batteries.isEmpty {
                Text("Battery not reported").font(.caption).foregroundStyle(.secondary)
            }
            ForEach(device.batteries, id: \.part) { battery in
                HStack {
                    if !battery.part.isEmpty { Text(battery.part).frame(width: 36, alignment: .leading) }
                    ProgressBar(
                        value: Double(battery.percent) / 100, color: battery.percent <= 20 ? .red : .green, label: "Battery"
                    )
                    Text("\(battery.percent)%").monospacedDigit()
                }
                .font(.caption)
            }
        }
        .card()
        .frame(width: 180)
    }
}

// MARK: Code reviews

struct ReviewsView: View {
    let reviews: ReviewsStore
    let isPreview: Bool
    @State private var token = ""

    var body: some View {
        if reviews.hasToken {
            list.refresh(every: 300, unless: isPreview) { await reviews.refresh() }
        } else {
            VStack(spacing: 10) {
                Text("See GitHub pull requests that wait for you.").fontWeight(.semibold)
                Text("Make a token on GitHub that can read pull requests. It is kept in your keychain.")
                    .font(.caption).foregroundStyle(.secondary)
                HStack {
                    SecureField("GitHub token", text: $token).textFieldStyle(.roundedBorder).frame(width: 260)
                    Button("Connect") {
                        reviews.setToken(token.trimmingCharacters(in: .whitespacesAndNewlines))
                        token = ""
                    }
                    .disabled(token.isEmpty)
                    if let url = URL(string: "https://github.com/settings/tokens") { Link("Make one", destination: url) }
                }
                if let message = reviews.message { Text(message).font(.caption).foregroundStyle(.red) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var list: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 4) {
                if let message = reviews.message { Text(message).foregroundStyle(.red) }
                section("Waiting for your review", reviews.toReview)
                section("Opened by you", reviews.mine)
                Button("Disconnect GitHub") { reviews.setToken(nil) }.padding(.top, 6)
            }
        }
    }

    @ViewBuilder private func section(_ title: String, _ requests: [PullRequest]) -> some View {
        Text(title).font(.caption).foregroundStyle(.secondary).padding(.top, 4)
        if requests.isEmpty { Text("None") }
        ForEach(requests) { request in
            Button { NSWorkspace.shared.open(request.url) } label: {
                HStack {
                    Text(request.title).lineLimit(1)
                    Spacer()
                    Text("\(request.repository) · \(request.author)").foregroundStyle(.secondary).lineLimit(1)
                }
                .frame(minHeight: 24)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }
}

// MARK: Claude Code

struct AgentsView: View {
    let agents: AgentsStore
    let isPreview: Bool

    var body: some View {
        Group {
            if agents.sessions.isEmpty {
                Placeholder(symbol: "terminal", text: "Claude Code sessions from the last day show up here.")
            } else {
                ScrollView {
                    LazyVStack(spacing: 6) { ForEach(agents.sessions) { session in row(session) } }
                }
            }
        }
        .refresh(every: 5, unless: isPreview) { await agents.refresh() }
    }

    private func row(_ session: AgentSession) -> some View {
        let age = Date().timeIntervalSince(session.updatedAt)
        return HStack(spacing: 10) {
            Circle().fill(age < 30 ? .green : .gray).frame(width: 8, height: 8)
            VStack(alignment: .leading, spacing: 2) {
                Text(session.project).fontWeight(.semibold)
                Text(session.lastMessage).font(.caption).foregroundStyle(.secondary)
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

// MARK: Assistant

struct AssistantView: View {
    @Bindable var assistant: AssistantStore
    let isPreview: Bool

    var body: some View {
        Group {
            if assistant.isAvailable {
                chat
            } else {
                VStack(spacing: 10) {
                    Image(systemName: "sparkles").font(.title2)
                    Text("Ask questions and translate with AI that runs on your Mac.")
                    Text("Install Ollama, download a model, and leave it running.").font(.caption).foregroundStyle(.secondary)
                    HStack {
                        if let url = URL(string: "https://ollama.com") { Link("Get Ollama", destination: url) }
                        Button("Check Again") { Task { await assistant.loadModels() } }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .task { if !isPreview { await assistant.loadModels() } }
    }

    private var chat: some View {
        VStack(spacing: 8) {
            HStack {
                Picker("Mode", selection: $assistant.mode) {
                    ForEach(AssistantStore.Mode.allCases, id: \.self) { Text($0.rawValue) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 170)
                if assistant.mode == .translate {
                    Picker("To", selection: $assistant.language) {
                        ForEach(AssistantStore.languages, id: \.self) { Text($0) }
                    }
                    .frame(width: 150)
                }
                Spacer()
                Picker("Model", selection: $assistant.model) {
                    ForEach(assistant.models, id: \.self) { Text($0) }
                }
                .frame(width: 220)
            }
            HStack {
                TextField(
                    assistant.mode == .ask ? "Ask anything" : "Text to translate", text: $assistant.prompt, axis: .vertical
                )
                .lineLimit(1...3)
                .textFieldStyle(.roundedBorder)
                .onSubmit(send)
                Button("Send", action: send).disabled(assistant.prompt.isEmpty || assistant.isBusy)
            }
            ScrollView {
                Text(assistant.isBusy ? "Thinking…" : assistant.reply)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func send() { Task { await assistant.send() } }
}

// MARK: Teleprompter

struct PrompterView: View {
    @Bindable var model: AppModel
    @State private var startedAt: Date?
    @State private var speed = 30.0

    var body: some View {
        VStack(spacing: 8) {
            if let startedAt {
                TimelineView(.animation(minimumInterval: 1 / 60)) { context in
                    GeometryReader { proxy in
                        Text(model.prompterText)
                            .font(.system(size: 24, weight: .medium))
                            .multilineTextAlignment(.center)
                            .frame(width: proxy.size.width)
                            .fixedSize(horizontal: false, vertical: true)
                            .offset(y: proxy.size.height * 0.4 - context.date.timeIntervalSince(startedAt) * speed)
                    }
                    .clipped()
                }
            } else {
                TextEditor(text: $model.prompterText)
                    .font(.body)
                    .scrollContentBackground(.hidden)
                    .padding(8)
                    .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
                    .overlay {
                        if model.prompterText.isEmpty {
                            Text("Paste your script here").foregroundStyle(.secondary).allowsHitTesting(false)
                        }
                    }
            }
            HStack {
                Button(startedAt == nil ? "Start" : "Stop") { startedAt = startedAt == nil ? Date() : nil }
                    .disabled(model.prompterText.isEmpty)
                Slider(value: $speed, in: 10...90) { Text("Speed") }
                    .frame(width: 220)
                    .disabled(startedAt != nil)
                Spacer()
                Text("Pin the notch to keep it open while you read.").font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: Mirror

struct MirrorView: View {
    @State private var isOn = false
    @State private var isDenied = false

    var body: some View {
        if isOn {
            CameraPreview()
                .aspectRatio(16 / 9, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 14))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay(alignment: .bottomTrailing) { Button("Turn Off") { isOn = false } }
        } else if isDenied {
            Placeholder(
                symbol: "lock", text: "\(AppInfo.name) needs access to your camera.", actionTitle: "Open System Settings"
            ) { openPrivacySettings("Privacy_Camera") }
        } else {
            Placeholder(symbol: "web.camera", text: "Check how you look before a call.", actionTitle: "Turn On Camera") {
                Task {
                    isOn = await AVCaptureDevice.requestAccess(for: .video)
                    isDenied = !isOn
                }
            }
        }
    }
}

/// The camera runs only while this view exists.
private struct CameraPreview: NSViewRepresentable {
    final class Coordinator {
        let session = AVCaptureSession()
        /// Starting and stopping a session blocks, so both stay off the main thread.
        let queue = DispatchQueue(label: "perch.camera")
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSView {
        let session = context.coordinator.session
        if let camera = AVCaptureDevice.default(for: .video), let input = try? AVCaptureDeviceInput(device: camera),
           session.canAddInput(input) {
            session.addInput(input)
        }
        let layer = AVCaptureVideoPreviewLayer(session: session)
        layer.videoGravity = .resizeAspectFill
        layer.connection?.automaticallyAdjustsVideoMirroring = false
        layer.connection?.isVideoMirrored = true
        let view = NSView()
        view.layer = layer
        view.wantsLayer = true
        context.coordinator.queue.async { session.startRunning() }
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {}

    static func dismantleNSView(_ view: NSView, coordinator: Coordinator) {
        let session = coordinator.session
        coordinator.queue.async { session.stopRunning() }
    }
}
