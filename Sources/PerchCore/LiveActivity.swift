import Foundation

/// What the closed notch shows at its sides. Only one shows at a time.
public enum LiveActivity: Equatable, Sendable {
    /// Claude Code waits for an answer in this project.
    case approval(project: String)
    /// A short message that clears itself, such as a volume change.
    case notice(symbol: String, text: String)
    case timer(FocusTimer)
    case event(AgendaEvent)
    case media(NowPlaying)

    /// How soon before it starts an event appears.
    public static let eventLeadTime: TimeInterval = 10 * 60

    public static func current(
        approval: ApprovalRequest? = nil, notice: LiveActivity?, timer: FocusTimer?, events: [AgendaEvent],
        media: NowPlaying?, now: Date
    ) -> LiveActivity? {
        if let approval { return .approval(project: approval.project) }
        if let notice { return notice }
        if let timer, timer.isRunning { return .timer(timer) }
        let soon = events
            .filter { !$0.isAllDay && $0.start > now && $0.start.timeIntervalSince(now) <= eventLeadTime }
            .min { $0.start < $1.start }
        if let soon { return .event(soon) }
        if let media, media.isPlaying { return .media(media) }
        return nil
    }
}
