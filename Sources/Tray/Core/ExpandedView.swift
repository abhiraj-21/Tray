import SwiftUI

/// Expanded panel: tab bar (wrapped around the hardware notch) and the active tab.
struct ExpandedView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            tabBar
                .frame(height: model.metrics.notchHeight)
                .padding(.horizontal, NotchGeometry.flare + 8)

            if let event = model.eventPrompt {
                EventPromptCard(event: event, compact: true)
                    .padding(.horizontal, 22)
                    .padding(.top, 2)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }

            if let nudge = model.nudge {
                NudgeStrip(nudge: nudge, compact: true)
                    .padding(.horizontal, 22)
                    .padding(.top, 2)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }

            content
                .padding(.horizontal, 22)
                .padding(.top, 6)
                .padding(.bottom, 14)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .id(model.tab)
                .transition(.opacity)
        }
        .foregroundStyle(.white)
    }

    // MARK: Tab bar

    @ViewBuilder
    private var tabBar: some View {
        let tabs = NotchTab.allCases
        if model.metrics.hasNotch {
            // Icons sit on either side of the hardware notch.
            let split = (tabs.count + 1) / 2
            HStack(spacing: 0) {
                tabRow(Array(tabs[..<split]))
                Spacer(minLength: model.metrics.notchWidth + 8)
                tabRow(Array(tabs[split...]))
            }
        } else {
            HStack { Spacer(); tabRow(tabs); Spacer() }
        }
    }

    private func tabRow(_ tabs: [NotchTab]) -> some View {
        HStack(spacing: 2) {
            ForEach(tabs) { tab in
                TabButton(tab: tab, selected: model.tab == tab) {
                    model.selectTab(tab)
                }
            }
        }
    }

    // MARK: Content

    @ViewBuilder
    private var content: some View {
        switch model.tab {
        case .music: MusicView(music: model.music)
        case .mixer: MixerView(mixer: model.mixer)
        case .tasks: TasksView(store: model.tasks)
        case .calendar: CalendarView(store: model.calendar)
        case .habits: HabitsView(store: model.habits)
        case .focus: PomodoroView(timer: model.pomodoro)
        case .shelf: ShelfView(shelf: model.shelf)
        case .mirror: MirrorView(camera: model.camera)
        case .apps: AppDockView(dock: model.dock)
        case .health: WellnessView(monitor: model.wellness)
        case .clean: CleanView(clean: model.clean)
        case .settings: SettingsView()
        }
    }
}

struct TabButton: View {
    let tab: NotchTab
    let selected: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: tab.symbol)
                .font(.system(size: 13, weight: .medium))
                .frame(width: 30, height: 26)
                .foregroundStyle(selected ? Color.white : Color.white.opacity(hovering ? 0.85 : 0.5))
                .background(
                    Capsule().fill(Color.white.opacity(selected ? 0.18 : (hovering ? 0.08 : 0)))
                )
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(tab.title)
    }
}

// MARK: - Shared styling

struct CardStyle: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.white.opacity(0.08)))
    }
}

extension View {
    func card() -> some View { modifier(CardStyle()) }
}

struct PillButtonStyle: ButtonStyle {
    var tint: Color = .white
    var filled = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .semibold))
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .foregroundStyle(filled ? Color.black : tint)
            .background(Capsule().fill(filled ? tint : tint.opacity(0.16)))
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

struct EmptyState: View {
    let symbol: String
    let text: String
    var fill = true

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: symbol).font(.system(size: 22)).foregroundStyle(.white.opacity(0.4))
            Text(text)
                .font(.system(size: 12))
                .foregroundStyle(.white.opacity(0.5))
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: fill ? .infinity : nil)
    }
}

/// Vertical scrolling list. (`--snapshot` renders without the scroll view, which offscreen rendering can't draw.)
struct ScrollingList<Content: View>: View {
    var spacing: CGFloat = 3
    @ViewBuilder let content: Content
    private static var isSnapshot: Bool { CommandLine.arguments.contains("--snapshot") }

    var body: some View {
        if Self.isSnapshot {
            VStack(spacing: spacing) { content; Spacer(minLength: 0) }
        } else {
            ScrollView(showsIndicators: false) {
                LazyVStack(spacing: spacing) { content }
            }
        }
    }
}
