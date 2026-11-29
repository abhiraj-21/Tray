import SwiftUI

struct WellnessView: View {
    @ObservedObject var monitor: WellnessMonitor

    var body: some View {
        HStack(alignment: .top, spacing: 18) {
            VStack(alignment: .leading, spacing: 10) {
                Toggle(isOn: Binding(get: { monitor.isEnabled }, set: { monitor.setEnabled($0) })) {
                    Text("Gaze, posture & blink nudges").font(.system(size: 13, weight: .semibold))
                }
                .toggleStyle(.switch)

                Text("Takes a short, low-frame-rate camera sample every few minutes and analyses it on-device with Apple Vision. Nothing is recorded or stored.")
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.55))
                    .fixedSize(horizontal: false, vertical: true)

                HStack {
                    Text("Check every").font(.system(size: 12))
                    Picker("", selection: $monitor.intervalMinutes) {
                        Text("1 min").tag(1)
                        Text("2 min").tag(2)
                        Text("5 min").tag(5)
                        Text("10 min").tag(10)
                    }
                    .labelsHidden()
                    .frame(width: 90)
                }

                HStack(spacing: 10) {
                    Button("Calibrate Posture") { monitor.calibrate() }
                        .buttonStyle(PillButtonStyle(tint: .yellow))
                        .disabled(monitor.isSampling)
                    Text(monitor.calibrated ? "Using your baseline" : "Sit upright, then calibrate")
                        .font(.system(size: 10))
                        .foregroundStyle(.white.opacity(0.45))
                }

                if monitor.denied {
                    Label("Camera access is off. Enable it in System Settings → Privacy & Security → Camera.",
                          systemImage: "lock.shield")
                        .font(.system(size: 11))
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            VStack(alignment: .leading, spacing: 8) {
                stat("figure.stand", "Posture", monitor.isEnabled ? monitor.posture.rawValue : "Off")
                stat("eye", "Blink rate",
                     monitor.blinksPerMinute.map { String(format: "%.0f / min", $0) } ?? "—")
                stat("clock", "Last check",
                     monitor.isSampling ? "Sampling…" : (monitor.lastCheck?.formatted(date: .omitted, time: .shortened) ?? "—"))
            }
            .card()
            .frame(width: 200)
        }
    }

    private func stat(_ symbol: String, _ label: String, _ value: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol).frame(width: 18).foregroundStyle(.yellow)
            VStack(alignment: .leading, spacing: 0) {
                Text(label).font(.system(size: 10)).foregroundStyle(.white.opacity(0.5))
                Text(value).font(.system(size: 13, weight: .medium))
            }
            Spacer(minLength: 0)
        }
    }
}
