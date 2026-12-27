import AppKit
import Observation
import PerchCore

/// Everything the notch, the module windows, and the settings show.
@MainActor
@Observable
final class AppModel {
    let media = MediaController()
    let lyrics = LyricsStore()
    let calendar = CalendarStore()
    let tasks = TasksStore()
    let notes = NotesStore()
    let timer = TimerStore()
    let weather = WeatherStore()
    let health = HealthStore()
    let usage = UsageStore()
    let shelf = ShelfStore()
    let clipboard = ClipboardStore()
    let system = SystemStore()
    let devices = DevicesStore()
    let reviews = ReviewsStore()
    let agents = AgentsStore()
    let approvals = ApprovalsStore()
    let notifications = NotificationsStore()
    let updates = UpdatesStore()
    let assistant = AssistantStore()
    let launcher = LauncherStore()
    let toggles = QuickToggles()

    /// True while drawing sample pictures, when nothing should load real data.
    let isPreview: Bool

    /// Turned-off modules are saved, rather than turned-on ones, so new modules show up.
    var modules: ModuleSelection {
        didSet {
            guard modules.enabled != oldValue.enabled else { return }
            if let index = profiles.firstIndex(where: { $0.id == activeProfile }) {
                if profiles[index].modules != modules.enabled { profiles[index].modules = modules.enabled }
                return
            }
            let off = NotchModule.allCases.filter { !modules.enabled.contains($0) }
            UserDefaults.standard.set(off.map(\.rawValue), forKey: "disabledModules")
        }
    }
    var profiles: [ModuleProfile] { didSet { Saved.save(profiles, "profiles") } }
    /// Nil is the standard set of modules.
    private(set) var activeProfile: UUID?
    var stripEnabled: Bool { didSet { save(stripEnabled, "showsStrip") } }
    var usesAllDisplays: Bool { didSet { save(usesAllDisplays, "usesAllDisplays"); displaysChanged() } }
    var shortcutEnabled: Bool { didSet { save(shortcutEnabled, "shortcutEnabled"); shortcutChanged() } }
    var snapsWindows: Bool { didSet { save(snapsWindows, "snapsWindows") } }
    var showsLockScreen: Bool { didSet { save(showsLockScreen, "showsLockScreen") } }
    var handlesMediaKeys: Bool {
        didSet {
            save(handlesMediaKeys, "handlesMediaKeys")
            mediaKeys.setEnabled(handlesMediaKeys)
        }
    }
    var prompterText: String { didSet { UserDefaults.standard.set(prompterText, forKey: "prompterText") } }

    /// The time the closed notch goes by. Moves every second during a timer, else every 15.
    private(set) var now = Date()
    private(set) var notice: LiveActivity?

    @ObservationIgnored var openSettings: () -> Void = {}
    @ObservationIgnored var openWindow: (NotchModule) -> Void = { _ in }
    @ObservationIgnored var displaysChanged: () -> Void = {}
    @ObservationIgnored var shortcutChanged: () -> Void = {}

    @ObservationIgnored private var clock: Timer?
    @ObservationIgnored private var volume: VolumeMonitor?
    @ObservationIgnored private var noticeTask: Task<Void, Never>?
    @ObservationIgnored private var lastUsageFlush = Date()
    @ObservationIgnored private let mediaKeys = MediaKeys()
    @ObservationIgnored private var dueProfile: UUID?
    @ObservationIgnored private var ticks = 0

    init(isPreview: Bool = false) {
        self.isPreview = isPreview
        let defaults = UserDefaults.standard
        func flag(_ key: String, default value: Bool) -> Bool { defaults.object(forKey: key) as? Bool ?? value }
        let profiles = Saved.load([ModuleProfile].self, "profiles") ?? []
        let active = defaults.string(forKey: "activeProfile").flatMap { id in profiles.first { $0.id.uuidString == id } }
        self.profiles = profiles
        activeProfile = active?.id
        // So that a profile whose hours ended while Perch was closed is switched off.
        dueProfile = active?.isScheduled == true ? active?.id : nil
        modules = ModuleSelection(enabled: active?.modules ?? Self.standardModules)
        showsLockScreen = flag("showsLockScreen", default: false)
        handlesMediaKeys = flag("handlesMediaKeys", default: false)
        stripEnabled = flag("showsStrip", default: true)
        usesAllDisplays = flag("usesAllDisplays", default: false)
        shortcutEnabled = flag("shortcutEnabled", default: true)
        snapsWindows = flag("snapsWindows", default: false)
        prompterText = defaults.string(forKey: "prompterText") ?? ""
    }

    private func save(_ value: Bool, _ key: String) {
        UserDefaults.standard.set(value, forKey: key)
    }

    private static var standardModules: Set<NotchModule> {
        let off = UserDefaults.standard.stringArray(forKey: "disabledModules") ?? []
        return Set(NotchModule.allCases).subtracting(off.compactMap(NotchModule.init(rawValue:)))
    }

    func activateProfile(_ id: UUID?) {
        let profile = profiles.first { $0.id == id }
        activeProfile = profile?.id
        UserDefaults.standard.set(activeProfile?.uuidString, forKey: "activeProfile")
        modules.replace(enabled: profile?.modules ?? Self.standardModules)
    }

    func addProfile() {
        let profile = ModuleProfile(name: localized("Profile %@", "\(profiles.count + 1)"), modules: modules.enabled)
        profiles.append(profile)
        activateProfile(profile.id)
    }

    func deleteActiveProfile() {
        let id = activeProfile
        activateProfile(nil)
        if dueProfile == id { dueProfile = nil }
        profiles.removeAll { $0.id == id }
    }

    func start() {
        approvals.start()
        notifications.onNew = { [weak self] in
            self?.showNotice(symbol: "bell.badge.fill", text: NotificationsStore.appName($0), seconds: 4)
        }
        media.start()
        calendar.start()
        tasks.start()
        usage.start()
        volume = VolumeMonitor { [weak self] level, isMuted in
            self?.showNotice(
                symbol: isMuted || level == 0 ? "speaker.slash.fill" : "speaker.wave.2.fill",
                text: isMuted ? localized("Muted") : level.formatted(.percent.precision(.fractionLength(0)))
            )
        }
        DistributedNotificationCenter.default().addObserver(
            forName: .init("com.apple.screenIsUnlocked"), object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.health.rested() }
        }
        mediaKeys.volume = volume
        mediaKeys.onBrightness = { [weak self] level in
            self?.showNotice(symbol: "sun.max.fill", text: level.formatted(.percent.precision(.fractionLength(0))))
        }
        let clock = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        clock.tolerance = 0.2
        RunLoop.main.add(clock, forMode: .common)
        self.clock = clock
    }

    /// What the closed notch shows at its sides, if anything.
    var activity: LiveActivity? {
        guard stripEnabled else { return nil }
        return LiveActivity.current(
            approval: modules.enabled.contains(.agents) ? approvals.requests.first : nil,
            notice: notice,
            timer: modules.enabled.contains(.timer) ? timer.timer : nil,
            events: modules.enabled.contains(.calendar) ? calendar.events : [],
            media: modules.enabled.contains(.media) ? media.nowPlaying : nil,
            now: now
        )
    }

    /// Updates what may have changed while the notch was closed.
    func notchWillOpen() {
        media.refresh()
        calendar.refresh()
        tasks.refresh()
        shelf.removeMissing()
        now = Date()
        if !approvals.requests.isEmpty { modules.select(.agents) }
    }

    func showNotice(symbol: String, text: String, seconds: Double = 2) {
        notice = .notice(symbol: symbol, text: text)
        noticeTask?.cancel()
        noticeTask = Task {
            try? await Task.sleep(for: .seconds(seconds))
            if !Task.isCancelled { notice = nil }
        }
    }

    private func tick() {
        let date = Date()
        ticks += 1
        clipboard.check()
        approvals.check()
        // Starts once the user has given permission.
        if handlesMediaKeys { mediaKeys.setEnabled(true) }
        if ticks % 3 == 0 { Task { await notifications.check() } }
        if ticks % 60 == 1 {
            Task { await updates.checkIfDue(date) }
            let due = profiles.first { $0.isDue(at: Calendar.current.component(.hour, from: date)) }?.id
            if due != dueProfile {
                dueProfile = due
                activateProfile(due)
            }
        }
        if timer.timer.isRunning || date.timeIntervalSince(now) >= 15 { now = date }
        if timer.timer.isRunning, timer.timer.remaining(at: date) <= 0,
           let finished = timer.timer.finishIfDue(at: date) {
            NSSound(named: "Glass")?.play()
            showNotice(symbol: "bell.fill", text: finished == .work ? localized("Break") : localized("Focus"), seconds: 8)
        }
        switch health.tick(date) {
        case .move: showNotice(symbol: "figure.walk", text: localized("Move"), seconds: 10)
        case .restEyes: EyeBreak.show()
        case nil: break
        }
        if date.timeIntervalSince(lastUsageFlush) >= 60 {
            lastUsageFlush = date
            usage.flush()
        }
    }
}

/// The state of the notch on one screen.
@MainActor
@Observable
final class NotchState {
    /// Tiles shown in place of a module while something is dragged over the notch.
    enum Overlay: Equatable {
        case drop(hovered: DropAction?)
        case snap(hovered: SnapLayout?)
    }

    var geometry: NotchGeometry
    var isOpen = false
    var isPinned = false
    var overlay: Overlay?

    init(geometry: NotchGeometry) {
        self.geometry = geometry
    }

    static let tilePadding: CGFloat = 16

    /// Where the tiles are on screen while the notch is open.
    func tiles(count: Int) -> TileRow {
        var bounds = geometry.windowFrame(for: geometry.openSize)
        bounds.size.height -= geometry.notchSize.height
        return TileRow(count: count, bounds: bounds.insetBy(dx: Self.tilePadding, dy: Self.tilePadding))
    }
}
