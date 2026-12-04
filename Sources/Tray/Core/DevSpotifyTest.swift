import Foundation

/// Developer aid: `Tray --spotify-test` checks link parsing, sign-in helpers, response decoding and the
/// work music rules. It needs no Spotify account and never changes playback.
@MainActor
enum DevSpotifyTest {
    static func run() async -> Int32 {
        var failures = 0

        func check(_ name: String, _ ok: Bool) {
            if !ok { failures += 1 }
            print("\(ok ? "PASS" : "FAIL")  \(name)")
        }

        // --- links
        let uri = "spotify:playlist:37i9dQZF1DXcBWIGoYBM5M"
        check("share link", SpotifyLink.uri(from: "https://open.spotify.com/playlist/37i9dQZF1DXcBWIGoYBM5M?si=abc") == uri)
        check("localised share link", SpotifyLink.uri(from: " https://open.spotify.com/intl-de/playlist/37i9dQZF1DXcBWIGoYBM5M\n") == uri)
        check("URI", SpotifyLink.uri(from: uri) == uri)
        check("album link", SpotifyLink.uri(from: "https://open.spotify.com/album/abc123") == "spotify:album:abc123")
        check("other sites rejected", SpotifyLink.uri(from: "https://example.com/playlist/abc") == nil)
        check("script injection rejected", SpotifyLink.uri(from: "spotify:playlist:a\" & (do shell script \"x") == nil
              && !SpotifyLink.isSafe("spotify:track:a\"b"))

        // --- sign-in (vector from RFC 7636, appendix B)
        check("PKCE challenge", PKCE.challenge(for: "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk")
              == "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM")
        check("random verifier is long and unique", PKCE.randomString().count >= 43 && PKCE.randomString() != PKCE.randomString())
        check("wrong state ignored", LoopbackReceiver.reply(to: "GET /callback?code=x&state=bad HTTP/1.1", state: "good") == nil)

        let receiver = LoopbackReceiver()
        let port: UInt16 = 43829
        do {
            let code = try await receiver.waitForCode(port: port, state: "s1", timeout: 10) {
                Task {
                    let url = URL(string: "http://127.0.0.1:\(port)/callback?code=abc123&state=s1")!
                    _ = try? await URLSession.shared.data(from: url)
                }
            }
            check("local sign-in reply is received", code == "abc123")
        } catch {
            check("local sign-in reply is received (\(error.localizedDescription))", false)
        }

        // --- responses
        let playlists = #"{"items":[{"name":"Focus","uri":"spotify:playlist:abc"},null,{"name":"","uri":"spotify:playlist:def"}],"next":null}"#
        let page = try? SpotifyResponse.playlists(from: Data(playlists.utf8))
        check("playlists decode, skipping empty entries", page?.items.map(\.name) == ["Focus", "Untitled playlist"] && page?.hasMore == false)
        let search = #"{"tracks":{"items":[{"name":"Song","uri":"spotify:track:t1","artists":[{"name":"A"},{"name":"B"}],"album":{"name":"Al","uri":"spotify:album:a1"}}]}}"#
        let tracks = try? SpotifyResponse.tracks(from: Data(search.utf8))
        check("search results decode", tracks?.first?.artist == "A, B" && tracks?.first?.albumURI == "spotify:album:a1")

        // --- work music, driven by the real timer
        var state = WorkMusicState()
        var commands: [WorkMusicState.Command] = []
        var autoPlay = true
        let timer = PomodoroTimer()
        timer.onWorkEvent = { if let command = state.handle($0, autoPlay: autoPlay) { commands.append(command) } }
        func take() -> [WorkMusicState.Command] { defer { commands = [] }; return commands }
        func user(_ event: WorkMusicState.Event) { if let command = state.handle(event, autoPlay: autoPlay) { commands.append(command) } }

        timer.startSession(title: "Write", duration: 600)
        check("starting a session plays the music", take() == [.playSelection])
        timer.pause()
        check("pausing the timer pauses it", take() == [.pause])
        timer.start()
        check("resuming brings it back", take() == [.resume])
        user(.selectionChanged)
        check("choosing a playlist mid-session switches to it", take() == [.playSelection])
        user(.userStop)
        timer.pause(); timer.start()
        check("stopped music stays stopped", take() == [.pause])
        user(.userPlay)
        timer.reset()
        check("ending the session pauses it", take() == [.playSelection, .pause])
        user(.selectionChanged)
        check("choosing outside a session stays silent", take().isEmpty)
        autoPlay = false
        timer.start(); timer.reset()
        check("with auto-play off nothing starts", take().isEmpty)
        autoPlay = true
        timer.startSession(title: "A", duration: 600)
        timer.startSession(title: "B", duration: 600)
        check("replacing a session restarts the music", take() == [.playSelection, .pause, .playSelection])
        timer.reset()

        print(failures == 0 ? "\nAll Spotify checks passed." : "\n\(failures) check(s) FAILED.")
        return failures == 0 ? 0 : 1
    }
}
