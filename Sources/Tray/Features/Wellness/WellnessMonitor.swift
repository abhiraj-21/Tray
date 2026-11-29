@preconcurrency import AVFoundation
import Foundation

/// Optional background monitor for slouching, screen distance and low blink rate.
///
/// To save battery (and keep the camera light mostly off) it samples a short burst every
/// few minutes instead of streaming continuously.
@MainActor
final class WellnessMonitor: ObservableObject {
    enum Posture: String { case unknown = "Checking…", good = "Good", slouching = "Slouching", tooClose = "Too close" }

    @Published var isEnabled = false
    @Published var intervalMinutes: Int {
        didSet {
            UserDefaults.standard.set(intervalMinutes, forKey: "wellness.interval")
            if isEnabled { schedule() }
        }
    }
    @Published private(set) var posture: Posture = .unknown
    @Published private(set) var blinksPerMinute: Double?
    @Published private(set) var lastCheck: Date?
    @Published private(set) var isSampling = false
    @Published private(set) var denied = false
    @Published private(set) var calibrated: Bool

    private struct Baseline: Codable { var centerY: Double; var faceWidth: Double }

    private let sampler = BurstSampler()
    private var timer: Timer?
    private var baseline: Baseline? {
        didSet { calibrated = baseline != nil }
    }
    private var calibrateNext = false
    private var recentBlinkRates: [Double] = []
    private var badPostureStreak = 0
    private var lastNudge: [String: Date] = [:]

    private let burstSeconds: TimeInterval = 8
    private let nudgeCooldown: TimeInterval = 10 * 60

    init() {
        let defaults = UserDefaults.standard
        defaults.register(defaults: ["wellness.interval": 2])
        intervalMinutes = defaults.integer(forKey: "wellness.interval")
        if let data = defaults.data(forKey: "wellness.baseline"),
           let saved = try? JSONDecoder().decode(Baseline.self, from: data) {
            baseline = saved
            calibrated = true
        } else {
            calibrated = false
        }
    }

    // MARK: Enable / disable

    func restoreIfEnabled() {
        if UserDefaults.standard.bool(forKey: "wellness.enabled"),
           AVCaptureDevice.authorizationStatus(for: .video) == .authorized {
            setEnabled(true)
        }
    }

    func setEnabled(_ enabled: Bool) {
        UserDefaults.standard.set(enabled, forKey: "wellness.enabled")
        guard enabled else {
            stop()
            return
        }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            begin()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        if granted { self?.begin() } else { self?.denied = true; self?.isEnabled = false }
                    }
                }
            }
        default:
            denied = true
            isEnabled = false
        }
    }

    private func begin() {
        denied = false
        isEnabled = true
        schedule()
        sampleNow()
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        isEnabled = false
        posture = .unknown
        blinksPerMinute = nil
        recentBlinkRates = []
        badPostureStreak = 0
    }

    private func schedule() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: TimeInterval(intervalMinutes * 60), repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.sampleNow() }
        }
    }

    // MARK: Sampling

    /// Uses the next burst as "my good posture" reference.
    func calibrate() {
        calibrateNext = true
        sampleNow()
    }

    func sampleNow() {
        guard isEnabled || calibrateNext, !isSampling else { return }
        isSampling = true
        sampler.run(duration: burstSeconds) { [weak self] result in
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.handle(result) }
            }
        }
    }

    private func handle(_ result: BurstResult?) {
        isSampling = false
        lastCheck = Date()
        guard let result, result.faceFound else {
            posture = .unknown
            return
        }

        if calibrateNext {
            calibrateNext = false
            let saved = Baseline(centerY: result.medianCenterY, faceWidth: result.medianFaceWidth)
            baseline = saved
            if let data = try? JSONEncoder().encode(saved) {
                UserDefaults.standard.set(data, forKey: "wellness.baseline")
            }
        }
        guard isEnabled else { return }

        evaluatePosture(result)
        evaluateBlinks(result)
    }

    private func evaluatePosture(_ result: BurstResult) {
        let slouchLimit = baseline.map { $0.centerY - 0.10 } ?? 0.30
        let closeLimit = baseline.map { $0.faceWidth * 1.35 } ?? 0.55

        let state: Posture
        if result.medianFaceWidth > closeLimit {
            state = .tooClose
        } else if result.medianCenterY < slouchLimit {
            state = .slouching
        } else {
            state = .good
        }
        posture = state

        // Only nudge after two consecutive bad samples so a quick lean doesn't trigger it.
        badPostureStreak = state == .good ? 0 : badPostureStreak + 1
        guard badPostureStreak >= 2 else { return }

        switch state {
        case .slouching:
            nudge(key: "slouch", title: "Sit up straight",
                  message: "Your head has dropped — roll your shoulders back.", symbol: "figure.stand")
        case .tooClose:
            nudge(key: "close", title: "Too close to the screen",
                  message: "Move back an arm's length to rest your eyes.", symbol: "arrow.left.and.right")
        default:
            break
        }
    }

    private func evaluateBlinks(_ result: BurstResult) {
        recentBlinkRates.append(result.blinksPerMinute)
        if recentBlinkRates.count > 5 { recentBlinkRates.removeFirst() }
        let average = recentBlinkRates.reduce(0, +) / Double(recentBlinkRates.count)
        blinksPerMinute = average

        // Healthy is ~15–20 blinks per minute; staring at screens often drops below 8.
        if recentBlinkRates.count >= 3, average < 8 {
            nudge(key: "blink", title: "Blink more",
                  message: "Low blink rate — look 20 ft away for 20 seconds.", symbol: "eye.trianglebadge.exclamationmark")
        }
    }

    private func nudge(key: String, title: String, message: String, symbol: String) {
        if let last = lastNudge[key], Date().timeIntervalSince(last) < nudgeCooldown { return }
        lastNudge[key] = Date()
        AppModel.shared.postNudge(Nudge(title: title, message: message, symbol: symbol, tint: .yellow))
    }
}
