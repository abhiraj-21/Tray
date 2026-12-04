import EventKit
import Foundation

/// Which account a calendar comes from.
enum CalendarProvider: String {
    case apple, google, other

    var label: String {
        switch self {
        case .apple: return "Apple"
        case .google: return "Google"
        case .other: return "Other"
        }
    }

    /// EventKit doesn't name the provider, so it is inferred from the account: iCloud and on-device
    /// calendars are Apple; CalDAV accounts named after Google or an email address are Google.
    static func classify(sourceType: EKSourceType, title: String) -> CalendarProvider {
        let name = title.lowercased()
        if sourceType == .local || sourceType == .mobileMe || name.contains("icloud") { return .apple }
        guard sourceType == .calDAV else { return .other }
        if name.contains("google") || name.contains("gmail") || name.contains("@") { return .google }
        return .other
    }
}

/// The user's choice of where reminders come from.
enum CalendarSourceChoice: String, CaseIterable, Identifiable {
    case all, apple, google

    var id: String { rawValue }

    var label: String {
        switch self {
        case .all: return "All"
        case .apple: return "Apple"
        case .google: return "Google"
        }
    }

    func includes(_ provider: CalendarProvider) -> Bool {
        switch self {
        case .all: return true
        case .apple: return provider == .apple
        case .google: return provider == .google
        }
    }
}

struct CalendarInfo: Identifiable, Equatable {
    let id: String
    let title: String
    let account: String
    let provider: CalendarProvider
}

/// One occurrence of a timed calendar event.
struct CalendarEvent: Identifiable, Equatable {
    /// Unique per occurrence, and changes if the event is moved (so a moved event reminds again).
    let id: String
    let title: String
    let start: Date
    let end: Date
    let calendarID: String
    let calendarName: String
    let provider: CalendarProvider

    var duration: TimeInterval { max(0, end.timeIntervalSince(start)) }

    var durationLabel: String {
        let minutes = Int((duration / 60).rounded())
        if minutes < 60 { return "\(minutes) min" }
        return minutes % 60 == 0 ? "\(minutes / 60) h" : "\(minutes / 60) h \(minutes % 60) min"
    }

    var timeRange: String {
        "\(start.formatted(date: .omitted, time: .shortened)) – \(end.formatted(date: .omitted, time: .shortened))"
    }
}

/// What the user has already answered for an event occurrence.
struct EventRecord: Codable, Equatable {
    enum Answer: String, Codable { case started, skipped, snoozed }

    var answer: Answer
    var snoozedUntil: Date?
    var answeredAt: Date
}

/// Pure reminder rules, kept apart from EventKit so `--calendar-test` can check them.
enum EventSchedule {
    static let snoozeMinutes = 5
    /// An unanswered reminder stays at least this long, even for very short events or late snoozes.
    static let minimumWindow: TimeInterval = 10 * 60

    /// Whether the reminder for `event` should be on screen at `now`.
    static func isDue(_ event: CalendarEvent, at now: Date, leadMinutes: Int, record: EventRecord?) -> Bool {
        if let record {
            guard record.answer == .snoozed, let until = record.snoozedUntil else { return false }
            return now >= until && now < max(event.end, until.addingTimeInterval(minimumWindow))
        }
        let opens = event.start.addingTimeInterval(-Double(leadMinutes) * 60)
        let closes = max(event.end, event.start.addingTimeInterval(minimumWindow))
        return now >= opens && now < closes
    }
}
