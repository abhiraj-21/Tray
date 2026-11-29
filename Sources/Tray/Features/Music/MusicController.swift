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

/// Talks to Apple Music through AppleScript (`NSAppleScript`).
///
/// Music is never launched implicitly: every script is gated on the app already running.
@MainActor
final class MusicController: ObservableObject {
    static let bundleID = "com.apple.Music"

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
        // Music posts this the moment the track or state changes.
        DistributedNotificationCenter.default().addObserver(
            forName: NSNotification.Name("com.apple.Music.playerInfo"), object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
        poll()
    }

    func currentPosition(at date: Date) -> Double {
        guard isPlaying else { return syncedPosition }
        return min(duration > 0 ? duration : .infinity, syncedPosition + date.timeIntervalSince(syncedAt))
    }

    // MARK: Polling

    private func musicIsRunning() -> Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: Self.bundleID).isEmpty
    }

    func poll() {
        guard musicIsRunning() else {
            if isRunning || isPlaying || hasTrack {
                isRunning = false
                isPlaying = false
                hasTrack = false
                title = ""; artist = ""; album = ""; artwork = nil; trackKey = ""
                currentPlaylistName = ""
            }
            return
        }
        isRunning = true

        let script = """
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
            set tail to shuf & d & rep & d & pl
            if player state is stopped then return "stopped" & d & "" & d & "" & d & "" & d & "0" & d & "0" & d & tail
            set s to player state as text
            set t to current track
            set pos to player position as text
            set dur to duration of t as text
            return s & d & (name of t) & d & (artist of t) & d & (album of t) & d & pos & d & dur & d & tail
        end tell
        """
        queue.async { [weak self] in
            let (output, errorNumber) = Self.run(script)
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.apply(output: output, errorNumber: errorNumber) }
            }
        }
    }

    private func apply(output: String?, errorNumber: Int?) {
        if let errorNumber {
            // -1743: not authorized to send Apple events.
            automationDenied = (errorNumber == -1743)
            return
        }
        automationDenied = false
        guard let output else { return }
        let parts = output.components(separatedBy: Self.fieldSeparator)
        guard parts.count >= 9 else { return }

        // Don't let a poll that raced a shuffle toggle flip the button back.
        if Date().timeIntervalSince(lastShuffleChange) > 2 { shuffleEnabled = parts[6] == "1" }
        repeatMode = MusicRepeat(rawValue: parts[7].lowercased()) ?? .off
        currentPlaylistName = parts[8]

        let state = parts[0].lowercased()
        if state == "stopped" {
            isPlaying = false
            hasTrack = false
            return
        }

        let newTitle = parts[1], newArtist = parts[2], newAlbum = parts[3]
        syncedPosition = Self.number(parts[4])
        syncedAt = Date()
        duration = Self.number(parts[5])
        isPlaying = state.contains("playing") || state.contains("forward") || state.contains("rewind")
        hasTrack = true
        title = newTitle; artist = newArtist; album = newAlbum

        let key = "\(newTitle)|\(newArtist)|\(newAlbum)"
        if key != trackKey {
            trackKey = key
            artwork = nil
            fetchArtwork(for: key)
        }
    }

    private static func number(_ text: String) -> Double {
        Double(text.replacingOccurrences(of: ",", with: ".")) ?? 0
    }

    private func fetchArtwork(for key: String) {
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

    func openMusic() {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.bundleID) else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }

    // MARK: Shuffle / repeat

    /// Shuffle on = random order; off = play in sequence.
    func setShuffle(_ enabled: Bool) {
        shuffleEnabled = enabled
        lastShuffleChange = Date()
        command("set shuffle enabled to \(enabled ? "true" : "false")")
    }

    func cycleRepeat() {
        let next = repeatMode.next
        repeatMode = next
        command("set song repeat to \(next.rawValue)")
    }

    // MARK: Playlists

    func loadPlaylists() {
        guard musicIsRunning() else { return }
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
        command("play \(target)")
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
        guard musicIsRunning() else { return }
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
        command("play (first track of \(source) whose persistent ID is \"\(Self.escape(song.id))\")")
        showNowPlayingSoon()
    }

    private func showNowPlayingSoon() {
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 500_000_000)
            self?.section = .nowPlaying
        }
    }

    // MARK: Previews (developer aid for `--snapshot`)

    func setPreview() {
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

    private func command(_ body: String) {
        guard musicIsRunning() else { return }
        let script = "tell application \"Music\" to \(body)"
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
