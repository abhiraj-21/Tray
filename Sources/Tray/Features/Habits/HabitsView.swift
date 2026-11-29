import SwiftUI

struct HabitsView: View {
    @ObservedObject var store: HabitStore

    @State private var title = ""
    @State private var emoji: String?            // nil = automatic from the title
    @State private var kind: Kind = .interval
    @State private var minutes = 35
    @State private var time = Calendar.current.date(bySettingHour: 16, minute: 0, second: 0, of: Date()) ?? Date()
    @State private var editingID: UUID?

    enum Kind: String, CaseIterable, Identifiable {
        case interval = "Every N min"
        case daily = "Daily at"
        var id: String { rawValue }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            list
            form.frame(width: 240)
        }
    }

    // MARK: List

    private var list: some View {
        Group {
            if store.habits.isEmpty {
                EmptyState(symbol: "bell.badge", text: "No nudges yet.\nTry “Drink water” every 35 minutes.")
            } else {
                ScrollView(showsIndicators: false) {
                    LazyVStack(spacing: 5) {
                        ForEach(store.habits) { habit in
                            row(habit)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func row(_ habit: Habit) -> some View {
        VStack(spacing: 6) {
            HStack(spacing: 10) {
                Button {
                    withAnimation(.easeInOut(duration: 0.15)) {
                        editingID = (editingID == habit.id) ? nil : habit.id
                    }
                } label: {
                    Text(habit.displayEmoji)
                        .font(.system(size: 20))
                        .frame(width: 30, height: 28)
                        .background(RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(Color.white.opacity(editingID == habit.id ? 0.18 : 0.08)))
                }
                .buttonStyle(.plain)
                .help("Change emoji")

                VStack(alignment: .leading, spacing: 1) {
                    Text(habit.title).font(.system(size: 13, weight: .medium)).lineLimit(1)
                    Text(habit.summary).font(.system(size: 10)).foregroundStyle(.white.opacity(0.5))
                }
                Spacer(minLength: 0)
                Toggle("", isOn: Binding(get: { habit.enabled },
                                         set: { store.setEnabled($0, for: habit) }))
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                    .labelsHidden()
                Button { store.remove(habit) } label: {
                    Image(systemName: "trash").foregroundStyle(.white.opacity(0.45))
                }
                .buttonStyle(.plain)
            }

            if editingID == habit.id {
                EmojiPicker(selection: Binding(get: { habit.emoji },
                                               set: { store.setEmoji($0, for: habit) }),
                            automatic: HabitStore.suggestedEmoji(for: habit.title))
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.white.opacity(0.07)))
    }

    // MARK: Form

    private var form: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("New nudge").font(.system(size: 11, weight: .semibold)).foregroundStyle(.white.opacity(0.6))

            HStack(spacing: 8) {
                Text(emoji ?? HabitStore.suggestedEmoji(for: title))
                    .font(.system(size: 20))
                    .frame(width: 32, height: 30)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.12)))
                TextField("e.g. Drink water", text: $title)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.12)))
            }

            EmojiPicker(selection: $emoji, automatic: HabitStore.suggestedEmoji(for: title))

            Picker("", selection: $kind) {
                ForEach(Kind.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            switch kind {
            case .interval:
                Stepper(value: $minutes, in: 1...480, step: 5) {
                    Text("Every \(minutes) min").font(.system(size: 12))
                }
            case .daily:
                DatePicker("", selection: $time, displayedComponents: .hourAndMinute)
                    .labelsHidden()
                    .datePickerStyle(.stepperField)
            }

            Button("Add Nudge") {
                switch kind {
                case .interval:
                    store.add(title: title, rule: .interval(minutes: minutes), emoji: emoji)
                case .daily:
                    let parts = Calendar.current.dateComponents([.hour, .minute], from: time)
                    store.add(title: title, rule: .daily(hour: parts.hour ?? 9, minute: parts.minute ?? 0), emoji: emoji)
                }
                title = ""
                emoji = nil
            }
            .buttonStyle(PillButtonStyle(tint: .mint, filled: true))
            .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty)
        }
        .card()
    }
}

/// Compact emoji chooser: "Auto", a scrolling row of presets, and a field for any emoji you type
/// or paste (⌃⌘Space opens the macOS emoji palette).
struct EmojiPicker: View {
    @Binding var selection: String?
    let automatic: String
    @State private var custom = ""

    var body: some View {
        HStack(spacing: 6) {
            Button { selection = nil } label: {
                Text("Auto \(automatic)")
                    .font(.system(size: 10, weight: .semibold))
                    .padding(.horizontal, 7).padding(.vertical, 4)
                    .background(Capsule().fill(Color.white.opacity(selection == nil ? 0.25 : 0.08)))
            }
            .buttonStyle(.plain)
            .help("Pick an emoji from the nudge title")

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 2) {
                    ForEach(HabitStore.emojiChoices, id: \.self) { choice in
                        Button { selection = choice } label: {
                            Text(choice)
                                .font(.system(size: 16))
                                .frame(width: 26, height: 26)
                                .background(RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(Color.white.opacity(selection == choice ? 0.28 : 0)))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            TextField("😀", text: $custom)
                .textFieldStyle(.plain)
                .multilineTextAlignment(.center)
                .font(.system(size: 14))
                .frame(width: 30)
                .padding(.vertical, 3)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.white.opacity(0.12)))
                .help("Type or paste any emoji")
                .onChange(of: custom) { _, new in
                    guard let first = new.first(where: Self.isEmoji) else {
                        if !new.isEmpty { custom = "" }
                        return
                    }
                    selection = String(first)
                    custom = ""
                }
        }
    }

    private static func isEmoji(_ character: Character) -> Bool {
        character.unicodeScalars.contains { $0.properties.isEmoji && $0.value > 0x23F }
    }
}
