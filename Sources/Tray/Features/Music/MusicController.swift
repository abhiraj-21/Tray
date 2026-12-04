import AppKit
import Foundation

/// A song found by `MusicController.search`.
struct MusicSong: Identifiable, Hashable {
    let id: String          // persistent ID of the track
    let title: String
    let artist: String
    let album: String
    let playlistID: String  // playlist it was found in ("LIBRARY" for the library); playing from it keeps its sequence
}

struct MusicPlaylist: Identifiable, Hashable {
    static let libraryID = "LIBRARY"
    let id: String
    let name: String
}

enum MusicSection: String, CaseIterable, Identifiable {
    case nowPlaying = "Now Playing"
    case search = "Search"
    case playlists = "Playlists"
    var id: String { rawValue }
}

enum MusicRepeat: String {
    case off, one, all

    var next: MusicRepeat {
        switch self {
        case .off: return .all
        case .all: return .one
        case .one: return .off
        }
    }
}

/// A music app Tray can show and control.
enum MusicSource: String, CaseIterable, Identifiable {
    case appleMusic, spotify

    var id: String { rawValue }

    var bundleID: String {
        switch self {
        case .appleMusic: return "com.apple.Music"
        case .spotify: return "com.spotify.client"
        }
    }

    /// Name used in AppleScript `tell application` blocks.
    var scriptName: String {
        switch self {
        case .appleMusic: return "Music"
        case .spotify: return "Spotify"
        }
    }

    var displayName: String {
        switch self {
        case .appleMusic: return "Apple Music"
        case .spotify: return "Spotify"
        }
    }

    /// Distributed notification the app posts the moment the track or play state changes.
    var changeNotification: String {
        switch self {
        case .appleMusic: return "com.apple.Music.playerInfo"
        case .spotify: return "com.spotify.client.PlaybackStateChanged"
        }
    }

    /// Only Apple Music exposes its library and playlists to AppleScript; Spotify's come from its Web API.
    var supportsLibrary: Bool { self == .appleMusic }
}

/// One player's state, read by a single status script.
private struct PlayerSnapshot {
    var errorNumber: Int?
    var state = "stopped"
    var title = ""
    var artist = ""
    var album = ""
    var position: Double = 0
    var duration: Double = 0
    var shuffle = false
    var repeatMode: MusicRepeat = .off
    var playlist = ""
    var artworkURL = ""

    var isPlaying: Bool {
        errorNumber == nil && (state.contains("playing") || state.contains("forward") || state.contains("rewind"))
    }
}

/// Talks to Apple Music and Spotify through AppleScript (`NSAppleScript`).
///
/// Shows whichever app most recently started playing (the user can also pick one when both run).
/// Neither app is ever launched implicitly: every script is gated on the app already running.
@MainActor
final class MusicController: ObservableObject {
    // MARK: Source
    /// The app the Music tab is showing and controlling.
    @Published private(set) var source: MusicSource = .appleMusic
    /// Supported apps that are running right now, in `MusicSource.allCases` order.
    @Published private(set) var runningSources: [MusicSource] = []

    // MARK: Now playing
    @Published private(set) var isRunning = false
    @Published private(set) var isPlaying = false
    @Published private(set) var hasTrack = false
    @Published private(set) var title = ""
    @Published private(set) var artist = ""
    @Published private(set) var album = ""
    @Published private(set) var duration: Double = 0
    @Published private(set) var artwork: NSImage?
    @Published private(set) var automationDenied = false

    // MARK: Playback mode
    @Published private(set) var shuffleEnabled = false
    @Published private(set) var repeatMode: MusicRepeat = .off
    @Published private(set) var currentPlaylistName = ""

    // MARK: Browse (search + playlists)
    @Published var section: MusicSection = .nowPlaying
    @Published var query = ""
    @Published private(set) var searchResults: [MusicSong] = []
    @Published private(set) var isSearching = false
    @Published private(set) var hasSearched = false
    @Published private(set) var playlists: [MusicPlaylist] = []
    @Published private(set) var isLoadingPlaylists = false

    /// Playback position at the last sync, interpolated by `currentPosition(at:)`.
    private var syncedPosition: Double = 0
    private var syncedAt = Date()
    private var trackKey = ""
    private var searchToken = 0
    private var searchTask: Task<Void, Never>?
    private var lastShuffleChange = Date.distantPast
    /// Play state of each source at the last poll, to spot the app that just started playing.
    private var wasPlaying: [MusicSource: Bool] = [:]

    private let queue = DispatchQueue(label: "tray.music.applescript", qos: .userInitiated)
    private var timer: Timer?

    private nonisolated static let fieldSeparator = "\u{1F}"
    private nonisolated static let recordSeparator = "\u{1E}"
    static let maxSearchResults = 50

    // MARK: Lifecycle

    func start() {
        timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
        for source in MusicSource.allCases {
            DistributedNotificationCenter.default().addObserver(
                forName: NSNotification.Name(source.changeNotification), object: nil, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.poll() }
            }
        }
        poll()
    }

    func currentPosition(at date: Date) -> Double {
        guard isPlaying else { return syncedPosition }
        return min(duration > 0 ? duration : .infinity, syncedPosition + date.timeIntervalSince(syncedAt))
    }

    // MARK: Polling

    func isAppRunning(_ source: MusicSource) -> Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: source.bundleID).isEmpty
    }

    func isAppInstalled(_ source: MusicSource) -> Bool {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: source.bundleID) != nil
    }

    func poll() {
        let running = MusicSource.allCases.filter { isAppRunning($0) }
        if running != runningSources { runningSources = running }
        guard !running.isEmpty else {
            if isRunning || isPlaying || hasTrack {
                isRunning = false
                isPlaying = false
                hasTrack = false
                title = ""; artist = ""; album = ""; artwork = nil; trackKey = ""
                currentPlaylistName = ""
            }
            wasPlaying = [:]
            return
        }
        isRunning = true

        let scripts = running.map { ($0, Self.statusScript(for: $0)) }
        queue.async { [weak self] in
            var results: [MusicSource: PlayerSnapshot] = [:]
            for (source, script) in scripts {
                let (output, errorNumber) = Self.run(script)
                if let snapshot = Self.snapshot(output: output, errorNumber: errorNumber) {
                    results[source] = snapshot
                }
            }
            let snapshots = results
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.apply(snapshots) }
            }
        }
    }

    /// Returns one line of fields: state, title, artist, album, position (s), duration (s), shuffle, repeat,
    /// playlist, artwork URL. Returns "" if the app quit since the check, so the script never relaunches it.
    private nonisolated static func statusScript(for source: MusicSource) -> String {
        switch source {
        case .appleMusic:
            return """
            if application id "\(source.bundleID)" is not running then return ""
            tell application "Music"
                set d to character id 31
                set shuf to "0"
                try
                    if shuffle enabled then set shuf to "1"
                end try
                set rep to "off"
                try
                    set rep to song repeat as text
                end try
                set pl to ""
                try
                    set pl to name of current playlist
                end try
                set tail to shuf & d & rep & d & pl & d & ""
                if player state is stopped then return "stopped" & d & "" & d & "" & d & "" & d & "0" & d & "0" & d & tail
                set s to player state as text
                set t to current track
                set pos to player position as text
                set dur to duration of t as text
                return s & d & (name of t) & d & (artist of t) & d & (album of t) & d & pos & d & dur & d & tail
            end tell
            """
        case .spotify:
            // Spotify reports duration in milliseconds, has a single on/off repeat, and serves artwork as a URL.
            return """
            if application id "\(source.bundleID)" is not running then return ""
            tell application "Spotify"
                set d to character id 31
                set shuf to "0"
                try
                    if shuffling then set shuf to "1"
                end try
                set rep to "off"
                try
                    if repeating then set rep to "all"
                end try
                set tail to shuf & d & rep & d & "" & d
                if player state is stopped then return "stopped" & d & "" & d & "" & d & "" & d & "0" & d & "0" & d & tail & ""
                set s to "paused"
                if player state is playing then set s to "playing"
                set t to current track
                set pos to player position as text
                set dur to ((duration of t) / 1000) as text
                set art to ""
                try
                    set art to artwork url of t
                end try
                return s & d & (name of t) & d & (artist of t) & d & (album of t) & d & pos & d & dur & d & tail & art
            end tell
            """
        }
    }

    private nonisolated static func snapshot(output: String?, errorNumber: Int?) -> PlayerSnapshot? {
        if let errorNumber { return PlayerSnapshot(errorNumber: errorNumber) }
        guard let output, !output.isEmpty else { return nil }
        let parts = output.components(separatedBy: fieldSeparator)
        guard parts.count >= 9 else { return nil }
        return PlayerSnapshot(
            state: parts[0].lowercased(),
            title: parts[1], artist: parts[2], album: parts[3],
            position: number(parts[4]), duration: number(parts[5]),
            shuffle: parts[6] == "1",
            repeatMode: MusicRepeat(rawValue: parts[7].lowercased()) ?? .off,
            playlist: parts[8],
            artworkURL: parts.count > 9 ? parts[9] : ""
        )
    }

    private func apply(_ results: [MusicSource: PlayerSnapshot]) {
        let available = MusicSource.allCases.filter { results[$0] != nil }
        guard !available.isEmpty else { return }

        // Follow whichever app just started playing; otherwise stay on the current one while it runs.
        var chosen = available.contains(source) ? source : available[0]
        let started = available.filter { results[$0]!.isPlaying && !(wasPlaying[$0] ?? false) }
        if !started.isEmpty && !started.contains(chosen) { chosen = started[0] }
        wasPlaying = results.mapValues(\.isPlaying)
        if chosen != source { switchSource(to: chosen) }

        let snapshot = results[chosen]!
        if let errorNumber = snapshot.errorNumber {
            // -1743: not authorized to send Apple events.
            automationDenied = (errorNumber == -1743)
            return
        }
        automationDenied = false

        // Don't let a poll that raced a shuffle toggle flip the button back.
        if Date().timeIntervalSince(lastShuffleChange) > 2 { shuffleEnabled = snapshot.shuffle }
        repeatMode = snapshot.repeatMode
        currentPlaylistName = snapshot.playlist

        if snapshot.state == "stopped" {
            isPlaying = false
            hasTrack = false
            return
        }

        syncedPosition = snapshot.position
        syncedAt = Date()
        duration = snapshot.duration
        isPlaying = snapshot.isPlaying
        hasTrack = true
        title = snapshot.title; artist = snapshot.artist; album = snapshot.album

        let key = "\(chosen.rawValue)|\(snapshot.title)|\(snapshot.artist)|\(snapshot.album)"
        if key != trackKey {
            trackKey = key
            artwork = nil
            fetchArtwork(for: key, source: chosen, url: snapshot.artworkURL)
        }
    }

    /// Shows another running app in the Music tab. It stays there until a different app starts playing.
    func selectSource(_ newSource: MusicSource) {
        guard newSource != source, isAppRunning(newSource) else { return }
        switchSource(to: newSource)
        poll()
    }

    private func switchSource(to newSource: MusicSource) {
        source = newSource
        trackKey = ""
        artwork = nil
        lastShuffleChange = .distantPast
        section = .nowPlaying
    }

    private nonisolated static func number(_ text: String) -> Double {
        Double(text.replacingOccurrences(of: ",", with: ".")) ?? 0
    }

    private func fetchArtwork(for key: String, source: MusicSource, url: String) {
        if source == .spotify {
            fetchArtwork(for: key, from: url)
            return
        }
        let script = """
        tell application "Music"
            try
                return data of artwork 1 of current track
            on error
                return missing value
            end try
        end tell
        """
        queue.async { [weak self] in
            let data = Self.runForData(script)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self, self.trackKey == key else { return }
                    self.artwork = data.flatMap { Self.image(from: $0) }
                }
            }
        }
    }

    /// Spotify hands out cover art as an `i.scdn.co` URL, sometimes plain http (blocked by ATS), so upgrade it.
    private func fetchArtwork(for key: String, from urlString: String) {
        guard var components = URLComponents(string: urlString), components.host != nil else { return }
        if components.scheme == "http" { components.scheme = "https" }
        guard let url = components.url else { return }
        Task { [weak self] in
            let data = try? await URLSession.shared.data(from: url).0
            guard let self, self.trackKey == key else { return }
            self.artwork = data.flatMap { NSImage(data: $0) }
        }
    }

    private static func image(from data: Data) -> NSImage? {
        if let image = NSImage(data: data) { return image }
        // Legacy PICT payloads carry a 512-byte header.
        if data.count > 512 { return NSImage(data: data.dropFirst(512)) }
        return nil
    }

    // MARK: Transport controls

    func togglePlayPause() { command("playpause") }
    func nextTrack() { command("next track") }
    func previousTrack() { command("previous track") }

    func seek(to seconds: Double) {
        syncedPosition = seconds
        syncedAt = Date()
        command("set player position to \(seconds)")
    }

    func open(_ app: MusicSource) {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app.bundleID) else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }

    // MARK: Starting Spotify

    /// Bumped by every play or pause request, so a slow launch never overrides a newer one.
    private var spotifyRequest = 0

    /// Plays a Spotify URI (or resumes when `uri` is nil), opening Spotify in the background if needed.
    func playSpotify(_ uri: String?, in context: String? = nil, onFailure: ((String) -> Void)? = nil) {
        guard let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: MusicSource.spotify.bundleID) else {
            onFailure?("Spotify isn't installed.")
            return
        }
        let action: String
        if let uri {
            guard SpotifyLink.isSafe(uri) else { return }
            let inContext = context.flatMap { SpotifyLink.isSafe($0) ? " in context \"\($0)\"" : nil } ?? ""
            action = "play track \"\(uri)\"\(inContext)"
        } else {
            action = "play"
        }
        spotifyRequest += 1
        let request = spotifyRequest

        Task {
            let wasRunning = isAppRunning(.spotify)
            if !wasRunning {
                let configuration = NSWorkspace.OpenConfiguration()
                configuration.activates = false
                _ = try? await NSWorkspace.shared.openApplication(at: appURL, configuration: configuration)
            }
            // A freshly launched Spotify ignores commands for a few seconds, so check and retry.
            for _ in 0..<10 {
                guard request == spotifyRequest else { return }
                if isAppRunning(.spotify) {
                    let errorNumber = await perform("tell application \"Spotify\" to \(action)").1
                    if errorNumber == -1743 {
                        onFailure?("Allow Tray to control Spotify in System Settings → Privacy & Security → Automation.")
                        return
                    }
                    if errorNumber == nil {
                        if wasRunning { poll(); return }
                        try? await Task.sleep(nanoseconds: 1_500_000_000)
                        guard request == spotifyRequest else { return }
                        let state = await perform("tell application \"Spotify\" to return (player state is playing) as text").0
                        if state == "true" { poll(); return }
                    }
                }
                try? await Task.sleep(nanoseconds: 1_000_000_000)
            }
            if request == spotifyRequest { onFailure?("Spotify didn't start playing.") }
        }
    }

    func pauseSpotify() {
        spotifyRequest += 1
        command("pause", in: .spotify)
    }

    private func perform(_ script: String) async -> (String?, Int?) {
        await withCheckedContinuation { continuation in
            queue.async { continuation.resume(returning: Self.run(script)) }
        }
    }

    // MARK: Shuffle / repeat

    /// Shuffle on = random order; off = play in sequence.
    func setShuffle(_ enabled: Bool) {
        shuffleEnabled = enabled
        lastShuffleChange = Date()
        let value = enabled ? "true" : "false"
        switch source {
        case .appleMusic: command("set shuffle enabled to \(value)")
        case .spotify: command("set shuffling to \(value)")
        }
    }

    /// Apple Music cycles off → all → one; Spotify's scripting only has repeat on or off.
    func cycleRepeat() {
        switch source {
        case .appleMusic:
            let next = repeatMode.next
            repeatMode = next
            command("set song repeat to \(next.rawValue)")
        case .spotify:
            let on = repeatMode == .off
            repeatMode = on ? .all : .off
            command("set repeating to \(on ? "true" : "false")")
        }
    }

    // MARK: Playlists

    func loadPlaylists() {
        guard isAppRunning(.appleMusic) else { return }
        isLoadingPlaylists = true
        let script = """
        tell application "Music"
            set us to character id 31
            set rs to character id 30
            set out to ""
            repeat with p in (every user playlist)
                try
                    if (special kind of p) is not folder then
                        set out to out & (persistent ID of p) & us & (name of p) & rs
                    end if
                end try
            end repeat
            return out
        end tell
        """
        queue.async { [weak self] in
            let (output, _) = Self.run(script)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.isLoadingPlaylists = false
                    guard let output else { return }
                    let found = Self.records(output).compactMap { fields -> MusicPlaylist? in
                        fields.count >= 2 ? MusicPlaylist(id: fields[0], name: fields[1]) : nil
                    }
                    self.playlists = [MusicPlaylist(id: MusicPlaylist.libraryID, name: "Library")] + found
                }
            }
        }
    }

    /// Plays a playlist from the start, honoring the current shuffle setting.
    func play(_ playlist: MusicPlaylist) {
        let target = playlist.id == MusicPlaylist.libraryID
            ? "library playlist 1"
            : "(first user playlist whose persistent ID is \"\(Self.escape(playlist.id))\")"
        command("play \(target)", in: .appleMusic)
        showNowPlayingSoon()
    }

    // MARK: Search

    /// Debounced search across the library and every playlist.
    func scheduleSearch() {
        searchTask?.cancel()
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            searchToken += 1
            searchResults = []
            hasSearched = false
            isSearching = false
            return
        }
        searchTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard !Task.isCancelled else { return }
            self?.search(trimmed)
        }
    }

    func search(_ text: String) {
        guard isAppRunning(.appleMusic) else { return }
        searchToken += 1
        let token = searchToken
        isSearching = true

        let script = """
        tell application "Music"
            set us to character id 31
            set rs to character id 30
            set out to ""
            set seen to {}
            set total to 0
            repeat with p in (every playlist)
                if total ≥ \(Self.maxSearchResults) then exit repeat
                try
                    if (special kind of p) is not folder then
                        set plID to persistent ID of p
                        if (class of p) is library playlist then set plID to "\(MusicPlaylist.libraryID)"
                        set found to (search p for "\(Self.escape(text))" only all)
                        repeat with t in found
                            if total ≥ \(Self.maxSearchResults) then exit repeat
                            set tid to persistent ID of t
                            if seen does not contain tid then
                                set end of seen to tid
                                set total to total + 1
                                set out to out & tid & us & (name of t) & us & (artist of t) & us & (album of t) & us & plID & rs
                            end if
                        end repeat
                    end if
                end try
            end repeat
            return out
        end tell
        """
        queue.async { [weak self] in
            let (output, _) = Self.run(script)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self, token == self.searchToken else { return }  // a newer search superseded this one
                    self.isSearching = false
                    self.hasSearched = true
                    self.searchResults = Self.records(output ?? "").compactMap { fields -> MusicSong? in
                        fields.count >= 5
                            ? MusicSong(id: fields[0], title: fields[1], artist: fields[2], album: fields[3], playlistID: fields[4])
                            : nil
                    }
                }
            }
        }
    }

    /// Plays a search result inside the playlist it was found in, so the sequence continues from it.
    func play(_ song: MusicSong) {
        let source = song.playlistID == MusicPlaylist.libraryID
            ? "library playlist 1"
            : "(first user playlist whose persistent ID is \"\(Self.escape(song.playlistID))\")"
        command("play (first track of \(source) whose persistent ID is \"\(Self.escape(song.id))\")", in: .appleMusic)
        showNowPlayingSoon()
    }

    func showNowPlayingSoon() {
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 500_000_000)
            self?.section = .nowPlaying
        }
    }

    // MARK: Previews (developer aid for `--snapshot`)

    func setPreview(source previewSource: MusicSource = .appleMusic) {
        source = previewSource
        isRunning = true; hasTrack = true; isPlaying = true
        title = "Vishay Khatam"; artist = "Naam Sujal & Aditya Pushkarna"; album = "MTV Hustle 4"
        duration = 200; syncedPosition = 64
        shuffleEnabled = true; repeatMode = .all; currentPlaylistName = "Rap"
        query = "love"; hasSearched = true
        searchResults = [
            MusicSong(id: "1", title: "Love Story", artist: "Taylor Swift", album: "Fearless", playlistID: "LIBRARY"),
            MusicSong(id: "2", title: "Crazy in Love", artist: "Beyoncé & JAY-Z", album: "Dangerously in Love", playlistID: "A"),
            MusicSong(id: "3", title: "Love Me Like You Do", artist: "Ellie Goulding", album: "Fifty Shades", playlistID: "A"),
            MusicSong(id: "4", title: "Pehla Nasha", artist: "Udit Narayan", album: "Jo Jeeta Wohi Sikandar", playlistID: "B")
        ]
        playlists = [MusicPlaylist(id: "LIBRARY", name: "Library"), MusicPlaylist(id: "1", name: "Favourite Songs"),
                     MusicPlaylist(id: "2", name: "Rap"), MusicPlaylist(id: "3", name: "Hindi"),
                     MusicPlaylist(id: "4", name: "Car"), MusicPlaylist(id: "5", name: "All Time")]
    }

    // MARK: AppleScript helpers

    /// Sends a command to `app`, or to the current source when `app` is nil.
    private func command(_ body: String, in app: MusicSource? = nil) {
        let target = app ?? source
        guard isAppRunning(target) else { return }
        let script = "tell application \"\(target.scriptName)\" to \(body)"
        queue.async { [weak self] in
            _ = Self.run(script)
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.poll() }
            }
        }
    }

    /// Escapes text for use inside an AppleScript string literal.
    private nonisolated static func escape(_ text: String) -> String {
        text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
    }

    private nonisolated static func records(_ output: String) -> [[String]] {
        output.components(separatedBy: recordSeparator)
            .filter { !$0.isEmpty }
            .map { $0.components(separatedBy: fieldSeparator) }
    }

    private nonisolated static func run(_ source: String) -> (String?, Int?) {
        var error: NSDictionary?
        guard let script = NSAppleScript(source: source) else { return (nil, -1) }
        let result = script.executeAndReturnError(&error)
        if let error {
            return (nil, error[NSAppleScript.errorNumber] as? Int ?? -1)
        }
        return (result.stringValue, nil)
    }

    private nonisolated static func runForData(_ source: String) -> Data? {
        var error: NSDictionary?
        guard let script = NSAppleScript(source: source) else { return nil }
        let result = script.executeAndReturnError(&error)
        guard error == nil, result.descriptorType != typeNull else { return nil }
        let data = result.data
        return data.isEmpty ? nil : data
    }
}
