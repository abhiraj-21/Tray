import Foundation
import SwiftUI

struct Habit: Identifiable, Codable, Equatable {
    enum Rule: Codable, Equatable {
        /// Repeats every N minutes.
        case interval(minutes: Int)
        /// Fires once a day at the given local time.
        case daily(hour: Int, minute: Int)
    }

    var id = UUID()
    var title: String
    var symbol = "bell.fill"
    /// Emoji shown on the nudge banner. `nil` means "pick automatically from the title".
    var emoji: String?
    var rule: Rule
    var enabled = true
    var createdAt = Date()
    var lastFired: Date?

    var displayEmoji: String { emoji ?? HabitStore.suggestedEmoji(for: title) }

    var summary: String {
        switch rule {
        case .interval(let minutes):
            if minutes % 60 == 0 { return "Every \(minutes / 60) h" }
            return "Every \(minutes) min"
        case .daily(let hour, let minute):
            return String(format: "Daily at %02d:%02d", hour, minute)
        }
    }

    /// Whether the habit should fire at `now`.
    func isDue(at now: Date, calendar: Calendar = .current) -> Bool {
        guard enabled else { return false }
        switch rule {
        case .interval(let minutes):
            let reference = lastFired ?? createdAt
            return now >= reference.addingTimeInterval(Double(max(1, minutes)) * 60)
        case .daily(let hour, let minute):
            guard let target = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: now) else {
                return false
            }
            let reference = lastFired ?? createdAt
            // Due once per day, and not if the app only woke up long after the time passed.
            return reference < target && now >= target && now.timeIntervalSince(target) < 3600
        }
    }
}

@MainActor
final class HabitStore: ObservableObject {
    @Published var habits: [Habit] = [] {
        didSet { save() }
    }

    private var timer: Timer?

    init() {
        load()
    }

    func start() {
        timer = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkDue() }
        }
    }

    func add(title: String, rule: Habit.Rule, emoji: String? = nil) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        habits.append(Habit(title: trimmed, symbol: Self.symbol(for: trimmed), emoji: emoji, rule: rule))
    }

    /// Sets the emoji for a habit; `nil` goes back to automatic.
    func setEmoji(_ emoji: String?, for habit: Habit) {
        guard let index = habits.firstIndex(where: { $0.id == habit.id }) else { return }
        habits[index].emoji = emoji
    }

    func remove(_ habit: Habit) {
        habits.removeAll { $0.id == habit.id }
    }

    func setEnabled(_ enabled: Bool, for habit: Habit) {
        guard let index = habits.firstIndex(where: { $0.id == habit.id }) else { return }
        habits[index].enabled = enabled
        if enabled { habits[index].createdAt = Date(); habits[index].lastFired = nil }
    }

    private func checkDue() {
        let now = Date()
        for index in habits.indices where habits[index].isDue(at: now) {
            habits[index].lastFired = now
            let habit = habits[index]
            AppModel.shared.postNudge(Nudge(title: habit.title,
                                            message: habit.summary,
                                            symbol: habit.symbol,
                                            emoji: habit.displayEmoji,
                                            tint: .mint))
        }
    }

    /// Emojis offered in the picker.
    nonisolated static let emojiChoices = [
        "💧", "🚰", "🏋️", "🏃", "🚶", "🧘", "🤸", "👀", "💊", "🍎", "🍽️", "☕",
        "😴", "📚", "🧠", "🪥", "🌿", "☀️", "📞", "📝", "💻", "🎵", "⏰", "🔔",
        "⭐", "❤️", "🎯", "🔥", "🧴", "🫁"
    ]

    /// Picks a fitting emoji from keywords in the title (🔔 if nothing matches).
    nonisolated static func suggestedEmoji(for title: String) -> String {
        let t = title.lowercased()
        let table: [(String, String)] = [
            ("water", "💧"), ("drink", "💧"), ("gym", "🏋️"), ("workout", "🏋️"), ("run", "🏃"),
            ("walk", "🚶"), ("stretch", "🤸"), ("posture", "🧘"), ("eye", "👀"), ("medic", "💊"),
            ("pill", "💊"), ("eat", "🍽️"), ("lunch", "🍽️"), ("coffee", "☕"), ("sleep", "😴"),
            ("read", "📚"), ("meditat", "🧘"), ("breath", "🫁"), ("teeth", "🪥"), ("call", "📞")
        ]
        return table.first { t.contains($0.0) }?.1 ?? "🔔"
    }

    /// Picks a fitting SF Symbol from keywords in the title.
    private static func symbol(for title: String) -> String {
        let t = title.lowercased()
        let table: [(String, String)] = [
            ("water", "drop.fill"), ("drink", "drop.fill"), ("gym", "dumbbell.fill"),
            ("workout", "figure.run"), ("run", "figure.run"), ("walk", "figure.walk"),
            ("stretch", "figure.flexibility"), ("posture", "figure.stand"), ("eye", "eye.fill"),
            ("medic", "pills.fill"), ("pill", "pills.fill"), ("eat", "fork.knife"),
            ("lunch", "fork.knife"), ("sleep", "bed.double.fill"), ("read", "book.fill"),
            ("meditat", "leaf.fill"), ("breath", "wind")
        ]
        return table.first { t.contains($0.0) }?.1 ?? "bell.fill"
    }

    // MARK: Persistence

    private func load() {
        guard let data = try? Data(contentsOf: AppPaths.habits),
              let decoded = try? JSONDecoder().decode([Habit].self, from: data) else { return }
        habits = decoded
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(habits) else { return }
        try? data.write(to: AppPaths.habits, options: .atomic)
    }
}
