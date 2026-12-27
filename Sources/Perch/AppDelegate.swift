import AppKit
import PerchCore
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    // Made on launch, not with the delegate, so that drawing sample pictures loads nothing.
    private lazy var model = AppModel()
    private var notches: NotchManager?
    private var snapper: WindowSnapper?
    private var shortcut: Shortcut?
    private var lockScreen: LockScreenPlayer?
    private var statusItem: NSStatusItem?
    private var settingsWindow: NSWindow?
    private var moduleWindows: [NotchModule: NSWindow] = [:]

    func applicationDidFinishLaunching(_ notification: Notification) {
        model.openSettings = { [weak self] in self?.showSettings() }
        model.openWindow = { [weak self] in self?.showWindow(for: $0) }
        // Writing to a tool that has already quit must not end the app.
        signal(SIGPIPE, SIG_IGN)
        model.start()
        lockScreen = LockScreenPlayer(model: model)

        let notches = NotchManager(model: model)
        self.notches = notches
        model.displaysChanged = { [weak notches] in notches?.update() }
        snapper = WindowSnapper(model: model, notches: notches)

        let shortcut = Shortcut { [weak notches] in notches?.current?.toggle() }
        shortcut.setEnabled(model.shortcutEnabled)
        self.shortcut = shortcut
        model.shortcutChanged = { [weak self] in
            guard let self else { return }
            self.shortcut?.setEnabled(self.model.shortcutEnabled)
        }
        installMenus()
    }

    func applicationWillTerminate(_ notification: Notification) {
        model.usage.flush()
    }

    private func installMenus() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(
            systemSymbolName: "rectangle.topthird.inset.filled", accessibilityDescription: AppInfo.name
        )
        let menu = NSMenu()
        let settings = NSMenuItem(title: localized("Settings…"), action: #selector(showSettings), keyEquivalent: ",")
        settings.target = self
        menu.addItem(settings)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(
            title: localized("Quit %@", AppInfo.name), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"
        ))
        item.menu = menu
        statusItem = item

        // Never visible, but without an Edit menu Copy and Paste do nothing in text fields.
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: localized("Undo"), action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: localized("Cut"), action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: localized("Copy"), action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: localized("Paste"), action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: localized("Select All"), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        edit.addItem(withTitle: localized("Close Window"), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        let main = NSMenu()
        main.addItem(NSMenuItem())
        let holder = NSMenuItem()
        holder.submenu = edit
        main.addItem(holder)
        NSApp.mainMenu = main
    }

    @objc private func showSettings() {
        let window = settingsWindow ?? makeWindow(localized("%@ Settings", AppInfo.name), SettingsView(model: model))
        settingsWindow = window
        bringForward(window)
    }

    private func showWindow(for module: NotchModule) {
        let window = moduleWindows[module] ?? makeWindow(
            module.title,
            ModuleContent(module: module, model: model)
                .padding(16)
                .frame(minWidth: 480, minHeight: 260)
                .background(.black)
                .environment(\.colorScheme, .dark)
        )
        window.styleMask.insert(.resizable)
        window.delegate = self
        moduleWindows[module] = window
        bringForward(window)
    }

    /// Lets go of the module, so that its camera and timers stop.
    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow,
              let module = moduleWindows.first(where: { $0.value === window })?.key else { return }
        moduleWindows[module] = nil
        window.contentViewController = nil
    }

    private func makeWindow(_ title: String, _ content: some View) -> NSWindow {
        let window = NSWindow(contentViewController: NSHostingController(rootView: content))
        window.title = title
        window.styleMask = [.titled, .closable, .miniaturizable]
        window.isReleasedWhenClosed = false
        window.center()
        return window
    }

    private func bringForward(_ window: NSWindow) {
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }
}
