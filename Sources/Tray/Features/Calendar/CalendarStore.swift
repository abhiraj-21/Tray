import AppKit
import EventKit
import Foundation

/// Reads Apple and Google calendars through EventKit and raises a reminder when an event comes up.
/// Google calendars appear here once the account is added in System Settings → Internet Accounts.
@MainActor
final class CalendarStore: ObservableObject {
    enum Access { case unknown, granted, denied }

    @Published private(set) var access: Access = .unknown
    @Published private(set) var calendars: [CalendarInfo] = []
    /// Timed events from the selected calendars, around now, in start order.
    @Published private(set) var events: [CalendarEvent] = []
    @Published private(set) var records: [String: EventRecord] = [:]

    @Published var remindersEnabled: Bool {
        didSet { defaults.set(remindersEnabled, forKey: "calendar.enabled"); evaluate() }
    }
    @Published var source: CalendarSourceChoice {
        didSet { defaults.set(source.rawValue, forKey: "calendar.source"); reload() }
    }
    @Published var leadMinutes: Int {
        didSet { defaults.set(leadMinutes, forKey: "calendar.lead"); evaluate() }
    }
    @Published private(set) var excludedCalendars: Set<String> {
        didSet { defaults.set(excludedCalendars.sorted(), forKey: "calendar.excluded") }
    }

    static let leadOptions = [0, 5, 10]

    private let defaults = UserDefaults.standard
    private let eventStore = EKEventStore()
    private var observer: NSObjectProtocol?
    private var timer: Timer?
    private var lastReload = Date.distantPast
    private var isPreview = false

    init() {
        defaults.register(defaults: ["calendar.enabled": true,
                                     "calendar.source": CalendarSourceChoice.all.rawValue,
                                     "calendar.lead": 0])
        remindersEnabled = defaults.bool(forKey: "calendar.enabled")
        source = CalendarSourceChoice(rawValue: defaults.string(forKey: "calendar.source") ?? "") ?? .all
        leadMinutes = defaults.integer(forKey: "calendar.lead")
        excludedCalendars = Set(defaults.stringArray(forKey: "calendar.excluded") ?? [])
        loadRecords()
    }

    func start() {
        refreshAccess()
        observer = NotificationCenter.default.addObserver(
            forName: .EKEventStoreChanged, object: eventStore, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.reload() }
        }
        timer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }

    // MARK: Access

    private func refreshAccess() {
        let previous = access
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess: access = .granted
        case .notDetermined: access = .unknown
        default: access = .denied
        }
        if access == .granted && previous != .granted { reload() }
    }

    func requestAccess() {
        eventStore.requestFullAccessToEvents { [weak self] granted, _ in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self?.access = granted ? .granted : .denied
                    if granted { self?.reload() }
                }
            }
        }
    }

    func openAccountSettings() {
        open("x-apple.systempreferences:com.apple.Internet-Accounts-Settings.extension")
    }

    func openPrivacySettings() {
        open("x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars")
    }

    private func open(_ link: String) {
        guard let url = URL(string: link) else { return }
        AppModel.shared.collapse()
        NSWorkspace.shared.open(url)
    }

    // MARK: Calendars and events

    /// Calendars belonging to the chosen provider.
    var visibleCalendars: [CalendarInfo] { calendars.filter { source.includes($0.provider) } }

    func isIncluded(_ calendar: CalendarInfo) -> Bool { !excludedCalendars.contains(calendar.id) }

    func toggle(_ calendar: CalendarInfo) {
        if excludedCalendars.remove(calendar.id) == nil { excludedCalendars.insert(calendar.id) }
        reload()
    }

    func reload() {
        guard !isPreview, access == .granted else { return }
        let now = Date()
        lastReload = now

        let all = eventStore.calendars(for: .event)
        calendars = all.map(info).sorted {
            ($0.account, $0.title) < ($1.account, $1.title)
        }

        let wanted = all.filter {
            let item = info($0)
            return source.includes(item.provider) && !excludedCalendars.contains(item.id)
        }
        // An empty list would mean "every calendar" to EventKit.
        guard !wanted.isEmpty else {
            events = []
            evaluate()
            return
        }

        let predicate = eventStore.predicateForEvents(withStart: now.addingTimeInterval(-24 * 3600),
                                                      end: now.addingTimeInterval(48 * 3600),
                                                      calendars: wanted)
        events = eventStore.events(matching: predicate)
            .filter { !$0.isAllDay && $0.status != .canceled && !isDeclined($0) }
            .map { event in
                let calendar = info(event.calendar)
                return CalendarEvent(id: "\(event.calendarItemIdentifier)@\(Int(event.startDate.timeIntervalSince1970))",
                                     title: event.title ?? "Untitled",
                                     start: event.startDate,
                                     end: event.endDate,
                                     calendarID: calendar.id,
                                     calendarName: calendar.title,
                                     provider: calendar.provider)
            }
            .sorted { $0.start < $1.start }
        evaluate()
    }

    private func info(_ calendar: EKCalendar) -> CalendarInfo {
        let account = calendar.source?.title ?? ""
        let provider = calendar.source.map { CalendarProvider.classify(sourceType: $0.sourceType, title: $0.title) }
        return CalendarInfo(id: calendar.calendarIdentifier,
                            title: calendar.title,
                            account: account,
                            provider: provider ?? .other)
    }

    private func isDeclined(_ event: EKEvent) -> Bool {
        event.attendees?.contains { $0.isCurrentUser && $0.participantStatus == .declined } ?? false
    }

    /// Events that haven't finished yet.
    func upcoming(at now: Date = Date()) -> [CalendarEvent] {
        events.filter { $0.end > now }
    }

    // MARK: Reminding

    private func tick() {
        // Picks up access granted in System Settings while Tray is running.
        refreshAccess()
        if Date().timeIntervalSince(lastReload) >= 60 { reload() } else { evaluate() }
    }

    /// Puts the right reminder (if any) on the notch. A reminder already showing keeps its place.
    private func evaluate() {
        guard !isPreview else { return }
        let model = AppModel.shared
        guard remindersEnabled, access == .granted else {
            model.showEventPrompt(nil)
            return
        }
        let now = Date()
        let due = events.filter {
            EventSchedule.isDue($0, at: now, leadMinutes: leadMinutes, record: records[$0.id])
        }
        let current = due.first { $0.id == model.eventPrompt?.id }
        model.showEventPrompt(current ?? due.first)
    }

    // MARK: Answers

    /// Starts a focus session lasting as long as the event is in the calendar.
    func startWorking(on event: CalendarEvent) {
        let pomodoro = AppModel.shared.pomodoro
        let duration = event.duration >= 60 ? event.duration : TimeInterval(pomodoro.workMinutes * 60)
        pomodoro.startSession(title: event.title, duration: duration)
        record(.started, for: event)
    }

    func skip(_ event: CalendarEvent) {
        record(.skipped, for: event)
    }

    func snooze(_ event: CalendarEvent) {
        record(.snoozed, for: event,
               until: Date().addingTimeInterval(Double(EventSchedule.snoozeMinutes) * 60))
    }

    private func record(_ answer: EventRecord.Answer, for event: CalendarEvent, until: Date? = nil) {
        records[event.id] = EventRecord(answer: answer, snoozedUntil: until, answeredAt: Date())
        saveRecords()
        if isPreview { AppModel.shared.showEventPrompt(nil) } else { evaluate() }
    }

    // MARK: Persistence

    private func loadRecords() {
        guard let data = try? Data(contentsOf: AppPaths.calendarAnswers),
              let decoded = try? JSONDecoder().decode([String: EventRecord].self, from: data) else { return }
        let cutoff = Date().addingTimeInterval(-30 * 24 * 3600)
        records = decoded.filter { $0.value.answeredAt > cutoff }
    }

    private func saveRecords() {
        guard !isPreview, let data = try? JSONEncoder().encode(records) else { return }
        try? data.write(to: AppPaths.calendarAnswers, options: .atomic)
    }

    /// Developer aid for `--snapshot`: shows sample events without touching EventKit or saved answers.
    func setPreview(events sample: [CalendarEvent], calendars sampleCalendars: [CalendarInfo]) {
        isPreview = true
        access = .granted
        calendars = sampleCalendars
        events = sample
        records = [:]
    }
}
