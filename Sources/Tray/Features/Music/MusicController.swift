import AppKit
import Foundation

/// Talks to Apple Music through AppleScript (`NSAppleScript`).
///
/// Music is never launched implicitly: every script is gated on the app already running.
@MainActor
final class MusicController: ObservableObject {
    static let bundleID = "com.apple.Music"

    @Published private(set) var isRunning = false
    @Published private(set) var isPlaying = false
    @Published private(set) var hasTrack = false
    @Published private(set) var title = ""
    @Published private(set) var artist = ""
    @Published private(set) var album = ""
    @Published private(set) var duration: Double = 0
    @Published private(set) var artwork: NSImage?
    @Published private(set) var automationDenied = false

    /// Playback position at the last sync, interpolated by `currentPosition(at:)`.
    private var syncedPosition: Double = 0
    private var syncedAt = Date()
    private var trackKey = ""

    private let queue = DispatchQueue(label: "tray.music.applescript", qos: .userInitiated)
    private var timer: Timer?

    private static let separator = "\u{1F}"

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
            }
            return
        }
        isRunning = true

        let script = """
        tell application "Music"
            set d to character id 31
            if player state is stopped then return "stopped"
            set s to player state as text
            set t to current track
            set pos to player position as text
            set dur to duration of t as text
            return s & d & (name of t) & d & (artist of t) & d & (album of t) & d & pos & d & dur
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
        if output == "stopped" {
            isPlaying = false
            hasTrack = false
            return
        }
        let parts = output.components(separatedBy: Self.separator)
        guard parts.count >= 6 else { return }

        let state = parts[0].lowercased()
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

    // MARK: Controls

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

    // MARK: AppleScript helpers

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
