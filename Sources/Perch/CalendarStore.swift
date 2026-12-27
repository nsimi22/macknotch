import EventKit
import Observation
import PerchCore

/// Reads today's and tomorrow's events from the Mac's calendars.
@MainActor
@Observable
final class CalendarStore {
    private(set) var access: Access = .notAsked
    private(set) var events: [AgendaEvent] = []

    @ObservationIgnored private let store = EKEventStore()

    func start() {
        NotificationCenter.default.addObserver(
            forName: .EKEventStoreChanged, object: store, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        // Also sent after waking up on another day.
        NotificationCenter.default.addObserver(
            forName: .NSCalendarDayChanged, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        refresh()
    }

    /// Shows the macOS permission prompt. Only called when the user asks to connect.
    func requestAccess() {
        store.requestFullAccessToEvents { [weak self] _, _ in
            Task { @MainActor in self?.refresh() }
        }
    }

    func refresh() {
        access = Access(EKEventStore.authorizationStatus(for: .event))
        guard access == .granted else {
            events = []
            return
        }
        let today = Calendar.current.startOfDay(for: Date())
        guard let end = Calendar.current.date(byAdding: .day, value: 2, to: today) else { return }
        events = store.events(matching: store.predicateForEvents(withStart: today, end: end, calendars: nil))
            .map { event in
                AgendaEvent(
                    // Repeats of one event share an identifier, so the start time tells them apart.
                    id: "\(event.eventIdentifier ?? "")-\(event.startDate.timeIntervalSince1970)",
                    title: event.title ?? "Untitled",
                    start: event.startDate,
                    end: event.endDate,
                    isAllDay: event.isAllDay
                )
            }
    }
}

extension Access {
    init(_ status: EKAuthorizationStatus) {
        self = switch status {
        case .fullAccess: .granted
        case .notDetermined: .notAsked
        default: .denied
        }
    }
}

#if DEBUG
extension CalendarStore {
    func showSample(_ events: [AgendaEvent], access: Access) {
        self.events = events
        self.access = access
    }
}
#endif
