import Foundation

public enum NotchModule: String, CaseIterable, Codable, Identifiable, Sendable {
    case media
    case calendar
    case shelf

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .media: "Media"
        case .calendar: "Calendar"
        case .shelf: "Shelf"
        }
    }

    public var symbolName: String {
        switch self {
        case .media: "music.note"
        case .calendar: "calendar"
        case .shelf: "tray"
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

    private static func ordered(_ modules: Set<NotchModule>) -> [NotchModule] {
        NotchModule.allCases.filter(modules.contains)
    }
}
