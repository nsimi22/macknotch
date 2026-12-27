import Foundation

public struct AgendaEvent: Equatable, Identifiable, Sendable {
    public var id: String
    public var title: String
    public var start: Date
    public var end: Date
    public var isAllDay: Bool

    public init(id: String, title: String, start: Date, end: Date, isAllDay: Bool = false) {
        self.id = id
        self.title = title
        self.start = start
        self.end = end
        self.isAllDay = isAllDay
    }
}

public enum Agenda {
    /// Events that have not ended: timed ones first by start, then all-day ones.
    public static func upcoming(_ events: [AgendaEvent], now: Date, limit: Int) -> [AgendaEvent] {
        let sorted = events
            .filter { $0.end > now }
            .sorted { ($0.isAllDay ? 1 : 0, $0.start, $0.title) < ($1.isAllDay ? 1 : 0, $1.start, $1.title) }
        return Array(sorted.prefix(limit))
    }

    /// "Now", "In 12 min", "In 2 h 5 min", "All day", or "Tomorrow".
    public static func relativeLabel(
        for event: AgendaEvent, now: Date, calendar: Calendar = .current
    ) -> String {
        let startsLaterDay = event.start > now && !calendar.isDate(event.start, inSameDayAs: now)
        if startsLaterDay {
            let days = calendar.dateComponents(
                [.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: event.start)
            ).day ?? 0
            return days == 1 ? "Tomorrow" : "In \(days) days"
        }
        if event.isAllDay { return "All day" }
        if event.start <= now { return "Now" }
        let minutes = Int((event.start.timeIntervalSince(now) / 60).rounded(.up))
        if minutes < 60 { return "In \(minutes) min" }
        return minutes % 60 == 0 ? "In \(minutes / 60) h" : "In \(minutes / 60) h \(minutes % 60) min"
    }
}
