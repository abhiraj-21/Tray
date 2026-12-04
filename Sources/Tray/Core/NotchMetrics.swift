import AppKit

/// Geometry of the notch (or the fallback pill on displays without one).
struct NotchMetrics: Equatable {
    var hasNotch: Bool
    var notchWidth: CGFloat
    var notchHeight: CGFloat

    static let fallback = NotchMetrics(hasNotch: false, notchWidth: 180, notchHeight: 26)

    static func detect(for screen: NSScreen) -> NotchMetrics {
        let top = screen.safeAreaInsets.top
        guard top > 0 else { return .fallback }

        var width: CGFloat = 190
        if let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea {
            width = screen.frame.width - left.width - right.width
        }
        return NotchMetrics(hasNotch: true, notchWidth: width, notchHeight: top)
    }

    /// Prefers the built-in display with a notch, then the main display.
    @MainActor
    static func targetScreen() -> NSScreen {
        NSScreen.screens.first { $0.safeAreaInsets.top > 0 }
            ?? NSScreen.main
            ?? NSScreen.screens[0]
    }
}

enum NotchGeometry {
    /// Fixed size of the overlay window. The visible shape animates inside it.
    static let windowSize = CGSize(width: 680, height: 340)
    static let expandedWidth: CGFloat = 620
    static let expandedBodyHeight: CGFloat = 262
    static let bannerWidth: CGFloat = 400
    static let bannerBodyHeight: CGFloat = 50
    /// Banner space for a calendar reminder and its three buttons.
    static let promptBodyHeight: CGFloat = 88
    static let earWidth: CGFloat = 42
    /// Horizontal flare at the top corners of the notch silhouette.
    static let flare: CGFloat = 6
}
