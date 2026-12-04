import SwiftUI

struct PomodoroView: View {
    @ObservedObject var timer: PomodoroTimer

    private var tint: Color { timer.phase == .rest ? .green : .red }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(spacing: 12) {
                ring
                HStack(spacing: 8) {
                    Button(timer.isRunning ? "Pause" : (timer.phase == .idle ? "Start" : "Resume")) {
                        timer.toggle()
                    }
                    .buttonStyle(PillButtonStyle(tint: tint, filled: true))

                    Button(timer.sessionTitle == nil ? "Reset" : "End") { timer.reset() }
                        .buttonStyle(PillButtonStyle())
                        .disabled(timer.phase == .idle)
                }
                .fixedSize()
            }
            .frame(width: 144)
            .frame(maxHeight: .infinity)

            VStack(alignment: .leading, spacing: 10) {
                VStack(alignment: .leading, spacing: 8) {
                    stepper("Work", value: $timer.workMinutes, range: 1...240)
                    stepper("Rest", value: $timer.restMinutes, range: 1...120)
                }
                .card()

                if let title = timer.sessionTitle {
                    Label(title, systemImage: "calendar")
                        .font(.system(size: 12, weight: .semibold))
                        .lineLimit(1)
                        .frame(maxWidth: 210, alignment: .leading)
                }

                Text("Sessions completed: \(timer.completedSessions)")
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.5))
            }
            .frame(maxHeight: .infinity)

            WorkMusicCard()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var ring: some View {
        ZStack {
            Circle().stroke(Color.white.opacity(0.12), lineWidth: 9)
            Circle()
                .trim(from: 0, to: timer.phase == .idle ? 0 : timer.progress)
                .stroke(tint, style: StrokeStyle(lineWidth: 9, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.linear(duration: 0.25), value: timer.progress)
            VStack(spacing: 2) {
                Text(timer.timeString)
                    .font(.system(size: 26, weight: .semibold, design: .rounded).monospacedDigit())
                Text(label)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.white.opacity(0.55))
                    .textCase(.uppercase)
            }
        }
        .frame(width: 130, height: 130)
    }

    private var label: String {
        switch timer.phase {
        case .idle: return "Ready"
        case .work: return timer.isRunning ? "Focus" : "Paused"
        case .rest: return timer.isRunning ? "Rest" : "Paused"
        }
    }

    private func stepper(_ name: String, value: Binding<Int>, range: ClosedRange<Int>) -> some View {
        HStack(spacing: 6) {
            Text(name).font(.system(size: 12))
            Spacer()
            MinutesField(value: value, range: range)
            Text("min")
                .font(.system(size: 12))
                .foregroundStyle(.white.opacity(0.7))
            Stepper("", value: value, in: range)
                .labelsHidden()
        }
        .frame(width: 210)
        .disabled(timer.isRunning)
        .onChange(of: value.wrappedValue) { _, _ in timer.durationsChanged() }
    }
}

/// Editable minutes field: type any value, committed (and clamped) on Return or when focus leaves.
private struct MinutesField: View {
    @Binding var value: Int
    let range: ClosedRange<Int>

    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        TextField("", text: $text)
            .textFieldStyle(.plain)
            .multilineTextAlignment(.trailing)
            .font(.system(size: 12).monospacedDigit())
            .frame(width: 36)
            .padding(.vertical, 3)
            .padding(.horizontal, 5)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(Color.white.opacity(focused ? 0.18 : 0.08)))
            .focused($focused)
            .onAppear { text = String(value) }
            .onSubmit { commit() }
            .onChange(of: focused) { _, isFocused in if !isFocused { commit() } }
            .onChange(of: value) { _, newValue in if !focused { text = String(newValue) } }
            .onChange(of: text) { _, newText in
                let digits = newText.filter(\.isNumber)
                if digits != newText { text = String(digits.prefix(3)) }
            }
    }

    private func commit() {
        if let typed = Int(text) {
            value = min(range.upperBound, max(range.lowerBound, typed))
        }
        text = String(value)
    }
}
