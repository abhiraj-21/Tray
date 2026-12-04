import AppKit
import Foundation

/// Pure rules for when Spotify should play during a focus session, kept apart so they can be tested.
struct WorkMusicState: Equatable {
    enum Event: Equatable {
        case sessionBegan, timerPaused, timerResumed, restBegan, workBeganAfterRest, sessionEnded
        case userPlay, userStop, selectionChanged
    }

    enum Command: Equatable { case playSelection, resume, pause }

    private(set) var inSession = false
    /// Tray has the work music playing.
    private(set) var isOn = false
    /// The timer paused the music, so it comes back when work continues.
    private var isHeld = false

    mutating func handle(_ event: Event, autoPlay: Bool) -> Command? {
        switch event {
        case .sessionBegan:
            inSession = true
            isHeld = false
            return autoPlay ? play() : nil
        case .timerPaused, .restBegan:
            guard isOn else { return nil }
            isOn = false
            isHeld = true
            return .pause
        case .timerResumed, .workBeganAfterRest:
            guard isHeld else { return nil }
            isHeld = false
            isOn = true
            return .resume
        case .sessionEnded:
            let wasOn = isOn
            self = WorkMusicState()
            return wasOn ? .pause : nil
        case .userPlay:
            return play()
        case .userStop:
            isOn = false
            isHeld = false
            return .pause
        case .selectionChanged:
            // Picking a playlist mid-session switches the music right away.
            return inSession ? play() : nil
        }
    }

    private mutating func play() -> Command {
        isOn = true
        isHeld = false
        return .playSelection
    }
}

/// Spotify music for focus sessions: which playlist, whether it starts by itself, and play / stop.
@MainActor
final class WorkMusic: ObservableObject {
    /// Start the music automatically when a work session starts.
    @Published var autoPlay: Bool {
        didSet { if persists { defaults.set(autoPlay, forKey: "workmusic.auto") } }
    }
    /// `nil` carries on with whatever Spotify last played.
    @Published private(set) var selection: SpotifyPlaylist? {
        didSet { store(selection, forKey: "workmusic.selection") }
    }
    /// Playlists added by pasting a link; usable without signing in.
    @Published private(set) var saved: [SpotifyPlaylist] = [] {
        didSet { store(saved, forKey: "workmusic.saved") }
    }
    @Published private(set) var isOn = false
    @Published private(set) var error: String?

    private var state = WorkMusicState()
    private let defaults = UserDefaults.standard
    private var persists = true

    init() {
        defaults.register(defaults: ["workmusic.auto": true])
        autoPlay = defaults.bool(forKey: "workmusic.auto")
        selection = load("workmusic.selection")
        saved = load("workmusic.saved") ?? []
    }

    func handle(_ event: WorkMusicState.Event) {
        let command = state.handle(event, autoPlay: autoPlay)
        isOn = state.isOn
        let music = AppModel.shared.music
        guard let command, music.isAppInstalled(.spotify) else { return }
        error = nil
        let report: (String) -> Void = { [weak self] in self?.error = $0 }
        switch command {
        case .playSelection: music.playSpotify(selection?.uri, onFailure: report)
        case .resume: music.playSpotify(nil, onFailure: report)
        case .pause: music.pauseSpotify()
        }
    }

    func play() { handle(.userPlay) }
    func stop() { handle(.userStop) }

    func choose(_ playlist: SpotifyPlaylist?) {
        selection = playlist
        handle(.selectionChanged)
    }

    /// Adds the playlist or album link on the clipboard and selects it.
    func addFromClipboard() {
        guard let uri = SpotifyLink.uri(from: NSPasteboard.general.string(forType: .string) ?? "") else {
            error = "Copy a playlist link in Spotify (Share → Copy link), then paste."
            return
        }
        error = nil
        let playlist = saved.first { $0.uri == uri } ?? SpotifyPlaylist(name: "Pasted playlist", uri: uri)
        if !saved.contains(playlist) { saved.append(playlist) }
        choose(playlist)
        Task { await fetchName(for: uri) }
    }

    func remove(_ playlist: SpotifyPlaylist) {
        saved.removeAll { $0.uri == playlist.uri }
        if selection?.uri == playlist.uri { selection = nil }
    }

    /// Spotify's public oEmbed endpoint gives a link's title without signing in.
    private func fetchName(for uri: String) async {
        let parts = uri.components(separatedBy: ":")
        var components = URLComponents(string: "https://open.spotify.com/oembed")!
        components.queryItems = [URLQueryItem(name: "url", value: "https://open.spotify.com/\(parts[1])/\(parts[2])")]
        struct Info: Decodable { let title: String }
        guard let url = components.url,
              let data = try? await URLSession.shared.data(from: url).0,
              let info = try? JSONDecoder().decode(Info.self, from: data),
              let index = saved.firstIndex(where: { $0.uri == uri }) else { return }
        saved[index].name = info.title
        if selection?.uri == uri { selection = saved[index] }
    }

    private func store<Value: Encodable>(_ value: Value, forKey key: String) {
        guard persists, let data = try? JSONEncoder().encode(value) else { return }
        defaults.set(data, forKey: key)
    }

    private func load<Value: Decodable>(_ key: String) -> Value? {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(Value.self, from: $0) }
    }

    /// Developer aid for `--snapshot`: shows sample choices without saving them.
    func setPreview(saved sample: [SpotifyPlaylist], selected: SpotifyPlaylist?) {
        persists = false
        saved = sample
        selection = selected
        _ = state.handle(.userPlay, autoPlay: true)
        isOn = true
    }
}
