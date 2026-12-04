import Foundation

/// Developer aid: `Tray --music-test <query>` runs the read-only Music calls (playlist list + search)
/// against the running Music app and prints the results. It never changes playback.
@MainActor
enum DevMusicTest {
    private static var controller: MusicController?

    static func run(query: String) {
        let music = MusicController()
        controller = music
        music.poll()
        music.loadPlaylists()
        music.search(query)
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) {
            MainActor.assumeIsolated {
                print("running=\(music.runningSources.map(\.displayName)) source=\(music.source.displayName) title=\(music.title) shuffle=\(music.shuffleEnabled) repeat=\(music.repeatMode.rawValue) playlist=\(music.currentPlaylistName)")
                print("playlists (\(music.playlists.count)): " + music.playlists.map(\.name).joined(separator: ", "))
                print("search '\(query)' -> \(music.searchResults.count) results")
                for song in music.searchResults.prefix(8) {
                    print("  \(song.title) — \(song.artist) [\(song.playlistID.prefix(6))]")
                }
                exit(0)
            }
        }
    }
}
