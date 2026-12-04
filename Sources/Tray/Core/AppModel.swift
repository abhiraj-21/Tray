import SwiftUI
import AppKit

enum NotchLayout: Equatable {
    case collapsed
    case banner
    case expanded
}

enum NotchTab: String, CaseIterable, Identifiable {
    case music, mixer, tasks, calendar, habits, focus, shelf, mirror, apps, health, clean, settings

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .music: return "music.note"
        case .mixer: return "slider.horizontal.3"
        case .tasks: return "checklist"
        case .calendar: return "calendar"
        case .habits: return "bell.badge"
        case .focus: return "timer"
        case .shelf: return "tray.full"
        case .mirror: return "camera"
        case .apps: return "square.grid.2x2"
        case .health: return "eye"
        case .clean: return "hand.raised"
        case .settings: return "gearshape"
        }
    }

    var title: String {
        switch self {
        case .music: return "Music"
        case .mixer: return "Volume Mixer"
        case .tasks: return "Tasks"
        case .calendar: return "Calendar"
        case .habits: return "Habit Nudges"
        case .focus: return "Focus Timer"
        case .shelf: return "File Shelf"
        case .mirror: return "Mirror"
        case .apps: return "App Dock"
        case .health: return "Gaze & Posture"
        case .clean: return "Clean Mode"
        case .settings: return "Settings"
        }
    }

    /// Tabs whose content scrolls horizontally; swipes there must not switch tabs.
    var capturesHorizontalSwipes: Bool {
        self == .shelf || self == .apps
    }
}

struct Nudge: Identifiable, Equatable {
    let id = UUID()
    var title: String
    var message: String
    var symbol: String
    /// When set, shown instead of the SF Symbol.
    var emoji: String?
    var tint: Color = .cyan
    /// Set for habit nudges so the banner can offer snooze.
    var habitID: UUID?
}

enum PetState: Hashable {
    case sleeping, music, focusing, celebrating
}

@MainActor
final class AppModel: ObservableObject {
    static let shared = AppModel()

    static let spring = Animation.spring(response: 0.42, dampingFraction: 0.74)

    // MARK: Window / layout state
    @Published var layout: NotchLayout = .collapsed
    @Published var tab: NotchTab = .music
    @Published var pinned = false
    @Published var nudge: Nudge?
    /// A calendar event waiting for an answer. Unlike a nudge it never times out on its own.
    @Published private(set) var eventPrompt: CalendarEvent?
    @Published var metrics: NotchMetrics = .fallback
    @Published private(set) var celebrateUntil = Date.distantPast
    @Published var isFileDragNearby = false

    // MARK: Services
    let settings = AppSettings()
    let music = MusicController()
    let mixer = AudioMixer()
    let tasks = TasksStore()
    let calendar = CalendarStore()
    let spotify = SpotifyAccount()
    let workMusic = WorkMusic()
    let habits = HabitStore()
    let pomodoro = PomodoroTimer()
    let shelf = ShelfStore()
    let camera = CameraMirror()
    let downloads = DownloadMonitor()
    let wellness = WellnessMonitor()
    let dock = DockStore()
    let clean = CleanModeController()
    let pets = PetStore()

    private var nudgeTask: Task<Void, Never>?

    private init() {}

    // MARK: Lifecycle

    func startServices() {
        music.start()
        pomodoro.onWorkEvent = { [weak self] in self?.workMusic.handle($0) }
        habits.start()
        downloads.start()
        dock.start()
        tasks.start()
        calendar.start()
        wellness.restoreIfEnabled()
    }

    func shutdown() {
        camera.stop()
        wellness.stop()
        clean.stop()
        mixer.shutdown()
    }

    // MARK: Geometry

    /// Width of the side "ears" that hold the pet and status indicator.
    var earWidth: CGFloat {
        (settings.petEnabled || hasRightIndicator) ? NotchGeometry.earWidth : 0
    }

    var hasRightIndicator: Bool {
        clean.isActive || pomodoro.phase != .idle || music.isPlaying
    }

    var collapsedSize: CGSize {
        CGSize(width: metrics.notchWidth + 2 * earWidth + 2 * NotchGeometry.flare,
               height: metrics.notchHeight)
    }

    var currentSize: CGSize { size(for: layout) }

    func size(for layout: NotchLayout) -> CGSize {
        switch layout {
        case .collapsed:
            return collapsedSize
        case .banner:
            var body: CGFloat = 0
            if eventPrompt != nil { body += NotchGeometry.promptBodyHeight }
            if nudge != nil || eventPrompt == nil { body += NotchGeometry.bannerBodyHeight }
            return CGSize(width: max(collapsedSize.width, NotchGeometry.bannerWidth),
                          height: metrics.notchHeight + body)
        case .expanded:
            return CGSize(width: NotchGeometry.expandedWidth,
                          height: metrics.notchHeight + NotchGeometry.expandedBodyHeight)
        }
    }

    // MARK: Expansion

    func expand(tab newTab: NotchTab? = nil, pin: Bool = false) {
        if let newTab { tab = newTab }
        if pin { pinned = true }
        guard layout != .expanded else {
            visibilityChanged()
            return
        }
        withAnimation(Self.spring) { layout = .expanded }
        visibilityChanged()
    }

    func collapse() {
        pinned = false
        guard layout != .collapsed else { return }
        let target: NotchLayout = nudge == nil && eventPrompt == nil ? .collapsed : .banner
        withAnimation(Self.spring) { layout = target }
        visibilityChanged()
    }

    func selectTab(_ newTab: NotchTab) {
        guard newTab != tab else { return }
        withAnimation(.easeInOut(duration: 0.18)) { tab = newTab }
        visibilityChanged()
    }

    func shiftTab(by offset: Int) {
        let all = NotchTab.allCases
        guard let index = all.firstIndex(of: tab) else { return }
        let next = (index + offset + all.count) % all.count
        selectTab(all[next])
    }

    /// Starts/stops tab-specific resources depending on what is on screen.
    func visibilityChanged() {
        let expanded = layout == .expanded
        mixer.setActive(expanded && tab == .mixer)
        if !(expanded && tab == .mirror) { camera.stop() }
        if expanded && tab == .tasks { tasks.reload() }
        if expanded && tab == .calendar { calendar.reload() }
        if expanded && tab == .apps { dock.refresh() }
    }

    // MARK: Swipes

    func handleSwipe(next: Bool, inHeader: Bool) {
        if nudge != nil {
            dismissNudge()
            return
        }
        switch layout {
        case .collapsed, .banner:
            if music.isPlaying { next ? music.nextTrack() : music.previousTrack() }
        case .expanded:
            if inHeader || (tab != .music && !tab.capturesHorizontalSwipes) {
                shiftTab(by: next ? 1 : -1)
            } else if tab == .music && music.section == .nowPlaying {
                next ? music.nextTrack() : music.previousTrack()
            }
        }
    }

    // MARK: Nudges

    func postNudge(_ new: Nudge, duration: TimeInterval = 12) {
        nudge = new
        if layout == .collapsed {
            withAnimation(Self.spring) { layout = .banner }
        }
        playSoundIfEnabled("Tink")
        nudgeTask?.cancel()
        nudgeTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(duration * 1_000_000_000))
            guard !Task.isCancelled else { return }
            self?.dismissNudge()
        }
    }

    func dismissNudge() {
        nudgeTask?.cancel()
        guard nudge != nil else { return }
        withAnimation(Self.spring) {
            nudge = nil
            if layout == .banner && eventPrompt == nil { layout = .collapsed }
        }
    }

    // MARK: Event reminders

    func showEventPrompt(_ event: CalendarEvent?) {
        guard event != eventPrompt else { return }
        let isNew = event != nil && event?.id != eventPrompt?.id
        withAnimation(Self.spring) {
            eventPrompt = event
            if event != nil, layout == .collapsed { layout = .banner }
            if event == nil, nudge == nil, layout == .banner { layout = .collapsed }
        }
        if isNew { playSoundIfEnabled("Ping") }
    }

    // MARK: Pet

    func celebrate() {
        celebrateUntil = Date().addingTimeInterval(3.2)
        playSoundIfEnabled("Glass")
    }

    func petState(at date: Date) -> PetState {
        if date < celebrateUntil { return .celebrating }
        if pomodoro.phase == .work && pomodoro.isRunning { return .focusing }
        if music.isPlaying { return .music }
        return .sleeping
    }

    func playSoundIfEnabled(_ name: String) {
        guard settings.playSounds else { return }
        NSSound(named: NSSound.Name(name))?.play()
    }
}
