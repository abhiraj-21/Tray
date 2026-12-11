import SwiftUI

struct TasksView: View {
    @ObservedObject var store: TasksStore
    @State private var mode: Mode = .reminders
    @State private var draft = ""
    // Drag-to-reorder state for the to-do list.
    @State private var draggingID: UUID?
    @State private var dragOffset: CGFloat = 0
    @State private var dragConsumed: CGFloat = 0
    @State private var rowPitch: CGFloat = 32
    @State private var hoveredID: UUID?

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
                    // A plain VStack (not lazy) so the dragged row can float above its neighbours.
                    VStack(spacing: 4) {
                        ForEach(store.todos) { todo in
                            todoRow(todo)
                        }
                    }
                    .coordinateSpace(name: "todoList")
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

    private func todoRow(_ todo: TodoItem) -> some View {
        let dragging = draggingID == todo.id
        let sectionSize = store.todos.filter { $0.done == todo.done }.count
        let index = store.todos.firstIndex { $0.id == todo.id } ?? 0
        return row(title: todo.title, subtitle: nil, done: todo.done) {
            withAnimation(AppModel.spring) { store.toggle(todo) }
        }
        .overlay(alignment: .trailing) {
            if sectionSize > 1 && (hoveredID == todo.id || dragging) {
                Image(systemName: "line.3.horizontal")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.4))
                    .padding(.trailing, 10)
                    .allowsHitTesting(false)
            }
        }
        .background(GeometryReader { proxy in
            Color.clear.onAppear { rowPitch = proxy.size.height + 4 }
        })
        .scaleEffect(dragging ? 1.02 : 1)
        .shadow(color: .black.opacity(dragging ? 0.5 : 0), radius: 6, y: 2)
        .offset(y: dragging ? dragOffset : 0)
        .zIndex(dragging ? 1 : 0)
        // The dragged row follows the pointer exactly; only its neighbours animate into place.
        .transaction { if dragging { $0.animation = nil } }
        .onHover { inside in
            if inside { hoveredID = todo.id } else if hoveredID == todo.id { hoveredID = nil }
        }
        .gesture(
            DragGesture(minimumDistance: 4, coordinateSpace: .named("todoList"))
                .onChanged { value in dragChanged(todo, translation: value.translation.height) }
                .onEnded { _ in
                    withAnimation(AppModel.spring) {
                        draggingID = nil
                        dragOffset = 0
                    }
                    dragConsumed = 0
                }
        )
        .contextMenu {
            if !todo.done && index > 0 {
                Button("Move to Top") { withAnimation(AppModel.spring) { store.moveToTop(todo) } }
            }
            Button("Delete") { store.delete(todo) }
        }
    }

    /// Reorders live while dragging: each time the row passes half a neighbour, it swaps places.
    /// The store keeps the move within the row's section, so completed items stay below open ones.
    private func dragChanged(_ todo: TodoItem, translation: CGFloat) {
        if draggingID != todo.id {
            draggingID = todo.id
            dragConsumed = 0
        }
        let steps = Int(((translation - dragConsumed) / rowPitch).rounded())
        if steps != 0, let from = store.todos.firstIndex(where: { $0.id == todo.id }) {
            withAnimation(AppModel.spring) { store.move(todo, to: from + steps) }
            if let to = store.todos.firstIndex(where: { $0.id == todo.id }) {
                dragConsumed += CGFloat(to - from) * rowPitch
            }
        }
        dragOffset = translation - dragConsumed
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
