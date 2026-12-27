import Foundation

public enum NotchModule: String, CaseIterable, Codable, Identifiable, Sendable {
    case dashboard
    case media
    case calendar
    case day
    case tasks
    case notes
    case timer
    case weather
    case health
    case screenTime
    case notifications
    case shelf
    case clipboard
    case system
    case devices
    case reviews
    case agents
    case assistant
    case prompter
    case mirror

    public var id: String { rawValue }

    public var title: String { localized(englishTitle) }

    private var englishTitle: String {
        switch self {
        case .dashboard: "Dashboard"
        case .media: "Media"
        case .calendar: "Calendar"
        case .day: "Day Progress"
        case .tasks: "Tasks"
        case .notes: "Notes"
        case .timer: "Focus Timer"
        case .weather: "Weather"
        case .health: "Health"
        case .screenTime: "Screen Time"
        case .notifications: "Notifications"
        case .shelf: "Shelf"
        case .clipboard: "Clipboard"
        case .system: "System"
        case .devices: "Bluetooth"
        case .reviews: "Code Reviews"
        case .agents: "Claude Code"
        case .assistant: "Assistant"
        case .prompter: "Teleprompter"
        case .mirror: "Mirror"
        }
    }

    public var symbolName: String {
        switch self {
        case .dashboard: "square.grid.2x2"
        case .media: "music.note"
        case .calendar: "calendar"
        case .day: "chart.bar.xaxis"
        case .tasks: "checklist"
        case .notes: "note.text"
        case .timer: "timer"
        case .weather: "cloud.sun"
        case .health: "heart"
        case .screenTime: "hourglass"
        case .notifications: "bell"
        case .shelf: "tray"
        case .clipboard: "doc.on.clipboard"
        case .system: "cpu"
        case .devices: "headphones"
        case .reviews: "arrow.triangle.pull"
        case .agents: "terminal"
        case .assistant: "sparkles"
        case .prompter: "text.alignleft"
        case .mirror: "web.camera"
        }
    }
}

/// Which modules are on, and which one is showing.
public struct ModuleSelection: Equatable, Sendable {
    public private(set) var enabled: Set<NotchModule>
    public private(set) var current: NotchModule?

    public init(enabled: Set<NotchModule> = Set(NotchModule.allCases)) {
        self.enabled = enabled
        self.current = Self.ordered(enabled).first
    }

    public var visible: [NotchModule] { Self.ordered(enabled) }

    public mutating func select(_ module: NotchModule) {
        guard enabled.contains(module) else { return }
        current = module
    }

    public mutating func setEnabled(_ module: NotchModule, _ isEnabled: Bool) {
        if isEnabled {
            enabled.insert(module)
        } else {
            enabled.remove(module)
        }
        if current.map({ !enabled.contains($0) }) ?? true {
            current = visible.first
        }
    }

    /// Changes what is on, and stays on the current module if it can.
    public mutating func replace(enabled modules: Set<NotchModule>) {
        enabled = modules
        if current.map({ !enabled.contains($0) }) ?? true { current = visible.first }
    }

    private static func ordered(_ modules: Set<NotchModule>) -> [NotchModule] {
        NotchModule.allCases.filter(modules.contains)
    }
}
