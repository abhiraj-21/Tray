import AppKit
import SwiftUI

/// Owns the notch panel: positioning, hover/click expansion and trackpad swipes.
///
/// The panel has a fixed size large enough for the expanded UI. SwiftUI animates the
/// visible silhouette inside it, and `ignoresMouseEvents` is toggled so the transparent
/// remainder never blocks clicks on windows underneath.
@MainActor
final class NotchWindowController: NSObject {
    private let model: AppModel
    private let panel: NotchPanel
    private let hostView: DropHostingView<AnyView>
    private let fullScreen = FullScreenMonitor()

    private var monitors: [Any] = []
    private var expandTask: Task<Void, Never>?
    private var collapseTask: Task<Void, Never>?
    private var hiddenForFullScreen = false

    // Scroll gesture accumulation
    private var swipeAccumulator = CGPoint.zero
    private var swipeFired = false

    init(model: AppModel) {
        self.model = model

        panel = NotchPanel(contentRect: CGRect(origin: .zero, size: NotchGeometry.windowSize),
                           styleMask: [.borderless, .nonactivatingPanel],
                           backing: .buffered,
                           defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.isMovable = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        panel.ignoresMouseEvents = true

        let root = AnyView(NotchRootView().environmentObject(model))
        hostView = DropHostingView(rootView: root)
        hostView.sizingOptions = []
        hostView.ignoredFolder = AppPaths.shelf
        panel.contentView = hostView

        super.init()

        hostView.onFilesDropped = { [weak self] urls in
            self?.model.shelf.add(urls: urls)
            self?.model.expand(tab: .shelf)
            self?.model.isFileDragNearby = false
        }
        hostView.onDragStateChanged = { [weak self] entered in
            guard let self else { return }
            if entered { self.model.expand(tab: .shelf) }
        }

        updateGeometry()
        installMonitors()

        NotificationCenter.default.addObserver(
            self, selector: #selector(screensChanged),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)

        fullScreen.onChange = { [weak self] active in
            self?.setFullScreenActive(active)
        }
        fullScreen.start()
    }

    func show() {
        panel.orderFrontRegardless()
    }

    // MARK: - Geometry

    @objc private func screensChanged() {
        updateGeometry()
    }

    private func updateGeometry() {
        let screen = NotchMetrics.targetScreen()
        model.metrics = NotchMetrics.detect(for: screen)
        let size = NotchGeometry.windowSize
        let origin = CGPoint(x: screen.frame.midX - size.width / 2,
                             y: screen.frame.maxY - size.height)
        panel.setFrame(CGRect(origin: origin, size: size), display: true)
    }

    /// Visible silhouette in screen coordinates for the given layout.
    private func visibleRect(for layout: NotchLayout) -> CGRect {
        let screen = NotchMetrics.targetScreen()
        let size = model.size(for: layout)
        return CGRect(x: screen.frame.midX - size.width / 2,
                      y: screen.frame.maxY - size.height,
                      width: size.width, height: size.height)
    }

    // MARK: - Full screen

    private func setFullScreenActive(_ active: Bool) {
        let shouldHide = active && model.settings.hideInFullScreen
        guard shouldHide != hiddenForFullScreen else { return }
        hiddenForFullScreen = shouldHide
        if shouldHide {
            model.camera.stop()
            model.collapse()
            panel.orderOut(nil)
        } else {
            panel.orderFrontRegardless()
        }
    }

    // MARK: - Mouse + gesture monitoring

    private func installMonitors() {
        let mouseMask: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged, .leftMouseDown, .leftMouseUp]

        if let global = NSEvent.addGlobalMonitorForEvents(matching: mouseMask, handler: { [weak self] event in
            let type = event.type
            MainActor.assumeIsolated { self?.mouseActivity(type) }
        }) {
            monitors.append(global)
        }

        if let local = NSEvent.addLocalMonitorForEvents(matching: mouseMask, handler: { [weak self] event in
            let type = event.type
            MainActor.assumeIsolated { self?.mouseActivity(type) }
            return event
        }) {
            monitors.append(local)
        }

        if let scroll = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel, handler: { [weak self] event in
            guard let self else { return event }
            let sample = ScrollSample(event: event, panel: self.panel)
            let consumed = MainActor.assumeIsolated { self.handleScroll(sample) }
            return consumed ? nil : event
        }) {
            monitors.append(scroll)
        }
    }

    private func mouseActivity(_ type: NSEvent.EventType) {
        guard !hiddenForFullScreen else { return }
        let point = NSEvent.mouseLocation
        let visible = visibleRect(for: model.layout)

        // A file drag is in progress when the drag pasteboard holds file URLs.
        let draggingFiles = type == .leftMouseDragged && dragPasteboardHasFiles()
        let dragZone = visibleRect(for: .collapsed).insetBy(dx: -50, dy: -30)
        if draggingFiles && dragZone.contains(point) {
            panel.ignoresMouseEvents = false
            model.isFileDragNearby = true
            return
        }
        if type == .leftMouseUp { model.isFileDragNearby = false }

        let hit = visible.insetBy(dx: -4, dy: -4)
        let inside = hit.contains(point) || NSPointInRect(point, hit.union(topStrip(for: visible)))

        if panel.ignoresMouseEvents == inside { panel.ignoresMouseEvents = !inside }

        if type == .leftMouseDown, !inside, model.layout == .expanded, !model.clean.isActive {
            model.collapse()
            return
        }

        if inside {
            collapseTask?.cancel()
            // Hovering must not expand over an event reminder, or its buttons would move away.
            let answering = model.layout == .banner && model.eventPrompt != nil
            guard model.layout != .expanded, model.settings.hoverToExpand, !model.clean.isActive,
                  !answering else { return }
            if expandTask == nil {
                expandTask = Task { [weak self] in
                    try? await Task.sleep(nanoseconds: 140_000_000)
                    guard !Task.isCancelled, let self else { return }
                    self.expandTask = nil
                    self.model.expand()
                }
            }
        } else {
            expandTask?.cancel()
            expandTask = nil
            guard model.layout == .expanded, !model.pinned, !isEditingText else { return }
            if collapseTask == nil || collapseTask?.isCancelled == true {
                collapseTask = Task { [weak self] in
                    try? await Task.sleep(nanoseconds: 380_000_000)
                    guard !Task.isCancelled, let self else { return }
                    self.collapseTask = nil
                    if !self.model.pinned, !self.isEditingText { self.model.collapse() }
                }
            }
        }
    }

    /// True while a text field in the panel has focus (e.g. typing a to-do or an emoji).
    private var isEditingText: Bool {
        panel.isKeyWindow && panel.firstResponder is NSTextView
    }

    /// Mouse pushed against the very top edge of the screen counts as "on the notch".
    private func topStrip(for rect: CGRect) -> CGRect {
        CGRect(x: rect.minX, y: rect.maxY - 2, width: rect.width, height: 8)
    }

    private func dragPasteboardHasFiles() -> Bool {
        let options: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true]
        return NSPasteboard(name: .drag).canReadObject(forClasses: [NSURL.self], options: options)
    }

    /// Returns `true` when the event was consumed as a swipe.
    private func handleScroll(_ event: ScrollSample) -> Bool {
        guard event.overPanel, event.isPrecise else { return false }

        if event.phase == .began || event.phase == .mayBegin {
            swipeAccumulator = .zero
            swipeFired = false
        }
        // Ignore inertia after the fingers lift.
        guard event.momentumPhase.isEmpty else { return swipeFired }

        swipeAccumulator.x += event.deltaX
        swipeAccumulator.y += event.deltaY

        defer {
            if event.phase == .ended || event.phase == .cancelled {
                swipeAccumulator = .zero
                swipeFired = false
            }
        }

        if swipeFired { return true }

        let dx = swipeAccumulator.x
        let dy = swipeAccumulator.y
        guard abs(dx) > 55, abs(dx) > abs(dy) * 1.6 else { return false }

        swipeFired = true
        // Fingers moving left (negative delta) means "next".
        let headerHeight = model.metrics.notchHeight + 12
        let inHeader = event.locationY > NotchGeometry.windowSize.height - headerHeight
        model.handleSwipe(next: dx < 0, inHeader: inHeader)
        return true
    }
}

/// Plain-value snapshot of a scroll event so it can cross into main-actor code.
private struct ScrollSample {
    let overPanel: Bool
    let isPrecise: Bool
    let phase: NSEvent.Phase
    let momentumPhase: NSEvent.Phase
    let deltaX: CGFloat
    let deltaY: CGFloat
    let locationY: CGFloat

    init(event: NSEvent, panel: NSWindow) {
        overPanel = event.window === panel
        isPrecise = event.hasPreciseScrollingDeltas
        phase = event.phase
        momentumPhase = event.momentumPhase
        deltaX = event.scrollingDeltaX
        deltaY = event.scrollingDeltaY
        locationY = event.locationInWindow.y
    }
}
