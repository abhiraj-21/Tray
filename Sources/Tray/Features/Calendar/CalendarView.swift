import SwiftUI

/// Calendar tab: upcoming events on the left, reminder options and calendar choice on the right.
struct CalendarView: View {
    @ObservedObject var store: CalendarStore

    var body: some View {
        switch store.access {
        case .unknown:
            VStack(spacing: 10) {
                EmptyState(symbol: "calendar", text: "Get reminded of your Apple and Google calendar events")
                Button("Allow Access to Calendars") { store.requestAccess() }
                    .buttonStyle(PillButtonStyle(tint: .orange))
            }
        case .denied:
            VStack(spacing: 10) {
                EmptyState(symbol: "lock.shield",
                           text: "Calendar access is off.\nEnable full access in System Settings → Privacy & Security → Calendars")
                Button("Open Privacy Settings") { store.openPrivacySettings() }
                    .buttonStyle(PillButtonStyle(tint: .orange))
            }
        case .granted:
            HStack(alignment: .top, spacing: 14) {
                eventList
                options.frame(width: 220)
            }
        }
    }

    // MARK: Events

    @ViewBuilder
    private var eventList: some View {
        TimelineView(.periodic(from: .now, by: 30)) { timeline in
            let upcoming = store.upcoming(at: timeline.date)
            if upcoming.isEmpty {
                EmptyState(symbol: "calendar", text: emptyText)
            } else {
                ScrollingList(spacing: 4) {
                    ForEach(upcoming) { event in
                        row(event)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var emptyText: String {
        if store.source == .google && store.visibleCalendars.isEmpty {
            return "No Google calendar found.\nAdd your Google account with the button on the right."
        }
        return "Nothing coming up in the next two days"
    }

    private func row(_ event: CalendarEvent) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text(event.title).font(.system(size: 13, weight: .medium)).lineLimit(1)
                Text(subtitle(for: event))
                    .font(.system(size: 10))
                    .foregroundStyle(.white.opacity(0.5))
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            Button { store.startWorking(on: event) } label: {
                Image(systemName: "play.fill").font(.system(size: 11))
            }
            .buttonStyle(.plain)
            .help("Start a \(event.durationLabel) session now")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.white.opacity(0.07)))
    }

    private func subtitle(for event: CalendarEvent) -> String {
        var parts: [String] = []
        if !Calendar.current.isDateInToday(event.start) {
            parts.append(event.start.formatted(.dateTime.weekday(.abbreviated)))
        }
        parts.append(event.timeRange)
        switch store.records[event.id] {
        case let record? where record.answer == .snoozed:
            if let until = record.snoozedUntil {
                parts.append("snoozed to \(until.formatted(date: .omitted, time: .shortened))")
            }
        case let record?:
            parts.append(record.answer.rawValue)
        case nil:
            parts.append(event.calendarName)
        }
        return parts.joined(separator: " · ")
    }

    // MARK: Options

    private var options: some View {
        VStack(alignment: .leading, spacing: 7) {
            Toggle("Remind me of events", isOn: $store.remindersEnabled)
                .toggleStyle(.switch)
                .controlSize(.mini)

            Picker("", selection: $store.source) {
                ForEach(CalendarSourceChoice.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            Picker("When", selection: $store.leadMinutes) {
                ForEach(CalendarStore.leadOptions, id: \.self) { minutes in
                    Text(minutes == 0 ? "At start" : "\(minutes) min before").tag(minutes)
                }
            }
            .controlSize(.small)

            ScrollingList(spacing: 3) {
                ForEach(store.visibleCalendars) { calendar in
                    calendarRow(calendar)
                }
            }
            .frame(maxHeight: .infinity)

            Button("Add Google Account…") { store.openAccountSettings() }
                .buttonStyle(PillButtonStyle(tint: .cyan))
                .help("Opens Internet Accounts. Add Google there and turn Calendars on.")
        }
        .font(.system(size: 12))
        .card()
    }

    private func calendarRow(_ calendar: CalendarInfo) -> some View {
        Button { store.toggle(calendar) } label: {
            HStack(spacing: 6) {
                Image(systemName: store.isIncluded(calendar) ? "checkmark.square.fill" : "square")
                    .foregroundStyle(store.isIncluded(calendar) ? Color.cyan : Color.white.opacity(0.4))
                Text(calendar.title).font(.system(size: 11)).lineLimit(1)
                Spacer(minLength: 0)
                Text(calendar.provider.label)
                    .font(.system(size: 9))
                    .foregroundStyle(.white.opacity(0.4))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(calendar.account)
    }
}

// MARK: - Reminder

/// The event reminder with its three answers. Tall in the banner, one row inside the expanded panel.
struct EventPromptCard: View {
    @EnvironmentObject var model: AppModel
    let event: CalendarEvent
    let compact: Bool

    var body: some View {
        Group {
            if compact {
                HStack(spacing: 8) {
                    heading
                    Spacer(minLength: 0)
                    buttons
                }
            } else {
                VStack(alignment: .leading, spacing: 7) {
                    heading
                    buttons
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, compact ? 5 : 8)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.white.opacity(0.1)))
    }

    private var heading: some View {
        HStack(spacing: 10) {
            Image(systemName: "calendar.badge.clock")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(.orange)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 1) {
                Text(event.title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                TimelineView(.periodic(from: .now, by: 15)) { timeline in
                    Text("\(status(at: timeline.date)) · \(event.timeRange) · \(event.durationLabel)")
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.65))
                        .lineLimit(1)
                }
            }
        }
    }

    private var buttons: some View {
        HStack(spacing: 6) {
            Button("Start Working") { model.calendar.startWorking(on: event) }
                .buttonStyle(PillButtonStyle(tint: .orange, filled: true))
            Button("In \(EventSchedule.snoozeMinutes) min") { model.calendar.snooze(event) }
                .buttonStyle(PillButtonStyle())
                .help("Remind me again in \(EventSchedule.snoozeMinutes) minutes")
            Button("Skip") { model.calendar.skip(event) }
                .buttonStyle(PillButtonStyle(tint: .white.opacity(0.7)))
        }
        .fixedSize()
    }

    private func status(at now: Date) -> String {
        let minutes = Int((event.start.timeIntervalSince(now) / 60).rounded(.up))
        if minutes > 0 { return "In \(minutes) min" }
        return minutes > -2 ? "Now" : "Started \(-minutes) min ago"
    }
}
