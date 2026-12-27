import AppKit
import PerchCore
import SwiftUI

/// Small Codable values kept in the app's preferences.
enum Saved {
    static func load<T: Decodable>(_ type: T.Type, _ key: String) -> T? {
        UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(type, from: $0) }
    }

    static func save(_ value: some Encodable, _ key: String) {
        if let data = try? JSONEncoder().encode(value) { UserDefaults.standard.set(data, forKey: key) }
    }
}

/// `~/Library/Application Support/Perch`, readable by this user only.
let supportFolder: URL = {
    let folder = URL.applicationSupportDirectory.appendingPathComponent(AppInfo.name)
    try? FileManager.default.createDirectory(
        at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]
    )
    return folder
}()

/// Whether macOS lets Perch read something.
enum Access {
    case notAsked
    case denied
    case granted
}

struct ToolResult: Sendable {
    var output = Data()
    var errorText = ""
    var succeeded = false
}

/// Collects what a pipe delivers, so a slow or stuck writer never holds up the reader.
private final class PipeReader: @unchecked Sendable {
    private let lock = NSLock()
    private var collected = Data()
    private let finished = DispatchSemaphore(value: 0)

    init(_ pipe: Pipe) {
        DispatchQueue.global(qos: .userInitiated).async {
            while case let data = pipe.fileHandleForReading.availableData, !data.isEmpty {
                self.lock.withLock { self.collected.append(data) }
            }
            self.finished.signal()
        }
    }

    /// Waits for the end, but not for long: a background process can keep a pipe open forever.
    func data() -> Data {
        _ = finished.wait(timeout: .now() + 2)
        return lock.withLock { collected }
    }
}

/// Runs a command-line tool off the main thread. `path` replaces the PATH it sees.
func runTool(
    _ tool: String, _ arguments: [String], input: String? = nil, folder: URL? = nil, path: String? = nil,
    timeout: TimeInterval? = nil
) async -> ToolResult {
    await withCheckedContinuation { continuation in
        DispatchQueue.global(qos: .userInitiated).async {
            let process = Process()
            let output = Pipe()
            let errors = Pipe()
            process.executableURL = URL(fileURLWithPath: tool)
            process.currentDirectoryURL = folder
            if let path {
                process.environment = ProcessInfo.processInfo.environment.merging(["PATH": path]) { $1 }
            }
            let inputPipe = input.map { _ in Pipe() }
            // Without this a tool that reads input would wait forever.
            process.standardInput = inputPipe ?? FileHandle.nullDevice
            process.arguments = arguments
            process.standardOutput = output
            process.standardError = errors
            let exited = DispatchSemaphore(value: 0)
            process.terminationHandler = { _ in exited.signal() }
            do {
                try process.run()
            } catch {
                continuation.resume(returning: ToolResult(errorText: error.localizedDescription))
                return
            }
            // Read from both at once: a tool blocks once either pipe is full.
            let outputReader = PipeReader(output)
            let errorReader = PipeReader(errors)
            if let input, let inputPipe {
                DispatchQueue.global(qos: .userInitiated).async {
                    try? inputPipe.fileHandleForWriting.write(contentsOf: Data(input.utf8))
                    try? inputPipe.fileHandleForWriting.close()
                }
            }
            var hasExited = true
            if let timeout, exited.wait(timeout: .now() + timeout) == .timedOut {
                process.terminate()
                // Interactive shells ignore a polite request.
                if exited.wait(timeout: .now() + 1) == .timedOut {
                    kill(process.processIdentifier, SIGKILL)
                    hasExited = exited.wait(timeout: .now() + 1) == .success
                }
            } else if timeout == nil {
                exited.wait()
            }
            continuation.resume(returning: ToolResult(
                output: outputReader.data(), errorText: String(decoding: errorReader.data(), as: UTF8.self),
                succeeded: hasExited && process.terminationStatus == 0
            ))
        }
    }
}

/// Runs AppleScript in a separate process, so a slow app cannot freeze the notch.
func runAppleScript(_ source: String) async -> ToolResult {
    await runTool("/usr/bin/osascript", ["-e", source])
}

struct HTTPError: LocalizedError {
    var status: Int
    var errorDescription: String? { localized("The server answered with error %@.", "\(status)") }
}

func fetch(_ request: URLRequest) async throws -> Data {
    let (data, response) = try await URLSession.shared.data(for: request)
    if let status = (response as? HTTPURLResponse)?.statusCode, !(200..<300).contains(status) {
        throw HTTPError(status: status)
    }
    return data
}

func openPrivacySettings(_ pane: String) {
    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)") {
        NSWorkspace.shared.open(url)
    }
}

extension View {
    /// Runs an action now and again on a schedule for as long as the view is on screen.
    func refresh(every seconds: Double, unless isPreview: Bool, _ action: @escaping @MainActor () async -> Void) -> some View {
        task {
            guard !isPreview else { return }
            while !Task.isCancelled {
                await action()
                try? await Task.sleep(for: .seconds(seconds))
            }
        }
    }

    func card() -> some View {
        padding(10)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
    }
}

/// Centered message for a module with nothing to show, with an optional button.
struct Placeholder: View {
    let symbol: String
    let text: LocalizedStringKey
    var actionTitle: LocalizedStringKey?
    var action: () -> Void = {}

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: symbol).font(.title2)
            Text(text).multilineTextAlignment(.center)
            if let actionTitle {
                Button(actionTitle, action: action)
            }
        }
        .foregroundStyle(.white.opacity(0.7))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// The system progress bar turns grey in windows that are not active, and the notch never is.
struct ProgressBar: View {
    let value: Double
    var color: Color = .white
    var label: LocalizedStringKey = "Progress"

    var body: some View {
        GeometryReader { proxy in
            Capsule().fill(.white.opacity(0.2))
            Capsule().fill(color).frame(width: proxy.size.width * min(1, max(0, value)))
        }
        .frame(height: 5)
        .accessibilityElement()
        .accessibilityLabel(label)
        .accessibilityValue(value.formatted(.percent.precision(.fractionLength(0))))
    }
}

struct Ring: View {
    let value: Double
    let color: Color

    var body: some View {
        ZStack {
            Circle().stroke(color.opacity(0.25), lineWidth: 7)
            Circle()
                .trim(from: 0, to: min(1, max(0, value)))
                .stroke(color, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .accessibilityHidden(true)
    }
}
