import AppKit

@main
@MainActor
enum PerchMain {
    // NSApplication holds its delegate weakly, so it needs an owner.
    private static let delegate = AppDelegate()

    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        #if DEBUG
        let arguments = CommandLine.arguments
        if let flag = arguments.firstIndex(of: "--snapshots"), arguments.indices.contains(flag + 1) {
            do {
                try Snapshots.write(to: URL(fileURLWithPath: arguments[flag + 1]))
                exit(0)
            } catch {
                print("Could not write snapshots: \(error)")
                exit(1)
            }
        }
        #endif
        app.delegate = delegate
        app.run()
    }
}
