import SwiftUI

/// Root SwiftUI view: the animated notch silhouette and everything inside it.
struct NotchRootView: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject private var settings = AppModel.shared.settings
    @ObservedObject private var music = AppModel.shared.music
    @ObservedObject private var pomodoro = AppModel.shared.pomodoro
    @ObservedObject private var clean = AppModel.shared.clean
    @ObservedObject private var downloads = AppModel.shared.downloads

    var body: some View {
        let size = model.currentSize
        let expanded = model.layout == .expanded
        let shape = NotchShape(topRadius: expanded ? 14 : NotchGeometry.flare,
                               bottomRadius: expanded ? 28 : 12)

        ZStack(alignment: .top) {
            shape.fill(Color.black)

            Group {
                switch model.layout {
                case .collapsed:
                    CollapsedView()
                        .transition(.opacity)
                case .banner:
                    BannerView()
                        .transition(.opacity)
                case .expanded:
                    ExpandedView()
                        .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .top)))
                }
            }
            .frame(width: size.width, height: size.height, alignment: .top)
            .clipShape(shape)

            if downloads.isActive {
                DownloadEdgeProgress(topRadius: shape.topRadius, bottomRadius: shape.bottomRadius)
                    .frame(width: size.width, height: size.height)
                    .transition(.opacity)
            }

            if model.isFileDragNearby {
                shape.stroke(Color.cyan.opacity(0.9), lineWidth: 2)
                    .shadow(color: .cyan, radius: 6)
                    .allowsHitTesting(false)
            }
        }
        .frame(width: size.width, height: size.height, alignment: .top)
        .shadow(color: .black.opacity(expanded ? 0.45 : 0), radius: 14, y: 6)
        .contentShape(shape)
        .onTapGesture {
            if model.layout == .collapsed { model.expand(pin: true) }
        }
        .foregroundStyle(.white)
        .animation(AppModel.spring, value: size)
        .animation(AppModel.spring, value: model.layout)
        .frame(width: NotchGeometry.windowSize.width,
               height: NotchGeometry.windowSize.height,
               alignment: .top)
        .ignoresSafeArea()
        .preferredColorScheme(.dark)
    }
}

// MARK: - Collapsed

struct CollapsedView: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject private var pomodoro = AppModel.shared.pomodoro
    @ObservedObject private var music = AppModel.shared.music
    @ObservedObject private var clean = AppModel.shared.clean
    @ObservedObject private var settings = AppModel.shared.settings

    var body: some View {
        HStack(spacing: 0) {
            Group {
                if settings.petEnabled {
                    PetView()
                        .frame(width: 34, height: 26)
                } else {
                    Color.clear
                }
            }
            .frame(width: model.earWidth)

            Spacer(minLength: model.metrics.notchWidth)

            indicator
                .frame(width: model.earWidth)
        }
        .padding(.horizontal, NotchGeometry.flare + 2)
        .frame(height: model.metrics.notchHeight, alignment: .center)
    }

    @ViewBuilder
    private var indicator: some View {
        if clean.isActive {
            HStack(spacing: 3) {
                Image(systemName: "hand.raised.fill").font(.system(size: 10))
                Text("\(clean.secondsLeft)").font(.system(size: 10, weight: .semibold).monospacedDigit())
            }
            .foregroundStyle(.orange)
        } else if pomodoro.phase != .idle {
            ZStack {
                Circle().stroke(Color.white.opacity(0.18), lineWidth: 2.5)
                Circle()
                    .trim(from: 0, to: pomodoro.progress)
                    .stroke(pomodoro.phase == .work ? Color.red : Color.green,
                            style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            .frame(width: 16, height: 16)
            .opacity(pomodoro.isRunning ? 1 : 0.5)
        } else if music.isPlaying {
            EqualizerBars()
                .frame(width: 16, height: 14)
        } else {
            Color.clear
        }
    }
}

struct EqualizerBars: View {
    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 20)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            HStack(alignment: .bottom, spacing: 2) {
                ForEach(0..<4, id: \.self) { i in
                    let phase = abs(sin(t * (3.0 + Double(i) * 0.9) + Double(i)))
                    Capsule()
                        .fill(Color.pink)
                        .frame(width: 2.5, height: 3 + 11 * phase)
                }
            }
            .frame(maxHeight: .infinity, alignment: .bottom)
        }
    }
}

// MARK: - Banner

struct BannerView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            Spacer().frame(height: model.metrics.notchHeight)
            if let event = model.eventPrompt {
                EventPromptCard(event: event, compact: false)
                    .padding(.horizontal, 22)
                    .padding(.bottom, 8)
            }
            if let nudge = model.nudge {
                NudgeStrip(nudge: nudge, compact: false)
                    .padding(.horizontal, 22)
                    .padding(.bottom, 8)
                    .contentShape(Rectangle())
                    .onTapGesture { model.dismissNudge() }
            }
        }
    }
}

struct NudgeStrip: View {
    @EnvironmentObject var model: AppModel
    let nudge: Nudge
    let compact: Bool

    var body: some View {
        HStack(spacing: 10) {
            Group {
                if let emoji = nudge.emoji {
                    Text(emoji).font(.system(size: 22))
                } else {
                    Image(systemName: nudge.symbol)
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(nudge.tint)
                }
            }
            .frame(width: 28)
            VStack(alignment: .leading, spacing: 1) {
                Text(nudge.title).font(.system(size: 13, weight: .semibold))
                Text(nudge.message)
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.65))
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            if let habitID = nudge.habitID {
                SnoozeButtons(habitID: habitID)
            }
            Button {
                model.dismissNudge()
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(.white.opacity(0.5))
            }
            .buttonStyle(.plain)
            .help("Dismiss (or swipe)")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, compact ? 6 : 8)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.white.opacity(0.1)))
    }
}

// MARK: - Download progress

/// Determinate download progress drawn on the notch outline: the bottom edge (and its bottom rounded
/// corners) is highlighted from the far left up to `progress`, so 0% highlights nothing, 50% highlights
/// the left half and 100% the whole edge. No text. When no size is known the faint track is shown without
/// any highlight or animation. The stroke fades out when the download finishes or is cancelled.
struct DownloadEdgeProgress: View {
    let topRadius: CGFloat
    let bottomRadius: CGFloat
    @ObservedObject private var downloads = AppModel.shared.downloads

    private let lineWidth: CGFloat = 2.5

    private var edge: NotchBottomEdge {
        NotchBottomEdge(topRadius: topRadius, bottomRadius: bottomRadius, inset: lineWidth / 2)
    }

    var body: some View {
        let progress = min(1, max(0, downloads.progress ?? 0))

        ZStack {
            // Faint track marking the full length ("100%").
            edge.stroke(Color.white.opacity(0.14), style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))

            if progress > 0.001 {
                // The start stays anchored at the far left; only the end follows the download.
                edge.trim(from: 0, to: progress)
                    .stroke(LinearGradient(colors: [.cyan, .blue], startPoint: .leading, endPoint: .trailing),
                            style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                    .shadow(color: .cyan.opacity(0.9), radius: 3)
                    .shadow(color: .blue.opacity(0.6), radius: 7)
                    .animation(.linear(duration: 0.4), value: progress)
            }
        }
        .animation(.easeOut(duration: 0.35), value: downloads.isActive)
        .allowsHitTesting(false)
    }
}

/// "Remind me again in…" buttons shown on habit nudges.
struct SnoozeButtons: View {
    let habitID: UUID
    @EnvironmentObject var model: AppModel

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "zzz")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.white.opacity(0.55))
            ForEach(HabitStore.snoozeOptions, id: \.minutes) { option in
                Button {
                    model.habits.snooze(habitID, minutes: option.minutes)
                    model.dismissNudge()
                } label: {
                    Text(option.label)
                        .font(.system(size: 10, weight: .semibold))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(Color.white.opacity(0.14)))
                }
                .buttonStyle(.plain)
                .help("Snooze for \(option.label)")
            }
        }
    }
}
