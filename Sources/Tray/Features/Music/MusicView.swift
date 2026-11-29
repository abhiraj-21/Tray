import SwiftUI

struct MusicView: View {
    @ObservedObject var music: MusicController
    @State private var scrubValue: Double = 0
    @State private var isScrubbing = false

    var body: some View {
        if !music.isRunning {
            VStack(spacing: 10) {
                EmptyState(symbol: "music.note.list", text: "Apple Music isn't running", fill: false)
                Button("Open Music") { music.openMusic() }
                    .buttonStyle(PillButtonStyle(tint: .pink))
            }
        } else if music.automationDenied {
            EmptyState(symbol: "lock.shield",
                       text: "Allow Tray to control Music in\nSystem Settings → Privacy & Security → Automation")
        } else if !music.hasTrack {
            EmptyState(symbol: "play.circle", text: "Nothing is playing in Music")
        } else {
            HStack(spacing: 18) {
                artwork
                VStack(alignment: .leading, spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(music.title)
                            .font(.system(size: 17, weight: .bold))
                            .lineLimit(1)
                        Text(music.artist)
                            .font(.system(size: 13))
                            .foregroundStyle(.white.opacity(0.7))
                            .lineLimit(1)
                        Text(music.album)
                            .font(.system(size: 11))
                            .foregroundStyle(.white.opacity(0.45))
                            .lineLimit(1)
                    }
                    scrubber
                    controls
                }
            }
        }
    }

    private var artwork: some View {
        Group {
            if let image = music.artwork {
                Image(nsImage: image).resizable().scaledToFill()
            } else {
                ZStack {
                    LinearGradient(colors: [.pink.opacity(0.7), .purple.opacity(0.7)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                    Image(systemName: "music.note").font(.system(size: 34)).foregroundStyle(.white.opacity(0.8))
                }
            }
        }
        .frame(width: 150, height: 150)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .shadow(color: .black.opacity(0.5), radius: 8, y: 4)
    }

    private var scrubber: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { timeline in
            let position = isScrubbing ? scrubValue : music.currentPosition(at: timeline.date)
            VStack(spacing: 2) {
                Slider(value: Binding(get: { position }, set: { scrubValue = $0 }),
                       in: 0...max(music.duration, 1)) { editing in
                    isScrubbing = editing
                    if !editing { music.seek(to: scrubValue) }
                }
                .controlSize(.small)
                .tint(.white)
                HStack {
                    Text(format(position))
                    Spacer()
                    Text("-" + format(max(0, music.duration - position)))
                }
                .font(.system(size: 10).monospacedDigit())
                .foregroundStyle(.white.opacity(0.5))
            }
        }
    }

    private var controls: some View {
        HStack(spacing: 26) {
            Spacer()
            Button { music.previousTrack() } label: { Image(systemName: "backward.fill") }
            Button { music.togglePlayPause() } label: {
                Image(systemName: music.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                    .font(.system(size: 38))
            }
            Button { music.nextTrack() } label: { Image(systemName: "forward.fill") }
            Spacer()
        }
        .buttonStyle(.plain)
        .font(.system(size: 18))
    }

    private func format(_ seconds: Double) -> String {
        guard seconds.isFinite else { return "0:00" }
        let total = Int(seconds)
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}
