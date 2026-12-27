import Foundation

/// A Pomodoro timer: work, a short break, and a long break after every fourth work session.
/// It stores when the session ends rather than counting down, so sleep does not upset it.
public struct FocusTimer: Codable, Equatable, Sendable {
    public enum Session: String, Codable, Sendable {
        case work, shortBreak, longBreak

        public var title: String { localized(englishTitle) }

        private var englishTitle: String {
            switch self {
            case .work: "Focus"
            case .shortBreak: "Short break"
            case .longBreak: "Long break"
            }
        }
    }

    public var workMinutes = 25
    public var shortBreakMinutes = 5
    public var longBreakMinutes = 15
    public static let sessionsPerRound = 4

    public private(set) var session: Session = .work
    /// Work sessions finished in this round.
    public private(set) var completed = 0
    private var endsAt: Date?
    private var pausedRemaining: TimeInterval?

    public init() {}

    public var isRunning: Bool { endsAt != nil }
    public var hasStarted: Bool { endsAt != nil || pausedRemaining != nil }

    public var length: TimeInterval {
        let minutes = switch session {
        case .work: workMinutes
        case .shortBreak: shortBreakMinutes
        case .longBreak: longBreakMinutes
        }
        return TimeInterval(minutes * 60)
    }

    public func remaining(at now: Date) -> TimeInterval {
        if let endsAt { return max(0, endsAt.timeIntervalSince(now)) }
        return pausedRemaining ?? length
    }

    public func progress(at now: Date) -> Double {
        length > 0 ? min(1, max(0, 1 - remaining(at: now) / length)) : 0
    }

    public mutating func toggle(at now: Date) {
        if isRunning {
            pausedRemaining = remaining(at: now)
            endsAt = nil
        } else {
            endsAt = now.addingTimeInterval(remaining(at: now))
            pausedRemaining = nil
        }
    }

    public mutating func reset() {
        endsAt = nil
        pausedRemaining = nil
    }

    /// Moves to the next session, which waits to be started.
    public mutating func skip() {
        reset()
        switch session {
        case .work:
            completed += 1
            session = completed >= Self.sessionsPerRound ? .longBreak : .shortBreak
        case .shortBreak:
            session = .work
        case .longBreak:
            session = .work
            completed = 0
        }
    }

    /// Returns the session that just ended, once.
    public mutating func finishIfDue(at now: Date) -> Session? {
        guard let endsAt, endsAt <= now else { return nil }
        let finished = session
        skip()
        return finished
    }
}
