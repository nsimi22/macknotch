import EventKit
import Observation

struct TaskItem: Identifiable, Equatable, Sendable {
    var id: String
    var title: String
    var due: Date?
}

/// Open tasks from the Mac's Reminders app.
@MainActor
@Observable
final class TasksStore {
    var access: Access = .notAsked
    var items: [TaskItem] = []

    @ObservationIgnored private let store = EKEventStore()

    func start() {
        NotificationCenter.default.addObserver(
            forName: .EKEventStoreChanged, object: store, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        refresh()
    }

    func requestAccess() {
        store.requestFullAccessToReminders { [weak self] _, _ in
            Task { @MainActor in self?.refresh() }
        }
    }

    func refresh() {
        access = Access(EKEventStore.authorizationStatus(for: .reminder))
        guard access == .granted else { return }
        let open = store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: nil)
        store.fetchReminders(matching: open) { [weak self] reminders in
            let items = (reminders ?? [])
                .map {
                    TaskItem(
                        id: $0.calendarItemIdentifier, title: $0.title ?? "Untitled",
                        due: $0.dueDateComponents.flatMap(Calendar.current.date(from:))
                    )
                }
                .sorted { ($0.due ?? .distantFuture, $0.title) < ($1.due ?? .distantFuture, $1.title) }
            Task { @MainActor in self?.items = items }
        }
    }

    func add(_ title: String) {
        let title = title.trimmingCharacters(in: .whitespaces)
        guard !title.isEmpty, let list = store.defaultCalendarForNewReminders() else { return }
        let reminder = EKReminder(eventStore: store)
        reminder.title = title
        reminder.calendar = list
        try? store.save(reminder, commit: true)
        refresh()
    }

    func complete(_ item: TaskItem) {
        guard let reminder = store.calendarItem(withIdentifier: item.id) as? EKReminder else { return }
        reminder.isCompleted = true
        try? store.save(reminder, commit: true)
        items.removeAll { $0.id == item.id }
    }
}
