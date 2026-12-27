#if DEBUG
import AppKit
import PerchCore
import SwiftUI

/// Draws each screen with sample data into PNG files, so the design can be reviewed without
/// running the app: `swift run Perch --snapshots <folder>`.
@MainActor
enum Snapshots {
    static func write(to folder: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        try write("1-closed-playing", to: folder) { $0.isOpen = false }
        try write("2-media", to: folder) { $0.modules.select(.media) }
        try write("3-calendar", to: folder) { $0.modules.select(.calendar) }
        try write("4-shelf", to: folder) { model in
            model.modules.select(.shelf)
            model.shelf.add(try sampleFiles())
        }
        try write("5-shelf-empty", to: folder) { $0.modules.select(.shelf) }
        try write("6-calendar-not-connected", to: folder) { model in
            model.modules.select(.calendar)
            model.calendar.showSample([], access: .notAsked)
        }
        try write("8-media-no-cover", to: folder) { model in
            model.modules.select(.media)
            var track = model.media.nowPlaying
            track?.artworkURL = nil
            model.media.showSample(track)
        }
        try render(SettingsView(model: try sampleModel()), size: CGSize(width: 380, height: 340))
            .write(to: folder.appendingPathComponent("7-settings.png"))
    }

    private static func write(
        _ name: String, to folder: URL, configure: (AppModel) throws -> Void
    ) throws {
        let model = try sampleModel()
        try configure(model)
        let scene = ZStack(alignment: .top) {
            LinearGradient(colors: [.indigo, .orange], startPoint: .top, endPoint: .bottom)
            Rectangle().fill(.black.opacity(0.25)).frame(height: model.geometry.screen.menuBarHeight)
            NotchView(model: model)
        }
        try render(scene, size: CGSize(width: 760, height: 260))
            .write(to: folder.appendingPathComponent("\(name).png"))
    }

    /// A 14-inch MacBook Pro with a track playing and a few events.
    private static func sampleModel() throws -> AppModel {
        let model = AppModel()
        model.modules = ModuleSelection()
        model.stripEnabled = true
        model.shelf.removeAll()
        model.isOpen = true
        model.geometry = NotchGeometry(screen: ScreenMetrics(
            frame: CGRect(x: 0, y: 0, width: 1512, height: 982),
            notchHeight: 32, leftAreaWidth: 663, rightAreaWidth: 664, menuBarHeight: 33
        ))
        let now = Date()
        let fields = ["playing", "Sample Song", "Sample Artist", "Sample Album", "215000", "83", ""]
        var track = NowPlaying(
            player: .spotify, scriptOutput: fields.joined(separator: "\u{1F}"), capturedAt: now
        )
        track?.artworkURL = try sampleCover()
        model.media.showSample(track)
        func event(_ title: String, inMinutes minutes: Double) -> AgendaEvent {
            let start = now.addingTimeInterval(minutes * 60)
            return AgendaEvent(id: title, title: title, start: start, end: start.addingTimeInterval(1800))
        }
        model.calendar.showSample([
            event("Team standup", inMinutes: -5),
            event("Design review", inMinutes: 40),
            event("Lunch with Sam", inMinutes: 95),
        ], access: .granted)
        return model
    }

    private static func sampleCover() throws -> URL {
        let art = ZStack {
            LinearGradient(colors: [.pink, .purple, .blue], startPoint: .topLeading, endPoint: .bottomTrailing)
            Circle().fill(.white.opacity(0.25)).frame(width: 90).offset(x: 40, y: 40)
        }
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("perch-sample-cover.png")
        try render(art, size: CGSize(width: 150, height: 150)).write(to: file)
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
        // Gives SwiftUI time to lay out and load icons.
        RunLoop.main.run(until: Date().addingTimeInterval(0.6))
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
