import SwiftUI

extension MusicSource {
    var tint: Color {
        switch self {
        case .appleMusic: return .pink
        case .spotify: return Color(red: 0.12, green: 0.84, blue: 0.38)
        }
    }

    var symbol: String {
        switch self {
        case .appleMusic: return "music.note"
        case .spotify: return "dot.radiowaves.up.forward"
        }
    }
}

struct MusicView: View {
    @ObservedObject var music: MusicController
    @ObservedObject private var spotify = AppModel.shared.spotify

    var body: some View {
        if spotify.showsAccount {
            SpotifyAccountView(spotify: spotify)
        } else if !music.isRunning {
            VStack(spacing: 10) {
                EmptyState(symbol: "music.note.list", text: "Apple Music or Spotify isn't running", fill: false)
                HStack(spacing: 8) {
                    Button("Open Music") { music.open(.appleMusic) }
                        .buttonStyle(PillButtonStyle(tint: MusicSource.appleMusic.tint))
                    if music.isAppInstalled(.spotify) {
                        Button("Open Spotify") { music.open(.spotify) }
                            .buttonStyle(PillButtonStyle(tint: MusicSource.spotify.tint))
                        Button("Spotify Account") { spotify.showsAccount = true }
                            .buttonStyle(PillButtonStyle())
                    }
                }
            }
        } else if music.automationDenied {
            VStack(spacing: 8) {
                if music.runningSources.count > 1 { sourcePicker }
                EmptyState(symbol: "lock.shield",
                           text: "Allow Tray to control \(music.source.scriptName) in\nSystem Settings → Privacy & Security → Automation")
            }
        } else {
            VStack(spacing: 8) {
                sectionBar
                Group {
                    switch music.section {
                    case .nowPlaying: NowPlayingSection(music: music)
                    case .search:
                        if music.source == .spotify { SpotifySearchSection(music: music) } else { SearchSection(music: music) }
                    case .playlists:
                        if music.source == .spotify { SpotifyPlaylistsSection(music: music) } else { PlaylistsSection(music: music) }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .onChange(of: music.section) { _, new in
                if new == .playlists && music.source == .appleMusic { music.loadPlaylists() }
            }
        }
    }

    /// Now Playing / Search / Playlists; with both apps open, a picker switches between them.
    private var sectionBar: some View {
        HStack(spacing: 4) {
            if music.runningSources.count > 1 {
                sourcePicker
            }
            if music.runningSources.count > 1 {
                Divider().frame(height: 14).padding(.horizontal, 4)
            }
            ForEach(MusicSection.allCases) { section in
                Button { music.section = section } label: {
                    Text(section.rawValue)
                        .font(.system(size: 11, weight: .semibold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 4)
                        .foregroundStyle(music.section == section ? Color.white : Color.white.opacity(0.55))
                        .background(Capsule().fill(Color.white.opacity(music.section == section ? 0.2 : 0)))
                }
                .buttonStyle(.plain)
            }
            if music.source == .spotify {
                Button { spotify.showsAccount = true } label: {
                    Image(systemName: "person.crop.circle").foregroundStyle(.white.opacity(0.55))
                }
                .buttonStyle(.plain)
                .help("Spotify account")
            }
        }
    }

    private var sourcePicker: some View {
        HStack(spacing: 0) {
            ForEach(music.runningSources) { source in
                let selected = music.source == source
                Button { music.selectSource(source) } label: {
                    Text(source.displayName)
                        .font(.system(size: 10.5, weight: .semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .foregroundStyle(selected ? Color.black : Color.white.opacity(0.65))
                        .background(Capsule().fill(selected ? source.tint : Color.clear))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2)
        .background(Capsule().fill(Color.white.opacity(0.08)))
    }
}

// MARK: - Now playing

private struct NowPlayingSection: View {
    @ObservedObject var music: MusicController
    @State private var scrubValue: Double = 0
    @State private var isScrubbing = false

    var body: some View {
        if !music.hasTrack {
            VStack(spacing: 10) {
                EmptyState(symbol: "play.circle", text: "Nothing is playing in \(music.source.displayName)", fill: false)
                HStack(spacing: 8) {
                    if !music.source.supportsLibrary {
                        Button("Play") { music.togglePlayPause() }
                            .buttonStyle(PillButtonStyle(tint: music.source.tint))
                    }
                    Button("Search Songs") { music.section = .search }
                        .buttonStyle(PillButtonStyle(tint: music.source.tint))
                    Button("Pick a Playlist") { music.section = .playlists }
                        .buttonStyle(PillButtonStyle())
                }
            }
        } else {
            HStack(spacing: 18) {
                artwork
                VStack(alignment: .leading, spacing: 8) {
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
                        if music.source == .spotify {
                            Label("Spotify", systemImage: music.source.symbol)
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(music.source.tint)
                                .lineLimit(1)
                                .padding(.top, 2)
                        } else if !music.currentPlaylistName.isEmpty {
                            Label(music.currentPlaylistName, systemImage: "music.note.list")
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(music.source.tint)
                                .lineLimit(1)
                                .padding(.top, 2)
                        }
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
                    LinearGradient(colors: [music.source.tint.opacity(0.7), .purple.opacity(0.7)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                    Image(systemName: "music.note").font(.system(size: 34)).foregroundStyle(.white.opacity(0.8))
                }
            }
        }
        .frame(width: 140, height: 140)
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
        HStack(spacing: 20) {
            Spacer()
            Button { music.setShuffle(!music.shuffleEnabled) } label: {
                Image(systemName: "shuffle")
                    .foregroundStyle(music.shuffleEnabled ? music.source.tint : Color.white.opacity(0.5))
            }
            .help(music.shuffleEnabled ? "Shuffle on — click to play in order" : "Playing in order — click to shuffle")

            Button { music.previousTrack() } label: { Image(systemName: "backward.fill") }
            Button { music.togglePlayPause() } label: {
                Image(systemName: music.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                    .font(.system(size: 36))
            }
            Button { music.nextTrack() } label: { Image(systemName: "forward.fill") }

            Button { music.cycleRepeat() } label: {
                Image(systemName: music.repeatMode == .one ? "repeat.1" : "repeat")
                    .foregroundStyle(music.repeatMode == .off ? Color.white.opacity(0.5) : music.source.tint)
            }
            .help("Repeat: \(music.repeatMode.rawValue)")
            Spacer()
        }
        .buttonStyle(.plain)
        .font(.system(size: 16))
    }

    private func format(_ seconds: Double) -> String {
        guard seconds.isFinite else { return "0:00" }
        let total = Int(seconds)
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

// MARK: - Search

private struct SearchSection: View {
    @ObservedObject var music: MusicController

    var body: some View {
        VStack(spacing: 8) {
            SearchField(prompt: "Search songs, artists or albums", text: $music.query,
                        isSearching: music.isSearching) { music.search(music.query) }
                .onChange(of: music.query) { _, _ in music.scheduleSearch() }

            if music.searchResults.isEmpty {
                if music.hasSearched && !music.isSearching {
                    EmptyState(symbol: "magnifyingglass", text: "No songs found")
                } else {
                    EmptyState(symbol: "music.magnifyingglass",
                               text: "Search your library and playlists.\nClick a result to play it.")
                }
            } else {
                ScrollingList {
                    ForEach(music.searchResults) { song in
                        SongRow(song: song) { music.play(song) }
                    }
                }
            }
        }
    }
}

struct SearchField: View {
    let prompt: String
    @Binding var text: String
    let isSearching: Bool
    let onSubmit: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(.white.opacity(0.5))
            TextField(prompt, text: $text)
                .textFieldStyle(.plain)
                .onSubmit(onSubmit)
            if isSearching {
                ProgressView().controlSize(.small)
            } else if !text.isEmpty {
                Button { text = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.white.opacity(0.4))
                }
                .buttonStyle(.plain)
            }
        }
        .font(.system(size: 13))
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.white.opacity(0.12)))
    }
}

struct SongRow: View {
    let song: MusicSong
    var tint = Color.pink
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: hovering ? "play.fill" : "music.note")
                    .font(.system(size: 11))
                    .foregroundStyle(hovering ? tint : Color.white.opacity(0.4))
                    .frame(width: 18)
                VStack(alignment: .leading, spacing: 1) {
                    Text(song.title).font(.system(size: 12.5, weight: .medium)).lineLimit(1)
                    Text([song.artist, song.album].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.system(size: 10))
                        .foregroundStyle(.white.opacity(0.5))
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.white.opacity(hovering ? 0.14 : 0.06)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

// MARK: - Playlists

private struct PlaylistsSection: View {
    @ObservedObject var music: MusicController

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                Text("Play order")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.55))
                PlayOrderToggle(music: music, tint: .pink)
                Spacer()
                if music.isLoadingPlaylists { ProgressView().controlSize(.small) }
            }

            if music.playlists.isEmpty {
                EmptyState(symbol: "music.note.list", text: music.isLoadingPlaylists ? "Loading playlists…" : "No playlists found")
            } else {
                ScrollingList {
                    ForEach(music.playlists) { playlist in
                        PlaylistRow(playlist: playlist,
                                    isCurrent: playlist.name == music.currentPlaylistName && music.hasTrack) {
                            music.play(playlist)
                        }
                    }
                }
            }
        }
        .onAppear { music.loadPlaylists() }
    }
}

/// "In order" plays the playlist in sequence; "Shuffle" randomizes it.
struct PlayOrderToggle: View {
    @ObservedObject var music: MusicController
    let tint: Color

    var body: some View {
        HStack(spacing: 0) {
            orderButton("In order", symbol: "arrow.right", selected: !music.shuffleEnabled) { music.setShuffle(false) }
            orderButton("Shuffle", symbol: "shuffle", selected: music.shuffleEnabled) { music.setShuffle(true) }
        }
        .padding(2)
        .background(Capsule().fill(Color.white.opacity(0.08)))
    }

    private func orderButton(_ title: String, symbol: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.system(size: 10.5, weight: .semibold))
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .foregroundStyle(selected ? Color.black : Color.white.opacity(0.65))
                .background(Capsule().fill(selected ? tint : Color.clear))
        }
        .buttonStyle(.plain)
    }
}

struct PlaylistRow: View {
    let playlist: MusicPlaylist
    let isCurrent: Bool
    var tint = Color.pink
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: playlist.id == MusicPlaylist.libraryID ? "music.note.house" : "music.note.list")
                    .font(.system(size: 12))
                    .foregroundStyle(isCurrent ? tint : Color.white.opacity(0.55))
                    .frame(width: 18)
                Text(playlist.name)
                    .font(.system(size: 12.5, weight: isCurrent ? .semibold : .medium))
                    .lineLimit(1)
                Spacer(minLength: 0)
                if isCurrent {
                    EqualizerBars().frame(width: 14, height: 11)
                } else if hovering {
                    Image(systemName: "play.fill").font(.system(size: 10)).foregroundStyle(tint)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.white.opacity(isCurrent ? 0.16 : (hovering ? 0.14 : 0.06))))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}
