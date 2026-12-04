import EventKit
import Foundation

/// Developer aid: `Tray --calendar-test` checks the event reminder rules and the calendar session
/// timer against fixed dates, without calendar access, and exits non-zero if anything fails.
@MainActor
enum DevCalendarTest {
    static func run() -> Int32 {
        var failures = 0

        func check(_ name: String, _ ok: Bool) {
            if !ok { failures += 1 }
            print("\(ok ? "PASS" : "FAIL")  \(name)")
        }

        let start = Date(timeIntervalSinceReferenceDate: 800_000_000)
        func at(_ minutes: Double) -> Date { start.addingTimeInterval(minutes * 60) }
        func event(_ length: Double) -> CalendarEvent {
            CalendarEvent(id: "e", title: "Write report", start: start, end: at(length),
                          calendarID: "c", calendarName: "Work", provider: .apple)
        }
        func due(_ minute: Double, length: Double = 45, lead: Int = 0, record: EventRecord? = nil) -> Bool {
            EventSchedule.isDue(event(length), at: at(minute), leadMinutes: lead, record: record)
        }

        // --- reminder window
        check("silent before the event", !due(-1))
        check("reminds at the start", due(0))
        check("stays until answered while the event runs", due(44))
        check("gone once the event is over", !due(45))
        check("5 min lead reminds early", due(-5, lead: 5) && !due(-6, lead: 5))
        check("a 1 min event still gets a 10 min window", due(9, length: 1) && !due(10, length: 1))

        // --- answers
        let skipped = EventRecord(answer: .skipped, answeredAt: at(0))
        let started = EventRecord(answer: .started, answeredAt: at(0))
        check("skipped never returns", !due(1, record: skipped) && !due(30, record: skipped))
        check("started never returns", !due(1, record: started))
        let snoozed = EventRecord(answer: .snoozed, snoozedUntil: at(5), answeredAt: at(0))
        check("snoozed is silent for 5 min", !due(4.9, record: snoozed))
        check("snoozed returns after 5 min", due(5, record: snoozed))
        let late = EventRecord(answer: .snoozed, snoozedUntil: at(48), answeredAt: at(43))
        check("a snooze past the end still returns", due(48, record: late))
        check("…but doesn't linger forever", !due(58, record: late))

        // --- providers
        check("iCloud is Apple", CalendarProvider.classify(sourceType: .calDAV, title: "iCloud") == .apple)
        check("on-device is Apple", CalendarProvider.classify(sourceType: .local, title: "On My Mac") == .apple)
        check("Gmail account is Google", CalendarProvider.classify(sourceType: .calDAV, title: "me@gmail.com") == .google)
        check("'Google' account is Google", CalendarProvider.classify(sourceType: .calDAV, title: "Google") == .google)
        check("Exchange is Other", CalendarProvider.classify(sourceType: .exchange, title: "me@work.com") == .other)
        check("source choice filters", CalendarSourceChoice.google.includes(.google)
              && !CalendarSourceChoice.google.includes(.apple) && CalendarSourceChoice.all.includes(.other))

        // --- session timer
        let timer = PomodoroTimer()
        let normal = TimeInterval(timer.workMinutes * 60)
        timer.startSession(title: "Write report", duration: 90 * 60)
        check("session lasts as long as the event", timer.totalDuration == 90 * 60 && timer.isRunning
              && timer.phase == .work && timer.sessionTitle == "Write report")
        check("long sessions show hours", timer.timeString == "1:30:00")
        timer.reset()
        check("reset returns to the normal work length", timer.phase == .idle && timer.sessionTitle == nil
              && timer.totalDuration == normal && timer.remaining == normal)

        print(failures == 0 ? "\nAll calendar checks passed." : "\n\(failures) check(s) FAILED.")
        return failures == 0 ? 0 : 1
    }
}
