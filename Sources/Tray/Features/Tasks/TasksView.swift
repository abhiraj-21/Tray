import SwiftUI

struct TasksView: View {
    @ObservedObject var store: TasksStore
    @State private var mode: Mode = .reminders
    @State private var draft = ""

    enum Mode: String, CaseIterable, Identifiable {
        case reminders = "Reminders"
        case todo = "Quick To-Do"
        var id: String { rawValue }
    }

    var body: some View {
        HStack(alignment: .bottom, spacing: 12) {
            mainColumn
            TaskCat()
        }
    }

    private var mainColumn: some View {
        VStack(spacing: 8) {
            Picker("", selection: $mode) {
                ForEach(Mode.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 240)

            Group {
                switch mode {
                case .reminders: remindersList
                case .todo: todoList
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            if mode == .todo || store.access == .granted {
                inputField
            }
        }
    }

    // MARK: Reminders

    @ViewBuilder
    private var remindersList: some View {
        switch store.access {
        case .unknown:
            VStack(spacing: 10) {
                EmptyState(symbol: "checklist", text: "Show your Apple Reminders here")
                Button("Allow Access to Reminders") { store.requestAccess() }
                    .buttonStyle(PillButtonStyle(tint: .orange))
            }
        case .denied:
            EmptyState(symbol: "lock.shield",
                       text: "Reminders access is off.\nEnable it in System Settings → Privacy & Security → Reminders")
        case .granted:
            if store.reminders.isEmpty {
                EmptyState(symbol: "checkmark.circle", text: "All caught up")
            } else {
                ScrollView(showsIndicators: false) {
                    LazyVStack(spacing: 4) {
                        ForEach(store.reminders) { item in
                            row(title: item.title,
                                subtitle: subtitle(for: item),
                                done: false) { store.complete(item) }
                        }
                    }
                }
            }
        }
    }

    private func subtitle(for item: ReminderItem) -> String {
        var parts: [String] = []
        if let due = item.due { parts.append(due.formatted(date: .abbreviated, time: .shortened)) }
        if !item.list.isEmpty { parts.append(item.list) }
        return parts.joined(separator: " · ")
    }

    // MARK: Local to-do

    @ViewBuilder
    private var todoList: some View {
        if store.todos.isEmpty {
            EmptyState(symbol: "square.and.pencil", text: "Add a quick to-do below")
        } else {
            VStack(spacing: 4) {
                ScrollView(showsIndicators: false) {
                    LazyVStack(spacing: 4) {
                        ForEach(store.todos) { todo in
                            row(title: todo.title, subtitle: nil, done: todo.done) { store.toggle(todo) }
                                .contextMenu { Button("Delete") { store.delete(todo) } }
                        }
                    }
                }
                if store.todos.contains(where: \.done) {
                    Button("Clear completed") { store.clearDone() }
                        .buttonStyle(.plain)
                        .font(.system(size: 10))
                        .foregroundStyle(.white.opacity(0.5))
                }
            }
        }
    }

    private func row(title: String, subtitle: String?, done: Bool, toggle: @escaping () -> Void) -> some View {
        HStack(spacing: 10) {
            Button(action: toggle) {
                Image(systemName: done ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 17))
                    .foregroundStyle(done ? Color.green : Color.white.opacity(0.6))
            }
            .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.system(size: 13))
                    .strikethrough(done)
                    .foregroundStyle(done ? .white.opacity(0.4) : .white)
                    .lineLimit(1)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle).font(.system(size: 10)).foregroundStyle(.white.opacity(0.45)).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.white.opacity(0.07)))
    }

    private var inputField: some View {
        HStack {
            Image(systemName: "plus").foregroundStyle(.white.opacity(0.5))
            TextField(mode == .reminders ? "New reminder" : "New to-do", text: $draft)
                .textFieldStyle(.plain)
                .onSubmit {
                    if mode == .reminders { store.addReminder(draft) } else { store.addTodo(draft) }
                    draft = ""
                }
        }
        .font(.system(size: 13))
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.white.opacity(0.12)))
    }
}

/// The notch cat, shown beside the task lists so it can cheer when something is checked off.
private struct TaskCat: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject private var settings = AppModel.shared.settings

    var body: some View {
        if settings.petEnabled {
            VStack(spacing: 2) {
                TimelineView(.animation(minimumInterval: 1.0 / 10)) { timeline in
                    let celebrating = model.petState(at: timeline.date) == .celebrating
                    Text(celebrating ? "Nice work! 🎉" : " ")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.yellow)
                        .opacity(celebrating ? 1 : 0)
                }
                PetView()
                    .frame(width: 92, height: 69)
            }
            .frame(width: 96)
            .padding(.bottom, 2)
        }
    }
}
