import Foundation
import SwiftUI

/// Weekdays use `Calendar` numbering: 1 = Sunday … 7 = Saturday.
enum Weekday {
    static let all: Set<Int> = [1, 2, 3, 4, 5, 6, 7]
    static let workdays: Set<Int> = [2, 3, 4, 5, 6]
    static let weekend: Set<Int> = [1, 7]
    /// Display order, Monday first.
    static let displayOrder = [2, 3, 4, 5, 6, 7, 1]

    static func letter(_ day: Int) -> String { ["S", "M", "T", "W", "T", "F", "S"][day - 1] }
    static func short(_ day: Int) -> String { ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"][day - 1] }

    static func summary(_ days: Set<Int>) -> String {
        if days == all { return "Every day" }
        if days == workdays { return "Weekdays" }
        if days == weekend { return "Weekends" }
        if days.isEmpty { return "Never" }
        return displayOrder.filter(days.contains).map(short).joined(separator: ", ")
    }
}

/// A daily window (e.g. 22:00–07:00, which may cross midnight) in which habit nudges stay silent.
struct QuietHours: Equatable {
    var enabled = false
    var startMinute = 22 * 60
    var endMinute = 7 * 60

    func contains(_ date: Date, calendar: Calendar = .current) -> Bool {
        guard enabled, startMinute != endMinute else { return false }
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        let minute = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
        if startMinute < endMinute {
            return minute >= startMinute && minute < endMinute
        }
        // Overnight window, e.g. 22:00 → 07:00.
        return minute >= startMinute || minute < endMinute
    }

    static func label(_ minute: Int) -> String { String(format: "%02d:%02d", minute / 60, minute % 60) }
}

/// What the scheduler should do with a habit right now.
enum HabitAction: Equatable {
    case none
    case fire
    /// A snooze just ended: fire again and clear the snooze.
    case fireFromSnooze
    /// An interval habit came due while it must stay silent (quiet hours / inactive day):
    /// restart its interval quietly so it doesn't fire the instant the silence ends.
    case restartInterval
}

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
    /// Days the habit is active (`Calendar` weekday numbers). `nil` means every day.
    var weekdays: [Int]?
    var enabled = true
    var createdAt = Date()
    var lastFired: Date?
    /// While set, the regular schedule is paused and the habit nudges again at this time.
    var snoozedUntil: Date?

    var activeDays: Set<Int> { weekdays.map(Set.init) ?? Weekday.all }
    var displayEmoji: String { emoji ?? HabitStore.suggestedEmoji(for: title) }

    var ruleSummary: String {
        switch rule {
        case .interval(let minutes):
            if minutes % 60 == 0 { return "Every \(minutes / 60) h" }
            return "Every \(minutes) min"
        case .daily(let hour, let minute):
            return String(format: "Daily at %02d:%02d", hour, minute)
        }
    }

    /// Rule plus the days it runs on, e.g. "Every 35 min · Weekdays".
    var summary: String {
        activeDays == Weekday.all ? ruleSummary : "\(ruleSummary) · \(Weekday.summary(activeDays))"
    }

    func isActive(on date: Date, calendar: Calendar = .current) -> Bool {
        activeDays.contains(calendar.component(.weekday, from: date))
    }

    /// Whether the habit's own schedule says it is due at `now` (ignores weekdays, quiet hours and snooze).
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

    /// Full scheduling decision: schedule + weekdays + quiet hours + snooze.
    func action(at now: Date, quiet: QuietHours, calendar: Calendar = .current) -> HabitAction {
        guard enabled else { return .none }

        // A snoozed habit is paused until the snooze ends; it then waits out any quiet hours.
        if let snoozedUntil {
            guard now >= snoozedUntil else { return .none }
            return quiet.contains(now, calendar: calendar) ? .none : .fireFromSnooze
        }

        guard isDue(at: now, calendar: calendar) else { return .none }

        let silenced = !isActive(on: now, calendar: calendar) || quiet.contains(now, calendar: calendar)
        if silenced {
            if case .interval = rule { return .restartInterval }
            return .none   // daily: skipped today; if quiet ends within the hour it still fires
        }
        return .fire
    }
}

@MainActor
final class HabitStore: ObservableObject {
    @Published var habits: [Habit] = [] {
        didSet { save() }
    }

    @Published var quietHours: QuietHours {
        didSet {
            guard persists else { return }
            let defaults = UserDefaults.standard
            defaults.set(quietHours.enabled, forKey: "habits.quiet.enabled")
            defaults.set(quietHours.startMinute, forKey: "habits.quiet.start")
            defaults.set(quietHours.endMinute, forKey: "habits.quiet.end")
        }
    }

    static let snoozeOptions: [(label: String, minutes: Int)] = [("10m", 10), ("30m", 30), ("1h", 60)]

    private var timer: Timer?
    private var persists = true

    init() {
        let defaults = UserDefaults.standard
        defaults.register(defaults: ["habits.quiet.enabled": false,
                                     "habits.quiet.start": 22 * 60,
                                     "habits.quiet.end": 7 * 60])
        quietHours = QuietHours(enabled: defaults.bool(forKey: "habits.quiet.enabled"),
                                startMinute: defaults.integer(forKey: "habits.quiet.start"),
                                endMinute: defaults.integer(forKey: "habits.quiet.end"))
        load()
    }

    func start() {
        timer = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkDue() }
        }
    }

    // MARK: Editing

    func add(title: String, rule: Habit.Rule, emoji: String? = nil, weekdays: Set<Int> = Weekday.all) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !weekdays.isEmpty else { return }
        habits.append(Habit(title: trimmed,
                            symbol: Self.symbol(for: trimmed),
                            emoji: emoji,
                            rule: rule,
                            weekdays: weekdays == Weekday.all ? nil : weekdays.sorted()))
    }

    /// Sets the emoji for a habit; `nil` goes back to automatic.
    func setEmoji(_ emoji: String?, for habit: Habit) {
        guard let index = habits.firstIndex(where: { $0.id == habit.id }) else { return }
        habits[index].emoji = emoji
    }

    /// Sets the active days; at least one day must stay selected.
    func setWeekdays(_ days: Set<Int>, for habit: Habit) {
        guard !days.isEmpty, let index = habits.firstIndex(where: { $0.id == habit.id }) else { return }
        habits[index].weekdays = days == Weekday.all ? nil : days.sorted()
    }

    func remove(_ habit: Habit) {
        habits.removeAll { $0.id == habit.id }
    }

    func setEnabled(_ enabled: Bool, for habit: Habit) {
        guard let index = habits.firstIndex(where: { $0.id == habit.id }) else { return }
        habits[index].enabled = enabled
        habits[index].snoozedUntil = nil
        if enabled { habits[index].createdAt = Date(); habits[index].lastFired = nil }
    }

    // MARK: Snooze

    func snooze(_ habitID: UUID, minutes: Int) {
        guard let index = habits.firstIndex(where: { $0.id == habitID }) else { return }
        habits[index].snoozedUntil = Date().addingTimeInterval(Double(minutes) * 60)
    }

    func cancelSnooze(_ habit: Habit) {
        guard let index = habits.firstIndex(where: { $0.id == habit.id }) else { return }
        habits[index].snoozedUntil = nil
    }

    // MARK: Scheduling

    private func checkDue() {
        let now = Date()
        let quiet = quietHours
        for index in habits.indices {
            switch habits[index].action(at: now, quiet: quiet) {
            case .none:
                break
            case .restartInterval:
                habits[index].lastFired = now
            case .fire, .fireFromSnooze:
                habits[index].lastFired = now
                habits[index].snoozedUntil = nil
                post(habits[index])
            }
        }
    }

    private func post(_ habit: Habit) {
        AppModel.shared.postNudge(Nudge(title: habit.title,
                                        message: habit.summary,
                                        symbol: habit.symbol,
                                        emoji: habit.displayEmoji,
                                        tint: .mint,
                                        habitID: habit.id))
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

    /// Developer aid for `--snapshot`: shows sample habits without touching the saved file.
    func setPreview(_ sample: [Habit], quiet: QuietHours) {
        persists = false
        habits = sample
        quietHours = quiet
    }

    private func save() {
        guard persists, let data = try? JSONEncoder().encode(habits) else { return }
        try? data.write(to: AppPaths.habits, options: .atomic)
    }
}
