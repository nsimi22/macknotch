import AppKit
import Observation
import PerchCore

@MainActor
@Observable
final class NotesStore {
    var notes: [Note] {
        didSet { Saved.save(notes, "notes") }
    }
    var selectedID: UUID?

    init() {
        notes = Saved.load([Note].self, "notes") ?? []
        selectedID = notes.first?.id
    }

    func add() {
        let note = Note()
        notes.insert(note, at: 0)
        selectedID = note.id
    }

    func delete(_ note: Note) {
        notes.removeAll { $0.id == note.id }
        if selectedID == note.id { selectedID = notes.first?.id }
    }

    var selectedText: String {
        get { notes.first { $0.id == selectedID }?.text ?? "" }
        set {
            if let index = notes.firstIndex(where: { $0.id == selectedID }) { notes[index].text = newValue }
        }
    }
}

@MainActor
@Observable
final class TimerStore {
    var timer: FocusTimer {
        didSet { Saved.save(timer, "focusTimer") }
    }

    init() {
        timer = Saved.load(FocusTimer.self, "focusTimer") ?? FocusTimer()
    }
}

@MainActor
@Observable
final class HealthStore {
    var log: HealthLog {
        didSet { Saved.save(log, "healthLog") }
    }
    var remindsToMove: Bool {
        didSet { UserDefaults.standard.set(remindsToMove, forKey: "remindsToMove"); lastMove = Date() }
    }
    var remindsToRestEyes: Bool {
        didSet { UserDefaults.standard.set(remindsToRestEyes, forKey: "remindsToRestEyes"); lastEyeBreak = Date() }
    }

    /// What an iPhone shortcut saved to a file the user chose.
    var phone: PhoneHealth?
    var phoneFile: String? {
        didSet { UserDefaults.standard.set(phoneFile, forKey: "phoneHealthFile") }
    }

    static let moveInterval: TimeInterval = 60 * 60
    static let eyeInterval: TimeInterval = 20 * 60

    @ObservationIgnored private var lastMove = Date()
    @ObservationIgnored private var lastEyeBreak = Date()
    @ObservationIgnored private var lastTick = Date()

    init() {
        log = Saved.load(HealthLog.self, "healthLog") ?? HealthLog(day: dayKey(for: Date()))
        remindsToMove = UserDefaults.standard.bool(forKey: "remindsToMove")
        remindsToRestEyes = UserDefaults.standard.bool(forKey: "remindsToRestEyes")
        phoneFile = UserDefaults.standard.string(forKey: "phoneHealthFile")
    }

    func refreshPhone() async {
        guard let phoneFile else { return }
        // Off the main thread, because iCloud may have to download the file first.
        let text = await Task.detached { try? String(contentsOfFile: phoneFile, encoding: .utf8) }.value
        phone = text.map { PhoneHealth(text: $0) }
    }

    func choosePhoneFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.plainText]
        panel.message = localized("Choose the text file that your iPhone shortcut saves to iCloud Drive.")
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let file = panel.url else { return }
        phoneFile = file.path
        Task { await refreshPhone() }
    }

    enum Reminder {
        case move
        case restEyes
    }

    /// Returns a reminder that has come due.
    func tick(_ now: Date) -> Reminder? {
        let today = dayKey(for: now)
        if log.day != today { log.startDay(today) }
        // This runs every second, so a gap means that the Mac was asleep.
        if now.timeIntervalSince(lastTick) > 60 { rested() }
        lastTick = now
        if remindsToRestEyes, now.timeIntervalSince(lastEyeBreak) >= Self.eyeInterval {
            lastEyeBreak = now
            return .restEyes
        }
        if remindsToMove, now.timeIntervalSince(lastMove) >= Self.moveInterval {
            lastMove = now
            return .move
        }
        return nil
    }

    /// Time away from the Mac counts as a break.
    func rested() {
        lastMove = Date()
        lastEyeBreak = Date()
    }

    func tookBreak() {
        lastMove = Date()
        log.addBreak()
    }
}

/// Counts time in the frontmost app. Off until the user turns it on, and never leaves the Mac.
@MainActor
@Observable
final class UsageStore {
    var log: UsageLog
    var isEnabled: Bool {
        didSet {
            UserDefaults.standard.set(isEnabled, forKey: "tracksUsage")
            isEnabled ? resume() : pause()
        }
    }

    @ObservationIgnored private var current: (app: String, since: Date)?

    init() {
        log = Saved.load(UsageLog.self, "usageLog") ?? UsageLog(day: dayKey(for: Date()))
        isEnabled = UserDefaults.standard.bool(forKey: "tracksUsage")
    }

    func start() {
        let center = NSWorkspace.shared.notificationCenter
        func observe(_ center: NotificationCenter, _ name: Notification.Name, _ action: @escaping @MainActor (UsageStore) -> Void) {
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    if let self { action(self) }
                }
            }
        }
        observe(center, NSWorkspace.didActivateApplicationNotification) { store in
            guard store.isEnabled else { return }
            store.resume()
            store.log.countSwitch()
        }
        observe(center, NSWorkspace.screensDidSleepNotification) { $0.pause() }
        observe(center, NSWorkspace.screensDidWakeNotification) { $0.resume() }
        observe(DistributedNotificationCenter.default(), .init("com.apple.screenIsLocked")) { $0.pause() }
        observe(DistributedNotificationCenter.default(), .init("com.apple.screenIsUnlocked")) { $0.resume() }
        resume()
    }

    /// Adds the time since the last call to the app in front.
    func flush() {
        guard let running = current else { return }
        let now = Date()
        log.startDay(dayKey(for: now))
        log.add(now.timeIntervalSince(running.since), to: running.app)
        current = (running.app, now)
        Saved.save(log, "usageLog")
    }

    private func pause() {
        flush()
        current = nil
    }

    private func resume() {
        flush()
        guard isEnabled else { return }
        current = NSWorkspace.shared.frontmostApplication?.localizedName.map { ($0, Date()) }
    }
}

/// Remembers copied text while it is turned on. Nothing is written to disk.
@MainActor
@Observable
final class ClipboardStore {
    var history = ClipboardHistory()
    var isEnabled: Bool {
        didSet {
            UserDefaults.standard.set(isEnabled, forKey: "keepsClipboard")
            lastChange = NSPasteboard.general.changeCount
            if !isEnabled { history.removeAll() }
        }
    }

    @ObservationIgnored private var lastChange = NSPasteboard.general.changeCount

    init() {
        isEnabled = UserDefaults.standard.bool(forKey: "keepsClipboard")
    }

    func check() {
        let pasteboard = NSPasteboard.general
        guard isEnabled, pasteboard.changeCount != lastChange else { return }
        lastChange = pasteboard.changeCount
        let types = Set((pasteboard.types ?? []).map(\.rawValue))
        guard types.isDisjoint(with: ClipboardHistory.privateTypes),
              let text = pasteboard.string(forType: .string) else { return }
        history.add(text)
    }

    func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}

/// Apps pinned to the dashboard.
@MainActor
@Observable
final class LauncherStore {
    static let limit = 8

    var apps: [URL] {
        didSet { UserDefaults.standard.set(apps.map(\.path), forKey: "launcherApps") }
    }

    init() {
        apps = (UserDefaults.standard.stringArray(forKey: "launcherApps") ?? []).map { URL(fileURLWithPath: $0) }
    }

    func choose() {
        let panel = NSOpenPanel()
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = true
        panel.prompt = localized("Add")
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK else { return }
        apps = Array((apps + panel.urls.filter { !apps.contains($0) }).prefix(Self.limit))
    }

    func open(_ app: URL) {
        NSWorkspace.shared.openApplication(at: app, configuration: .init())
    }
}
