import SwiftUI

struct PomodoroView: View {
    @ObservedObject var timer: PomodoroTimer

    private var tint: Color { timer.phase == .rest ? .green : .red }

    var body: some View {
        HStack(spacing: 28) {
            ZStack {
                Circle().stroke(Color.white.opacity(0.12), lineWidth: 9)
                Circle()
                    .trim(from: 0, to: timer.phase == .idle ? 0 : timer.progress)
                    .stroke(tint, style: StrokeStyle(lineWidth: 9, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.linear(duration: 0.25), value: timer.progress)
                VStack(spacing: 2) {
                    Text(timer.timeString)
                        .font(.system(size: 30, weight: .semibold, design: .rounded).monospacedDigit())
                    Text(label)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.white.opacity(0.55))
                        .textCase(.uppercase)
                }
            }
            .frame(width: 150, height: 150)

            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 10) {
                    Button(timer.isRunning ? "Pause" : (timer.phase == .idle ? "Start" : "Resume")) {
                        timer.toggle()
                    }
                    .buttonStyle(PillButtonStyle(tint: tint, filled: true))

                    Button("Reset") { timer.reset() }
                        .buttonStyle(PillButtonStyle())
                        .disabled(timer.phase == .idle)
                }

                VStack(alignment: .leading, spacing: 8) {
                    stepper("Work", value: $timer.workMinutes, range: 1...120)
                    stepper("Rest", value: $timer.restMinutes, range: 1...60)
                }
                .card()

                Text("Sessions completed: \(timer.completedSessions)")
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.5))
            }
        }
    }

    private var label: String {
        switch timer.phase {
        case .idle: return "Ready"
        case .work: return timer.isRunning ? "Focus" : "Paused"
        case .rest: return timer.isRunning ? "Rest" : "Paused"
        }
    }

    private func stepper(_ name: String, value: Binding<Int>, range: ClosedRange<Int>) -> some View {
        Stepper(value: value, in: range) {
            HStack {
                Text(name).font(.system(size: 12))
                Spacer()
                Text("\(value.wrappedValue) min")
                    .font(.system(size: 12).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.7))
            }
        }
        .frame(width: 190)
        .disabled(timer.isRunning)
        .onChange(of: value.wrappedValue) { _, _ in timer.durationsChanged() }
    }
}
