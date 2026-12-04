import Foundation
import SwiftUI

/// Work/rest Pomodoro timer. Phases flow automatically: work → rest → work → …
@MainActor
final class PomodoroTimer: ObservableObject {
    enum Phase { case idle, work, rest }

    @Published var workMinutes: Int {
        didSet { UserDefaults.standard.set(workMinutes, forKey: "pomodoro.work") }
    }
    @Published var restMinutes: Int {
        didSet { UserDefaults.standard.set(restMinutes, forKey: "pomodoro.rest") }
    }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var isRunning = false
    @Published private(set) var remaining: TimeInterval = 0
    @Published private(set) var completedSessions = 0
    /// Set while a one-off session (e.g. from a calendar event) is running.
    @Published private(set) var sessionTitle: String?
    private var sessionDuration: TimeInterval?

    /// Reports work-session changes, so work music can follow the timer.
    var onWorkEvent: ((WorkMusicState.Event) -> Void)?

    private var endDate = Date()
    private var timer: Timer?

    init() {
        let defaults = UserDefaults.standard
        defaults.register(defaults: ["pomodoro.work": 25, "pomodoro.rest": 5])
        workMinutes = defaults.integer(forKey: "pomodoro.work")
        restMinutes = defaults.integer(forKey: "pomodoro.rest")
        remaining = TimeInterval(workMinutes * 60)
    }

    var totalDuration: TimeInterval {
        switch phase {
        case .idle, .work: return sessionDuration ?? TimeInterval(workMinutes * 60)
        case .rest: return TimeInterval(restMinutes * 60)
        }
    }

    /// 0...1 progress through the current phase.
    var progress: Double {
        guard phase != .idle, totalDuration > 0 else { return 0 }
        return min(1, max(0, 1 - remaining / totalDuration))
    }

    var timeString: String {
        let total = Int(remaining.rounded(.up))
        if total >= 3600 {
            return String(format: "%d:%02d:%02d", total / 3600, total / 60 % 60, total % 60)
        }
        return String(format: "%02d:%02d", total / 60, total % 60)
    }

    // MARK: Controls

    func start() {
        let beginning = phase == .idle
        if beginning {
            phase = .work
            remaining = TimeInterval(workMinutes * 60)
        }
        run()
        if phase == .work { onWorkEvent?(beginning ? .sessionBegan : .timerResumed) }
    }

    /// Replaces whatever is running with a single work session of the given length.
    /// It ends back at idle instead of rolling into rest.
    func startSession(title: String, duration: TimeInterval) {
        reset()
        sessionTitle = title
        sessionDuration = duration
        phase = .work
        remaining = duration
        run()
        onWorkEvent?(.sessionBegan)
    }

    func pause() {
        let wasRunning = isRunning
        halt()
        if wasRunning && phase == .work { onWorkEvent?(.timerPaused) }
    }

    func toggle() {
        isRunning ? pause() : start()
    }

    func reset() {
        let wasActive = phase != .idle
        halt()
        phase = .idle
        sessionTitle = nil
        sessionDuration = nil
        remaining = TimeInterval(workMinutes * 60)
        if wasActive { onWorkEvent?(.sessionEnded) }
    }

    /// Re-syncs the idle display after the durations are edited.
    func durationsChanged() {
        if phase == .idle { remaining = TimeInterval(workMinutes * 60) }
    }

    // MARK: Ticking

    private func run() {
        endDate = Date().addingTimeInterval(remaining)
        isRunning = true
        startTicking()
    }

    private func halt() {
        if isRunning { remaining = max(0, endDate.timeIntervalSinceNow) }
        isRunning = false
        timer?.invalidate()
        timer = nil
    }

    private func startTicking() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }

    private func tick() {
        guard isRunning else { return }
        remaining = max(0, endDate.timeIntervalSinceNow)
        if remaining <= 0 { advance() }
    }

    private func advance() {
        let model = AppModel.shared
        switch phase {
        case .work:
            completedSessions += 1
            if let title = sessionTitle {
                reset()
                model.celebrate()
                model.postNudge(Nudge(title: "Session complete",
                                      message: title,
                                      symbol: "checkmark.seal.fill",
                                      tint: .green))
                return
            }
            phase = .rest
            remaining = TimeInterval(restMinutes * 60)
            model.celebrate()
            model.postNudge(Nudge(title: "Focus session complete",
                                  message: "Rest for \(restMinutes) min — you earned it.",
                                  symbol: "cup.and.saucer.fill",
                                  tint: .green))
            onWorkEvent?(.restBegan)
        case .rest:
            phase = .work
            remaining = TimeInterval(workMinutes * 60)
            model.postNudge(Nudge(title: "Back to focus",
                                  message: "Starting a \(workMinutes) min work session.",
                                  symbol: "flame.fill",
                                  tint: .red))
            onWorkEvent?(.workBeganAfterRest)
        case .idle:
            return
        }
        endDate = Date().addingTimeInterval(remaining)
    }
}
