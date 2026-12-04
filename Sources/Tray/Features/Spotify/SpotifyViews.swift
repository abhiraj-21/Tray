import AppKit
import SwiftUI

// MARK: - Account

/// Sign-in steps, or the signed-in state with a way out.
struct SpotifyAccountView: View {
    @ObservedObject var spotify: SpotifyAccount
    private let tint = MusicSource.spotify.tint

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text(spotify.isConnected ? "Spotify is connected" : "Connect your Spotify account")
                    .font(.system(size: 13, weight: .bold))
                Spacer()
                Button("Done") { spotify.showsAccount = false }
                    .buttonStyle(PillButtonStyle())
            }

            if spotify.isConnected {
                Text("Tray can list your playlists and search songs. The sign-in is kept in your Mac's keychain.")
                    .foregroundStyle(.white.opacity(0.65))
                    .fixedSize(horizontal: false, vertical: true)
                Button("Disconnect") { spotify.disconnect() }
                    .buttonStyle(PillButtonStyle(tint: .red))
            } else {
                step("1. Create an app in Spotify's developer dashboard and tick “Web API” (needs Premium).") {
                    Button("Open Dashboard") { NSWorkspace.shared.open(SpotifyAccount.dashboard) }
                }
                step("2. Add this Redirect URI to it:  \(SpotifyAccount.redirectURI)") {
                    Button("Copy") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(SpotifyAccount.redirectURI, forType: .string)
                    }
                }
                step("3. Copy the app's Client ID and paste it here.") { EmptyView() }
                HStack(spacing: 8) {
                    TextField("Client ID", text: $spotify.clientID)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12).monospaced())
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.white.opacity(0.12)))
                    Button("Paste") { spotify.clientID = NSPasteboard.general.string(forType: .string) ?? "" }
                        .buttonStyle(PillButtonStyle())
                    if spotify.isConnecting {
                        Button("Cancel") { spotify.cancelConnect() }
                            .buttonStyle(PillButtonStyle(tint: .orange))
                    } else {
                        Button("Connect") { spotify.connect() }
                            .buttonStyle(PillButtonStyle(tint: tint, filled: true))
                    }
                }
                if spotify.isConnecting {
                    Text("Finish signing in in your browser…").foregroundStyle(.white.opacity(0.65))
                }
            }

            if let error = spotify.error {
                Text(error).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .font(.system(size: 11))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func step<Action: View>(_ text: String, @ViewBuilder action: () -> Action) -> some View {
        HStack(spacing: 8) {
            Text(text)
                .foregroundStyle(.white.opacity(0.75))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            action().buttonStyle(PillButtonStyle(tint: tint))
        }
    }
}

private struct SpotifySignInPrompt: View {
    @ObservedObject var spotify: SpotifyAccount
    let text: String

    var body: some View {
        VStack(spacing: 10) {
            EmptyState(symbol: "person.crop.circle.badge.plus", text: spotify.error ?? text, fill: false)
            Button("Connect Spotify") { spotify.showsAccount = true }
                .buttonStyle(PillButtonStyle(tint: MusicSource.spotify.tint, filled: true))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Search and playlists

struct SpotifySearchSection: View {
    @ObservedObject var music: MusicController
    @ObservedObject private var spotify = AppModel.shared.spotify

    var body: some View {
        if !spotify.isConnected {
            SpotifySignInPrompt(spotify: spotify, text: "Sign in to search Spotify from the notch")
        } else {
            VStack(spacing: 8) {
                SearchField(prompt: "Search Spotify songs", text: $spotify.query,
                            isSearching: spotify.isSearching) { spotify.scheduleSearch() }
                    .onChange(of: spotify.query) { _, _ in spotify.scheduleSearch() }

                if let error = spotify.error {
                    EmptyState(symbol: "exclamationmark.triangle", text: error)
                } else if spotify.results.isEmpty {
                    EmptyState(symbol: "music.magnifyingglass",
                               text: spotify.hasSearched ? "No songs found" : "Click a result to play it.")
                } else {
                    ScrollingList {
                        ForEach(spotify.results) { track in
                            SongRow(song: MusicSong(id: track.uri, title: track.title, artist: track.artist,
                                                    album: track.album, playlistID: ""),
                                    tint: MusicSource.spotify.tint) {
                                music.playSpotify(track.uri, in: track.albumURI)
                                music.showNowPlayingSoon()
                            }
                        }
                    }
                }
            }
        }
    }
}

struct SpotifyPlaylistsSection: View {
    @ObservedObject var music: MusicController
    @ObservedObject private var spotify = AppModel.shared.spotify

    var body: some View {
        if !spotify.isConnected {
            SpotifySignInPrompt(spotify: spotify, text: "Sign in to see your Spotify playlists")
        } else {
            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    Text("Play order")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.55))
                    PlayOrderToggle(music: music, tint: MusicSource.spotify.tint)
                    Spacer()
                    if spotify.isLoadingPlaylists { ProgressView().controlSize(.small) }
                    Button { spotify.loadPlaylists() } label: { Image(systemName: "arrow.clockwise") }
                        .buttonStyle(.plain)
                        .help("Reload playlists")
                }

                if let error = spotify.error {
                    EmptyState(symbol: "exclamationmark.triangle", text: error)
                } else if spotify.playlists.isEmpty {
                    EmptyState(symbol: "music.note.list",
                               text: spotify.isLoadingPlaylists ? "Loading playlists…" : "No playlists found")
                } else {
                    ScrollingList {
                        ForEach(spotify.playlists) { playlist in
                            PlaylistRow(playlist: MusicPlaylist(id: playlist.uri, name: playlist.name),
                                        isCurrent: false, tint: MusicSource.spotify.tint) {
                                music.playSpotify(playlist.uri)
                                music.showNowPlayingSoon()
                            }
                        }
                    }
                }
            }
            .onAppear { spotify.loadPlaylists() }
        }
    }
}

// MARK: - Work music

/// Focus-tab card: pick the playlist for work sessions, play it and stop it.
struct WorkMusicCard: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject private var work = AppModel.shared.workMusic
    @ObservedObject private var spotify = AppModel.shared.spotify
    private let tint = MusicSource.spotify.tint

    private var choices: [SpotifyPlaylist] {
        let pasted = Set(work.saved.map(\.uri))
        return work.saved + spotify.playlists.filter { !pasted.contains($0.uri) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Work music").font(.system(size: 11, weight: .semibold)).foregroundStyle(.white.opacity(0.55))
                Spacer()
                Button { work.isOn ? work.stop() : work.play() } label: {
                    Label(work.isOn ? "Stop" : "Play", systemImage: work.isOn ? "stop.fill" : "play.fill")
                }
                .buttonStyle(PillButtonStyle(tint: tint, filled: work.isOn))
            }

            Toggle("Play when I start working", isOn: $work.autoPlay)
                .toggleStyle(.switch)
                .controlSize(.mini)
                .font(.system(size: 11))

            ScrollingList(spacing: 3) {
                row(name: "Last played in Spotify", selected: work.selection == nil) { work.choose(nil) }
                ForEach(choices) { playlist in
                    row(name: playlist.name, selected: work.selection?.uri == playlist.uri) { work.choose(playlist) }
                        .contextMenu {
                            if work.saved.contains(where: { $0.uri == playlist.uri }) {
                                Button("Remove") { work.remove(playlist) }
                            }
                        }
                }
            }
            .frame(maxHeight: .infinity)

            if let error = work.error {
                Text(error).font(.system(size: 9.5)).foregroundStyle(.orange).lineLimit(3)
            }

            HStack(spacing: 6) {
                Button("Paste Link") { work.addFromClipboard() }
                    .help("Add the playlist link you copied in Spotify")
                if !spotify.isConnected {
                    Button("Sign In") {
                        spotify.showsAccount = true
                        model.selectTab(.music)
                    }
                    .help("List all your Spotify playlists here")
                }
            }
            .buttonStyle(PillButtonStyle(tint: tint))
        }
        .card()
        .onAppear { if spotify.playlists.isEmpty { spotify.loadPlaylists() } }
    }

    private func row(name: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(selected ? tint : Color.white.opacity(0.35))
                Text(name).lineLimit(1)
                Spacer(minLength: 0)
            }
            .font(.system(size: 11))
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(Color.white.opacity(selected ? 0.14 : 0.04)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
