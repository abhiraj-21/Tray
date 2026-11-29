import AppKit
import ApplicationServices
import CoreGraphics

/// Keyboard & trackpad cleaning lock.
///
/// A global `CGEventTap` swallows every input event while active. The lock always ends when the
/// countdown finishes, or earlier by holding **⌃ ⌥ ⌘ + Esc** for two seconds.
@MainActor
final class CleanModeController: ObservableObject {
    static let unlockHoldSeconds: TimeInterval = 2

    @Published private(set) var isActive = false
    @Published private(set) var secondsLeft = 0
    @Published private(set) var unlockProgress: Double = 0
    @Published private(set) var needsAccessibility = false
    @Published var durationSeconds: Int {
        didSet { UserDefaults.standard.set(durationSeconds, forKey: "clean.duration") }
    }

    private var tap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var countdown: Timer?
    private var deadline = Date()
    private var holdStart: Date?

    init() {
        UserDefaults.standard.register(defaults: ["clean.duration": 30])
        durationSeconds = UserDefaults.standard.integer(forKey: "clean.duration")
    }

    // MARK: Start / stop

    func start() {
        guard !isActive else { return }

        // An active (event-swallowing) tap needs the Accessibility permission.
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        guard AXIsProcessTrustedWithOptions(options) else {
            needsAccessibility = true
            return
        }
        needsAccessibility = false

        let userInfo = Unmanaged.passUnretained(self).toOpaque()
        guard let tap = CGEvent.tapCreate(tap: .cghidEventTap,
                                          place: .headInsertEventTap,
                                          options: .defaultTap,
                                          eventsOfInterest: CGEventMask.max,
                                          callback: cleanModeCallback,
                                          userInfo: userInfo) else {
            needsAccessibility = true
            return
        }
        self.tap = tap
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        runLoopSource = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)

        deadline = Date().addingTimeInterval(TimeInterval(durationSeconds))
        secondsLeft = durationSeconds
        unlockProgress = 0
        holdStart = nil
        isActive = true

        AppModel.shared.collapse()

        countdown = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }

    func stop() {
        countdown?.invalidate()
        countdown = nil
        if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
        if let runLoopSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .commonModes) }
        if let tap { CFMachPortInvalidate(tap) }
        tap = nil
        runLoopSource = nil
        holdStart = nil
        unlockProgress = 0
        if isActive {
            isActive = false
            AppModel.shared.playSoundIfEnabled("Glass")
        }
    }

    private func tick() {
        let remaining = Int(ceil(deadline.timeIntervalSinceNow))
        secondsLeft = max(0, remaining)
        if remaining <= 0 { stop() }
    }

    // MARK: Event handling

    /// Returns `true` if the event must be swallowed.
    fileprivate func shouldSwallow(type: CGEventType, event: CGEvent) -> Bool {
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return false
        case .keyDown:
            checkUnlockCombo(event)
        case .keyUp:
            holdStart = nil
            unlockProgress = 0
        case .flagsChanged:
            if !Self.hasUnlockModifiers(event.flags) {
                holdStart = nil
                unlockProgress = 0
            }
        default:
            break
        }
        return true
    }

    private static func hasUnlockModifiers(_ flags: CGEventFlags) -> Bool {
        flags.contains(.maskControl) && flags.contains(.maskAlternate) && flags.contains(.maskCommand)
    }

    private func checkUnlockCombo(_ event: CGEvent) {
        let escapeKey: Int64 = 53
        guard event.getIntegerValueField(.keyboardEventKeycode) == escapeKey,
              Self.hasUnlockModifiers(event.flags) else {
            holdStart = nil
            unlockProgress = 0
            return
        }
        let start = holdStart ?? Date()
        holdStart = start
        let held = Date().timeIntervalSince(start)
        unlockProgress = min(1, held / Self.unlockHoldSeconds)
        if held >= Self.unlockHoldSeconds {
            // Defer so the tap isn't torn down from inside its own callback.
            DispatchQueue.main.async { MainActor.assumeIsolated { self.stop() } }
        }
    }
}

private func cleanModeCallback(proxy: CGEventTapProxy,
                               type: CGEventType,
                               event: CGEvent,
                               userInfo: UnsafeMutableRawPointer?) -> Unmanaged<CGEvent>? {
    guard let userInfo else { return Unmanaged.passUnretained(event) }
    let controller = Unmanaged<CleanModeController>.fromOpaque(userInfo).takeUnretainedValue()
    let swallow = MainActor.assumeIsolated { controller.shouldSwallow(type: type, event: event) }
    return swallow ? nil : Unmanaged.passUnretained(event)
}
