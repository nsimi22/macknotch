import AppKit

@main
@MainActor
enum PerchMain {
    // NSApplication holds its delegate weakly, so it needs an owner.
    private static let delegate = AppDelegate()

    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.delegate = delegate
        app.run()
    }
}
