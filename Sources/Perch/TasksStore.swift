import EventKit
import Observation
import PerchCore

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
    var message: String?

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

    /// Returns false if nothing was saved.
    func add(_ title: String) -> Bool {
        let title = title.trimmingCharacters(in: .whitespaces)
        guard !title.isEmpty else { return false }
        let reminder = EKReminder(eventStore: store)
        reminder.title = title
        reminder.calendar = store.defaultCalendarForNewReminders()
        guard reminder.calendar != nil, save(reminder) else {
            message = localized("This could not be saved in Reminders.")
            return false
        }
        refresh()
        return true
    }

    func complete(_ item: TaskItem) {
        guard let reminder = store.calendarItem(withIdentifier: item.id) as? EKReminder else { return }
        reminder.isCompleted = true
        guard save(reminder) else {
            reminder.reset()
            message = localized("This could not be saved in Reminders.")
            return
        }
        items.removeAll { $0.id == item.id }
    }

    private func save(_ reminder: EKReminder) -> Bool {
        do {
            try store.save(reminder, commit: true)
            message = nil
            return true
        } catch {
            return false
        }
    }
}
