import SwiftUI

struct HabitsView: View {
    @ObservedObject var store: HabitStore

    @State private var title = ""
    @State private var emoji: String?            // nil = automatic from the title
    @State private var kind: Kind = .interval
    @State private var minutes = 35
    @State private var time = Calendar.current.date(bySettingHour: 16, minute: 0, second: 0, of: Date()) ?? Date()
    @State private var days: Set<Int> = Weekday.all
    @State private var editingID: UUID?

    enum Kind: String, CaseIterable, Identifiable {
        case interval = "Every N min"
        case daily = "Daily at"
        var id: String { rawValue }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(spacing: 8) {
                list
                quietHoursBar
            }
            form.frame(width: 250)
        }
    }

    // MARK: List

    private var list: some View {
        Group {
            if store.habits.isEmpty {
                EmptyState(symbol: "bell.badge", text: "No nudges yet.\nTry “Drink water” every 35 minutes.")
            } else {
                ScrollingList(spacing: 5) {
                    ForEach(store.habits) { habit in
                        row(habit)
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
                .help("Edit emoji and days")

                VStack(alignment: .leading, spacing: 1) {
                    Text(habit.title).font(.system(size: 13, weight: .medium)).lineLimit(1)
                    subtitle(for: habit)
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
                VStack(alignment: .leading, spacing: 6) {
                    EmojiPicker(selection: Binding(get: { habit.emoji },
                                                   set: { store.setEmoji($0, for: habit) }),
                                automatic: HabitStore.suggestedEmoji(for: habit.title))
                    WeekdayPicker(selection: Binding(get: { habit.activeDays },
                                                     set: { store.setWeekdays($0, for: habit) }))
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.white.opacity(0.07)))
    }

    @ViewBuilder
    private func subtitle(for habit: Habit) -> some View {
        if let until = habit.snoozedUntil, until > Date() {
            HStack(spacing: 6) {
                Label("Snoozed until \(until.formatted(date: .omitted, time: .shortened))", systemImage: "zzz")
                    .foregroundStyle(.yellow)
                Button("Cancel") { store.cancelSnooze(habit) }
                    .buttonStyle(.plain)
                    .foregroundStyle(.white.opacity(0.55))
                    .underline()
            }
            .font(.system(size: 10))
            .lineLimit(1)
        } else {
            Text(habit.summary)
                .font(.system(size: 10))
                .foregroundStyle(.white.opacity(0.5))
                .lineLimit(1)
        }
    }

    // MARK: Quiet hours

    private var quietHoursBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "moon.zzz.fill").foregroundStyle(.indigo)
            Text("Quiet hours")
                .font(.system(size: 11, weight: .semibold))
                .lineLimit(1)
                .fixedSize()
            Toggle("", isOn: $store.quietHours.enabled)
                .toggleStyle(.switch)
                .controlSize(.mini)
                .labelsHidden()
            Spacer(minLength: 0)
            if store.quietHours.enabled {
                DatePicker("", selection: minuteBinding(\.startMinute), displayedComponents: .hourAndMinute)
                    .labelsHidden()
                    .datePickerStyle(.field)
                    .frame(width: 70)
                Text("to").font(.system(size: 10)).foregroundStyle(.white.opacity(0.5))
                DatePicker("", selection: minuteBinding(\.endMinute), displayedComponents: .hourAndMinute)
                    .labelsHidden()
                    .datePickerStyle(.field)
                    .frame(width: 70)
            } else {
                Text("Silence nudges overnight")
                    .font(.system(size: 10))
                    .foregroundStyle(.white.opacity(0.4))
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.white.opacity(0.07)))
    }

    /// Maps minutes-since-midnight to a `Date` for `DatePicker`.
    private func minuteBinding(_ keyPath: WritableKeyPath<QuietHours, Int>) -> Binding<Date> {
        Binding(
            get: {
                let minute = store.quietHours[keyPath: keyPath]
                return Calendar.current.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: Date()) ?? Date()
            },
            set: { date in
                let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
                store.quietHours[keyPath: keyPath] = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
            })
    }

    // MARK: Form

    private var form: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 8) {
                Text(emoji ?? HabitStore.suggestedEmoji(for: title))
                    .font(.system(size: 20))
                    .frame(width: 32, height: 30)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.12)))
                TextField("New nudge, e.g. Drink water", text: $title)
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

            WeekdayPicker(selection: $days)

            Button("Add Nudge") {
                switch kind {
                case .interval:
                    store.add(title: title, rule: .interval(minutes: minutes), emoji: emoji, weekdays: days)
                case .daily:
                    let parts = Calendar.current.dateComponents([.hour, .minute], from: time)
                    store.add(title: title, rule: .daily(hour: parts.hour ?? 9, minute: parts.minute ?? 0),
                              emoji: emoji, weekdays: days)
                }
                title = ""
                emoji = nil
                days = Weekday.all
            }
            .buttonStyle(PillButtonStyle(tint: .mint, filled: true))
            .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty || days.isEmpty)
        }
        .card()
    }
}

/// Seven day circles (Monday first). Click to toggle; the label on the right cycles
/// Every day → Weekdays → Weekends. At least one day always stays selected.
struct WeekdayPicker: View {
    @Binding var selection: Set<Int>

    private let presets: [Set<Int>] = [Weekday.all, Weekday.workdays, Weekday.weekend]

    var body: some View {
        HStack(spacing: 3) {
            ForEach(Weekday.displayOrder, id: \.self) { day in
                let on = selection.contains(day)
                Button { toggle(day) } label: {
                    Text(Weekday.letter(day))
                        .font(.system(size: 10, weight: .bold))
                        .frame(width: 22, height: 22)
                        .foregroundStyle(on ? Color.black : Color.white.opacity(0.6))
                        .background(Circle().fill(on ? Color.mint : Color.white.opacity(0.1)))
                }
                .buttonStyle(.plain)
                .help(Weekday.short(day))
            }
            Spacer(minLength: 0)
            Button { cyclePreset() } label: {
                Text(Weekday.summary(selection))
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.6))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .buttonStyle(.plain)
            .help("Click to cycle Every day / Weekdays / Weekends")
        }
    }

    private func toggle(_ day: Int) {
        var days = selection
        if days.contains(day) {
            guard days.count > 1 else { return }   // keep at least one day
            days.remove(day)
        } else {
            days.insert(day)
        }
        selection = days
    }

    private func cyclePreset() {
        let index = presets.firstIndex(of: selection)
        selection = presets[((index ?? -1) + 1) % presets.count]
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
