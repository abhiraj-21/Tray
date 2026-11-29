import SwiftUI

struct CleanView: View {
    @ObservedObject var clean: CleanModeController

    var body: some View {
        HStack(spacing: 26) {
            ZStack {
                Circle().stroke(Color.white.opacity(0.12), lineWidth: 8)
                Circle()
                    .trim(from: 0, to: clean.isActive
                          ? CGFloat(clean.secondsLeft) / CGFloat(max(1, clean.durationSeconds)) : 1)
                    .stroke(Color.orange, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.linear(duration: 0.25), value: clean.secondsLeft)
                VStack(spacing: 2) {
                    Image(systemName: clean.isActive ? "lock.fill" : "sparkles")
                        .font(.system(size: 20))
                    Text(clean.isActive ? "\(clean.secondsLeft)s" : "\(clean.durationSeconds)s")
                        .font(.system(size: 22, weight: .semibold, design: .rounded).monospacedDigit())
                }
            }
            .frame(width: 130, height: 130)

            VStack(alignment: .leading, spacing: 10) {
                Text(clean.isActive ? "Inputs are locked — wipe away" : "Clean Mode")
                    .font(.system(size: 16, weight: .bold))
                Text("Blocks the keyboard, trackpad and mouse so you can wipe down your MacBook without pressing anything.")
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.6))
                    .fixedSize(horizontal: false, vertical: true)

                if clean.isActive {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Hold ⌃ ⌥ ⌘ + Esc for 2 s to unlock early")
                            .font(.system(size: 11, weight: .medium))
                        ProgressView(value: clean.unlockProgress)
                            .tint(.orange)
                    }
                    .card()
                } else {
                    HStack(spacing: 10) {
                        Picker("", selection: $clean.durationSeconds) {
                            Text("15 s").tag(15)
                            Text("30 s").tag(30)
                            Text("60 s").tag(60)
                            Text("2 min").tag(120)
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .frame(width: 200)

                        Button("Start") { clean.start() }
                            .buttonStyle(PillButtonStyle(tint: .orange, filled: true))
                    }
                }

                if clean.needsAccessibility {
                    Label("Grant Accessibility access in System Settings → Privacy & Security → Accessibility, then try again.",
                          systemImage: "lock.shield")
                        .font(.system(size: 11))
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: 300, alignment: .leading)
        }
    }
}
