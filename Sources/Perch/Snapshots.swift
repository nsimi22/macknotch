#if DEBUG
import AppKit
// Testable only to build sample values, which the app itself never makes by hand.
@testable import PerchCore
import SwiftUI

/// Draws each screen with sample data into PNG files, so the design can be reviewed without
/// running the app: `swift run Perch --snapshots <folder>`.
@MainActor
enum Snapshots {
    static func write(to folder: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        try scene("closed-playing", in: folder) { _, state in state.isOpen = false }
        try scene("closed-timer", in: folder) { model, state in
            state.isOpen = false
            model.timer.timer.toggle(at: Date())
        }
        func approval(_ model: AppModel) {
            let input = #"{"tool_name":"Bash","cwd":"/Users/me/sample-app","tool_input":{"command":"npm install && npm test"}}"#
            model.approvals.requests = [ApprovalRequest(id: "1", hookInput: Data(input.utf8))].compactMap { $0 }
        }
        try scene("closed-approval", in: folder) { model, state in
            state.isOpen = false
            approval(model)
        }
        try scene("approval", in: folder) { model, _ in
            approval(model)
            model.modules.select(.agents)
        }
        try scene("reviews-connect", in: folder) { model, _ in
            model.reviews.accounts = []
            model.modules.select(.reviews)
        }
        try scene("drop-files", in: folder) { _, state in state.overlay = .drop(hovered: .airDrop) }
        try scene("drop-files-shelf", in: folder) { _, state in state.overlay = .drop(hovered: .shelf) }
        try scene("snap-window", in: folder) { _, state in state.overlay = .snap(hovered: .leftHalf) }
        for (index, module) in NotchModule.allCases.enumerated() {
            try scene(String(format: "module-%02d-%@", index + 1, module.rawValue), in: folder) { model, _ in
                model.modules.select(module)
            }
        }
        let player = LockScreenView(media: try sampleModel().media).padding(20).background(.indigo)
        try render(player, size: CGSize(width: 400, height: 144)).write(to: folder.appendingPathComponent("lock-screen.png"))
        let settings = SettingsView(model: try sampleModel()).background(Color(nsColor: .windowBackgroundColor))
        try render(settings, size: CGSize(width: 420, height: 1500))
            .write(to: folder.appendingPathComponent("settings.png"))
    }

    private static func scene(
        _ name: String, in folder: URL, configure: (AppModel, NotchState) throws -> Void
    ) throws {
        let model = try sampleModel()
        // A 14-inch MacBook Pro.
        let state = NotchState(geometry: NotchGeometry(screen: ScreenMetrics(
            frame: CGRect(x: 0, y: 0, width: 1512, height: 982),
            notchHeight: 32, leftAreaWidth: 663, rightAreaWidth: 664, menuBarHeight: 33
        )))
        state.isOpen = true
        try configure(model, state)
        let scene = ZStack(alignment: .top) {
            LinearGradient(colors: [.indigo, .orange], startPoint: .top, endPoint: .bottom)
            Rectangle().fill(.black.opacity(0.25)).frame(height: 33)
            NotchView(model: model, state: state)
        }
        try render(scene, size: CGSize(width: 780, height: 300)).write(to: folder.appendingPathComponent("\(name).png"))
    }

    private static func sampleModel() throws -> AppModel {
        let model = AppModel(isPreview: true)
        let now = Date()
        model.modules = ModuleSelection()
        model.stripEnabled = true

        let fields = ["playing", "Sample Song", "Sample Artist", "Sample Album", "215000", "83", ""]
        var track = NowPlaying(
            player: .spotify, scriptOutput: fields.joined(separator: "\u{1F}"), capturedAt: now
        )
        track?.artworkURL = try sampleCover()
        model.media.showSample(track)
        model.lyrics.lyrics = Lyrics(lrc: "[00:00.00]A line of sample lyrics")

        func event(_ title: String, inMinutes minutes: Double) -> AgendaEvent {
            let start = now.addingTimeInterval(minutes * 60)
            return AgendaEvent(id: title, title: title, start: start, end: start.addingTimeInterval(1800))
        }
        model.calendar.showSample([
            event("Team standup", inMinutes: -5),
            event("Design review", inMinutes: 40),
            event("Lunch with Sam", inMinutes: 95),
        ], access: .granted)

        model.tasks.access = .granted
        model.tasks.items = [
            TaskItem(id: "1", title: "Send the invoice", due: now.addingTimeInterval(-2 * 86_400)),
            TaskItem(id: "2", title: "Book flights", due: now.addingTimeInterval(86_400)),
            TaskItem(id: "3", title: "Water the plants", due: nil),
        ]
        model.notes.notes = [
            Note(text: "Shopping\nMilk\nBread\nCoffee"), Note(text: "Ideas for the talk"), Note(text: "Gift list"),
        ]
        model.notes.selectedID = model.notes.notes.first?.id
        model.timer.timer = FocusTimer()

        model.weather.place = WeatherPlace(name: "Sample City", latitude: 0, longitude: 0)
        let codes = [2, 2, 3, 61, 61, 3, 1, 0, 0]
        var hours: [WeatherReport.Hour] = []
        for (index, code) in codes.enumerated() {
            let offset = Double(index)
            hours.append(WeatherReport.Hour(
                date: now.addingTimeInterval(offset * 3600), temperature: 18 - offset / 2, code: code,
                isDay: index < 5
            ))
        }
        var days: [WeatherReport.Day] = []
        for index in 0..<6 {
            let offset = Double(index)
            days.append(WeatherReport.Day(
                date: now.addingTimeInterval(offset * 86_400), high: 20 - offset, low: 11, code: 2
            ))
        }
        model.weather.report = WeatherReport(
            temperature: 18, feelsLike: 17, humidity: 62, wind: 11, code: 2, isDay: true,
            hours: hours, days: days, timeZone: .current
        )

        var health = HealthLog(day: dayKey(for: now))
        (0..<3).forEach { _ in health.addBreak() }
        health.addWater(5)
        health.addMindful(minutes: 2)
        model.health.log = health

        model.usage.isEnabled = true
        var usage = UsageLog(day: dayKey(for: now))
        for (app, minutes) in [("Safari", 96.0), ("Xcode", 74), ("Messages", 31), ("Music", 12)] {
            usage.add(minutes * 60, to: app)
        }
        model.usage.log = usage

        model.shelf.removeAll()
        model.shelf.add(try sampleFiles())
        model.clipboard.isEnabled = true
        model.clipboard.history = ClipboardHistory()
        ["https://example.com/report", "Meet at 6 by the station", "Order 1234"].forEach { model.clipboard.history.add($0) }

        model.system.cpu = 0.34
        model.system.memoryUsed = 11.2e9
        model.system.memoryTotal = 17.2e9
        model.system.diskFree = 212e9
        model.system.diskTotal = 494e9
        model.system.battery = 0.81
        model.devices.devices = [
            BluetoothDevice(name: "AirPods Pro", kind: "Headphones", batteries: [
                .init(part: "Left", percent: 90), .init(part: "Right", percent: 85), .init(part: "Case", percent: 18),
            ]),
            BluetoothDevice(name: "Magic Mouse", kind: "Mouse", batteries: [.init(part: "", percent: 64)]),
        ]

        model.reviews.accounts = [ReviewService.github, .gitlab, .jira].compactMap {
            ReviewAccount(service: $0, host: "sample.example.com", email: "you@example.com")
        }
        func request(_ title: String, _ place: String, _ author: String) -> PullRequest {
            PullRequest(title: title, repository: place, author: author, url: URL(fileURLWithPath: "/\(title)"))
        }
        model.reviews.toReview = [
            request("Speed up the search page", "sample/app", "sam"), request("Add dark icons", "sample/site", "alex"),
        ]
        model.reviews.mine = [request("Fix the login button", "sample/app", "you")]
        model.reviews.issues = [request("Search is slow on old phones", "APP-12", "In Progress")]
        model.notifications.isEnabled = true
        model.notifications.access = .granted
        model.notifications.items = [
            DeliveredNotification(id: 2, app: "com.apple.MobileSMS", title: "Sam", text: "Lunch at 12?", date: now),
            DeliveredNotification(
                id: 1, app: "com.apple.mail", title: "Travel desk", text: "Your trip on Friday is booked", date: now
            ),
        ]
        model.health.phone = PhoneHealth(text: "Steps: 8,234\nSleep: 7 h 10 min")
        let log = #"{"type":"assistant","cwd":"/Users/me/sample-app","message":{"content":"All tests pass now."}}"#
        model.agents.sessions = [0.0, 1500].compactMap {
            AgentSession(id: "\($0)", log: log, updatedAt: now.addingTimeInterval(-$0))
        }
        model.approvals.isInstalled = true
        model.approvals.requests = []
        model.assistant.provider = .claude
        model.assistant.models = ClaudeCode.models
        model.assistant.isAvailable = true
        model.assistant.messages = [
            ChatMessage(role: .user, text: "What is a good name for a bird app?"),
            ChatMessage(role: .assistant, text: "Perch works well: it is short, and easy to remember."),
        ]
        model.prompterText = "Hello, and welcome. Today I want to show you something new."
        model.launcher.apps = ["Safari", "Calendar", "Music"].map { name in
            URL(fileURLWithPath: name == "Safari" ? "/Applications/Safari.app" : "/System/Applications/\(name).app")
        }
        return model
    }

    private static func sampleCover() throws -> URL {
        let art = ZStack {
            LinearGradient(colors: [.pink, .purple, .blue], startPoint: .topLeading, endPoint: .bottomTrailing)
            Circle().fill(.white.opacity(0.25)).frame(width: 90).offset(x: 40, y: 40)
        }
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("perch-sample-cover.png")
        if !FileManager.default.fileExists(atPath: file.path) {
            try render(art, size: CGSize(width: 150, height: 150)).write(to: file)
        }
        return file
    }

    private static func sampleFiles() throws -> [URL] {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("perch-samples")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return try ["Invoice March.pdf", "Holiday photo.png", "Notes.txt"].map { name in
            let file = folder.appendingPathComponent(name)
            try Data().write(to: file)
            return file
        }
    }

    private static func render(_ view: some View, size: CGSize) throws -> Data {
        let host = NSHostingView(rootView: view.frame(width: size.width, height: size.height))
        host.frame = CGRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        // Gives SwiftUI time to lay out and load images.
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        guard let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(size.width) * 2, pixelsHigh: Int(size.height) * 2,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ) else { throw CocoaError(.fileWriteUnknown) }
        bitmap.size = size
        host.cacheDisplay(in: host.bounds, to: bitmap)
        guard let png = bitmap.representation(using: .png, properties: [:]) else {
            throw CocoaError(.fileWriteUnknown)
        }
        return png
    }
}
#endif
