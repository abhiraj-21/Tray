import SwiftUI

struct MixerView: View {
    @ObservedObject var mixer: AudioMixer

    var body: some View {
        VStack(spacing: 6) {
            if let message = mixer.errorMessage {
                Label(message, systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(.orange)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            if mixer.apps.isEmpty {
                EmptyState(symbol: "speaker.slash", text: "No apps are playing audio right now")
            } else {
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 6) {
                        ForEach(mixer.apps) { app in
                            MixerRow(mixer: mixer, app: app)
                        }
                    }
                }
            }
        }
    }
}

private struct MixerRow: View {
    @ObservedObject var mixer: AudioMixer
    let app: MixerApp

    var body: some View {
        let muted = mixer.isMuted(app)
        let volume = muted ? 0 : mixer.volume(for: app)

        HStack(spacing: 10) {
            Group {
                if let icon = app.icon {
                    Image(nsImage: icon).resizable()
                } else {
                    Image(systemName: "app.dashed").resizable().scaledToFit()
                }
            }
            .frame(width: 26, height: 26)

            Text(app.name)
                .font(.system(size: 12, weight: .medium))
                .lineLimit(1)
                .frame(width: 120, alignment: .leading)

            Slider(value: Binding(get: { Double(volume) },
                                  set: { newValue in
                                      if mixer.isMuted(app) { mixer.toggleMute(for: app) }
                                      mixer.setVolume(Float(newValue), for: app)
                                  }),
                   in: 0...1)
                .controlSize(.small)
                .tint(.white)

            Text("\(Int(volume * 100))%")
                .font(.system(size: 10).monospacedDigit())
                .foregroundStyle(.white.opacity(0.55))
                .frame(width: 34, alignment: .trailing)

            Button { mixer.toggleMute(for: app) } label: {
                Image(systemName: muted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                    .foregroundStyle(muted ? Color.red : Color.white.opacity(0.8))
                    .frame(width: 22)
            }
            .buttonStyle(.plain)
            .help(muted ? "Unmute" : "Mute")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.white.opacity(0.07)))
    }
}
