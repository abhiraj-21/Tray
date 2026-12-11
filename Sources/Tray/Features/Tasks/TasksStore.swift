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

/// Ordering rules for the local to-do list: open items always come before completed ones, and the
/// user can reorder items only within their own section.
enum TodoOrder {
    /// Stable partition: open items first, then completed, each keeping its relative order.
    static func normalized(_ todos: [TodoItem]) -> [TodoItem] {
        todos.filter { !$0.done } + todos.filter(\.done)
    }

    /// The index range an item may occupy, given whether it is done (assumes `todos` is normalized).
    static func section(for done: Bool, in todos: [TodoItem]) -> ClosedRange<Int> {
        let openCount = todos.filter { !$0.done }.count
        return done ? openCount...max(openCount, todos.count - 1) : 0...max(0, openCount - 1)
    }

    /// Moves the item to `target`, clamped to its own section so completed items never rise above
    /// open ones (or open items sink below completed ones).
    static func moved(_ todos: [TodoItem], id: UUID, to target: Int) -> [TodoItem] {
        var result = normalized(todos)
        guard let from = result.firstIndex(where: { $0.id == id }) else { return result }
        let range = section(for: result[from].done, in: result)
        let to = min(max(target, range.lowerBound), range.upperBound)
        guard to != from else { return result }
        let item = result.remove(at: from)
        result.insert(item, at: to)
        return result
    }

    /// Flips the item's done state. A completed item goes to the top of the completed section;
    /// a reopened item goes to the bottom of the open section.
    static func toggled(_ todos: [TodoItem], id: UUID) -> [TodoItem] {
        var result = normalized(todos)
        guard let from = result.firstIndex(where: { $0.id == id }) else { return result }
        var item = result.remove(at: from)
        item.done.toggle()
        let openCount = result.filter { !$0.done }.count
        result.insert(item, at: openCount)
        return result
    }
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
        todos = TodoOrder.toggled(todos, id: todo.id)
        if todos.first(where: { $0.id == todo.id })?.done == true { AppModel.shared.celebrate() }
    }

    /// Moves a to-do to `index`, staying within its section (open items above completed ones).
    func move(_ todo: TodoItem, to index: Int) {
        let reordered = TodoOrder.moved(todos, id: todo.id, to: index)
        if reordered != todos { todos = reordered }
    }

    func moveToTop(_ todo: TodoItem) {
        move(todo, to: 0)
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
        // Lists saved before reordering existed may have completed items mixed in.
        todos = TodoOrder.normalized(decoded)
    }

    private func saveTodos() {
        guard let data = try? JSONEncoder().encode(todos) else { return }
        try? data.write(to: AppPaths.todos, options: .atomic)
    }
}
