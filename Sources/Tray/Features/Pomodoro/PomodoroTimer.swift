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
        case .idle, .work: return TimeInterval(workMinutes * 60)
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
        return String(format: "%02d:%02d", total / 60, total % 60)
    }

    // MARK: Controls

    func start() {
        if phase == .idle {
            phase = .work
            remaining = TimeInterval(workMinutes * 60)
        }
        endDate = Date().addingTimeInterval(remaining)
        isRunning = true
        startTicking()
    }

    func pause() {
        remaining = max(0, endDate.timeIntervalSinceNow)
        isRunning = false
        timer?.invalidate()
        timer = nil
    }

    func toggle() {
        isRunning ? pause() : start()
    }

    func reset() {
        pause()
        phase = .idle
        remaining = TimeInterval(workMinutes * 60)
    }

    /// Re-syncs the idle display after the durations are edited.
    func durationsChanged() {
        if phase == .idle { remaining = TimeInterval(workMinutes * 60) }
    }

    // MARK: Ticking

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
            phase = .rest
            remaining = TimeInterval(restMinutes * 60)
            model.celebrate()
            model.postNudge(Nudge(title: "Focus session complete",
                                  message: "Rest for \(restMinutes) min — you earned it.",
                                  symbol: "cup.and.saucer.fill",
                                  tint: .green))
        case .rest:
            phase = .work
            remaining = TimeInterval(workMinutes * 60)
            model.postNudge(Nudge(title: "Back to focus",
                                  message: "Starting a \(workMinutes) min work session.",
                                  symbol: "flame.fill",
                                  tint: .red))
        case .idle:
            return
        }
        endDate = Date().addingTimeInterval(remaining)
    }
}
