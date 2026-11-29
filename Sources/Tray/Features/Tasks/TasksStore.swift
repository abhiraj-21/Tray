import EventKit
import Foundation

struct ReminderItem: Identifiable, Equatable {
    let id: String
    let title: String
    let list: String
    let due: Date?
}

struct TodoItem: Identifiable, Codable, Equatable {
    var id = UUID()
    var title: String
    var done = false
}

/// Apple Reminders (EventKit) plus a lightweight local to-do list stored as JSON.
@MainActor
final class TasksStore: ObservableObject {
    enum Access { case unknown, granted, denied }

    @Published private(set) var reminders: [ReminderItem] = []
    @Published private(set) var access: Access = .unknown
    @Published var todos: [TodoItem] = [] {
        didSet { saveTodos() }
    }

    private let eventStore = EKEventStore()
    private var observer: NSObjectProtocol?

    init() {
        loadTodos()
    }

    func start() {
        refreshAccess()
        observer = NotificationCenter.default.addObserver(
            forName: .EKEventStoreChanged, object: eventStore, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.reload() }
        }
    }

    // MARK: Reminders

    private func refreshAccess() {
        switch EKEventStore.authorizationStatus(for: .reminder) {
        case .fullAccess:
            access = .granted
            reload()
        case .notDetermined:
            access = .unknown
        default:
            access = .denied
        }
    }

    func requestAccess() {
        eventStore.requestFullAccessToReminders { [weak self] granted, _ in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self?.access = granted ? .granted : .denied
                    if granted { self?.reload() }
                }
            }
        }
    }

    func reload() {
        guard access == .granted else { return }
        let predicate = eventStore.predicateForIncompleteReminders(withDueDateStarting: nil,
                                                                   ending: nil,
                                                                   calendars: nil)
        eventStore.fetchReminders(matching: predicate) { [weak self] found in
            let items: [ReminderItem] = (found ?? []).map { reminder in
                ReminderItem(id: reminder.calendarItemIdentifier,
                             title: reminder.title ?? "Untitled",
                             list: reminder.calendar?.title ?? "",
                             due: reminder.dueDateComponents?.date)
            }
            let sorted = items.sorted {
                switch ($0.due, $1.due) {
                case let (a?, b?): return a < b
                case (_?, nil): return true
                case (nil, _?): return false
                default: return $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
                }
            }
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.reminders = sorted }
            }
        }
    }

    func complete(_ item: ReminderItem) {
        guard let reminder = eventStore.calendarItem(withIdentifier: item.id) as? EKReminder else { return }
        reminder.isCompleted = true
        do {
            try eventStore.save(reminder, commit: true)
            reminders.removeAll { $0.id == item.id }
            AppModel.shared.celebrate()
        } catch {
            NSLog("Tray: could not complete reminder: \(error.localizedDescription)")
        }
    }

    func addReminder(_ title: String) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, access == .granted,
              let calendar = eventStore.defaultCalendarForNewReminders() else { return }
        let reminder = EKReminder(eventStore: eventStore)
        reminder.title = trimmed
        reminder.calendar = calendar
        do {
            try eventStore.save(reminder, commit: true)
            reload()
        } catch {
            NSLog("Tray: could not add reminder: \(error.localizedDescription)")
        }
    }

    // MARK: Local to-dos

    func addTodo(_ title: String) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        todos.insert(TodoItem(title: trimmed), at: 0)
    }

    func toggle(_ todo: TodoItem) {
        guard let index = todos.firstIndex(where: { $0.id == todo.id }) else { return }
        todos[index].done.toggle()
        if todos[index].done { AppModel.shared.celebrate() }
    }

    func delete(_ todo: TodoItem) {
        todos.removeAll { $0.id == todo.id }
    }

    func clearDone() {
        todos.removeAll { $0.done }
    }

    private func loadTodos() {
        guard let data = try? Data(contentsOf: AppPaths.todos),
              let decoded = try? JSONDecoder().decode([TodoItem].self, from: data) else { return }
        todos = decoded
    }

    private func saveTodos() {
        guard let data = try? JSONEncoder().encode(todos) else { return }
        try? data.write(to: AppPaths.todos, options: .atomic)
    }
}
