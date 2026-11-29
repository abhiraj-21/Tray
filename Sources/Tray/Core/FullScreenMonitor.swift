import AppKit
import CoreGraphics

/// Detects when another app is showing a native full-screen window on the notch display.
@MainActor
final class FullScreenMonitor {
    var onChange: ((Bool) -> Void)?

    private var timer: Timer?
    private var lastValue = false

    func start() {
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.activeSpaceDidChangeNotification,
                     NSWorkspace.didActivateApplicationNotification] {
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.check() }
            }
        }
        timer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.check() }
        }
        check()
    }

    private func check() {
        let value = isAnotherAppFullScreen()
        guard value != lastValue else { return }
        lastValue = value
        onChange?(value)
    }

    private func isAnotherAppFullScreen() -> Bool {
        let screen = NotchMetrics.targetScreen()
        let frame = screen.frame

        // CG coordinates have their origin at the top-left of the primary display.
        let primaryHeight = NSScreen.screens.first?.frame.height ?? frame.height
        let cgOriginY = primaryHeight - frame.maxY

        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else {
            return false
        }
        let ownPID = ProcessInfo.processInfo.processIdentifier

        for window in list {
            guard let layer = window[kCGWindowLayer as String] as? Int, layer == 0,
                  let pid = window[kCGWindowOwnerPID as String] as? Int32, pid != ownPID,
                  let boundsDict = window[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: boundsDict) else { continue }

            // Native full screen covers the whole display, menu bar included. A merely maximized
            // window starts below the menu bar (minY > 0), so it must not count.
            let coversDisplay = bounds.width >= frame.width - 1 && bounds.height >= frame.height - 1
            let anchored = abs(bounds.minX - frame.minX) < 2 && abs(bounds.minY - cgOriginY) < 2
            if coversDisplay && anchored { return true }
        }
        return false
    }
}
