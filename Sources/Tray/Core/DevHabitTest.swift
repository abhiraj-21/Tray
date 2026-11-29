import Foundation

/// Developer aid: `Tray --habit-test` checks the habit scheduling rules (weekdays, quiet hours, snooze)
/// against fixed dates and exits non-zero if anything fails.
enum DevHabitTest {
    static func run() -> Int32 {
        let cal = Calendar(identifier: .gregorian)
        var failures = 0

        /// A date on the given weekday (1 = Sunday … 7 = Saturday) at hh:mm, in the week of Mon 30 Nov 2026.
        func date(_ weekday: Int, _ hour: Int, _ minute: Int = 0) -> Date {
            let monday = cal.date(from: DateComponents(year: 2026, month: 11, day: 30))!
            let offset = (weekday + 5) % 7                          // Mon=0 … Sun=6
            let day = cal.date(byAdding: .day, value: offset, to: monday)!
            return cal.date(bySettingHour: hour, minute: minute, second: 0, of: day)!
        }

        func check(_ name: String, _ actual: HabitAction, _ expected: HabitAction) {
            let ok = actual == expected
            if !ok { failures += 1 }
            print("\(ok ? "PASS" : "FAIL")  \(name): \(actual)\(ok ? "" : "  (expected \(expected))")")
        }

        func interval(_ minutes: Int, days: [Int]? = nil, created: Date, last: Date? = nil) -> Habit {
            Habit(title: "Drink water", rule: .interval(minutes: minutes), weekdays: days, createdAt: created, lastFired: last)
        }
        func daily(_ h: Int, _ m: Int, days: [Int]? = nil, created: Date) -> Habit {
            Habit(title: "Gym", rule: .daily(hour: h, minute: m), weekdays: days, createdAt: created)
        }

        let off = QuietHours()
        let night = QuietHours(enabled: true, startMinute: 22 * 60, endMinute: 7 * 60)
        let lunch = QuietHours(enabled: true, startMinute: 12 * 60, endMinute: 13 * 60)

        // --- weekdays
        let workdays = [2, 3, 4, 5, 6]
        check("interval, Mon–Fri habit on Monday fires",
              interval(35, days: workdays, created: date(2, 9)).action(at: date(2, 10), quiet: off), .fire)
        check("interval, Mon–Fri habit on Saturday is silenced (interval restarts)",
              interval(35, days: workdays, created: date(7, 9)).action(at: date(7, 10), quiet: off), .restartInterval)
        check("daily 16:00 on Mon/Fri, Wednesday 16:05 does nothing",
              daily(16, 0, days: [2, 6], created: date(4, 8)).action(at: date(4, 16, 5), quiet: off), .none)
        check("daily 16:00 on Mon/Fri, Friday 16:05 fires",
              daily(16, 0, days: [2, 6], created: date(6, 8)).action(at: date(6, 16, 5), quiet: off), .fire)
        check("no weekday list means every day (Sunday)",
              interval(35, created: date(1, 9)).action(at: date(1, 10), quiet: off), .fire)

        // --- quiet hours
        check("overnight quiet 23:00 silences an interval habit",
              interval(35, created: date(2, 22)).action(at: date(2, 23), quiet: night), .restartInterval)
        check("overnight quiet 03:00 silences",
              interval(35, created: date(3, 1)).action(at: date(3, 3), quiet: night), .restartInterval)
        check("08:00 is outside overnight quiet, fires",
              interval(35, created: date(3, 7)).action(at: date(3, 8), quiet: night), .fire)
        check("quiet disabled never silences",
              interval(35, created: date(2, 22)).action(at: date(2, 23), quiet: QuietHours(enabled: false)), .fire)
        check("daily 23:00 habit inside night quiet is skipped",
              daily(23, 0, created: date(2, 8)).action(at: date(2, 23, 5), quiet: night), .none)
        check("same-day window 12:00–13:00 silences 12:30",
              interval(35, created: date(2, 11)).action(at: date(2, 12, 30), quiet: lunch), .restartInterval)
        for (label, hour, minute, expected) in [("06:59", 6, 59, true), ("07:00", 7, 0, false),
                                                ("21:59", 21, 59, false), ("22:00", 22, 0, true)] {
            let inside = night.contains(date(2, hour, minute), calendar: cal)
            let ok = inside == expected
            if !ok { failures += 1 }
            print("\(ok ? "PASS" : "FAIL")  night quiet contains \(label): \(inside)")
        }

        // --- snooze
        var snoozed = interval(35, created: date(2, 9), last: date(2, 9))
        snoozed.snoozedUntil = date(2, 14, 35)
        check("snoozed habit stays silent before the snooze ends",
              snoozed.action(at: date(2, 14, 30), quiet: off), .none)
        check("snoozed habit ignores its normal schedule while snoozing",
              snoozed.action(at: date(2, 12, 0), quiet: off), .none)
        check("snooze ending fires again",
              snoozed.action(at: date(2, 14, 36), quiet: off), .fireFromSnooze)
        var lateSnooze = snoozed
        lateSnooze.snoozedUntil = date(2, 22, 30)
        check("snooze ending inside quiet hours waits",
              lateSnooze.action(at: date(2, 22, 31), quiet: night), .none)
        check("…and fires once quiet hours end",
              lateSnooze.action(at: date(3, 7, 1), quiet: night), .fireFromSnooze)
        var disabled = interval(35, created: date(2, 9)); disabled.enabled = false
        check("disabled habit never fires", disabled.action(at: date(2, 10), quiet: off), .none)

        // --- summaries and persistence
        let summaryOK = Weekday.summary([2, 3, 4, 5, 6]) == "Weekdays" && Weekday.summary([1, 7]) == "Weekends"
            && Weekday.summary(Weekday.all) == "Every day" && Weekday.summary([2, 4, 6]) == "Mon, Wed, Fri"
        if !summaryOK { failures += 1 }
        print("\(summaryOK ? "PASS" : "FAIL")  weekday summaries")

        // Habits saved before weekdays/snooze existed must still load.
        let legacy = #"[{"id":"7D5C6A50-0000-4000-8000-000000000001","title":"Stretch","symbol":"bell.fill","rule":{"interval":{"minutes":45}},"enabled":true,"createdAt":790000000}]"#
        let decoded = try? JSONDecoder().decode([Habit].self, from: Data(legacy.utf8))
        let legacyOK = decoded?.first?.activeDays == Weekday.all && decoded?.first?.snoozedUntil == nil
        if !legacyOK { failures += 1 }
        print("\(legacyOK ? "PASS" : "FAIL")  habits saved by older versions still decode")

        print(failures == 0 ? "\nAll habit scheduling checks passed." : "\n\(failures) check(s) FAILED.")
        return failures == 0 ? 0 : 1
    }
}
