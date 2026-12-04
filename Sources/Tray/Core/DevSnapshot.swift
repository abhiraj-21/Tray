import SwiftUI
import AppKit

/// Developer aid: `Tray --snapshot <dir>` renders the collapsed notch and every tab to PNG files
/// (no screen-recording permission needed) and exits.
@MainActor
enum DevSnapshot {
    static func run(outputDirectory: String) {
        let model = AppModel.shared
        let directory = URL(fileURLWithPath: outputDirectory, isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        model.metrics = NotchMetrics(hasNotch: true, notchWidth: 190, notchHeight: 32)

        model.layout = .collapsed
        render(model, name: "collapsed", to: directory)

        model.nudge = Nudge(title: "Drink water", message: "Every 35 min", symbol: "drop.fill", tint: .mint)
        model.layout = .banner
        render(model, name: "banner", to: directory)
        model.nudge = nil

        model.nudge = Nudge(title: "Drink water", message: "Every 35 min · Weekdays", symbol: "drop.fill", emoji: "💧", tint: .mint, habitID: UUID())
        model.layout = .banner
        render(model, name: "banner-emoji", to: directory)
        model.nudge = nil

        let soon = Date()
        let sample = [
            CalendarEvent(id: "a", title: "Write quarterly report", start: soon, end: soon.addingTimeInterval(45 * 60),
                          calendarID: "w", calendarName: "Work", provider: .google),
            CalendarEvent(id: "b", title: "Study session", start: soon.addingTimeInterval(7200),
                          end: soon.addingTimeInterval(12600), calendarID: "h", calendarName: "Home", provider: .apple)
        ]
        model.calendar.setPreview(events: sample, calendars: [
            CalendarInfo(id: "h", title: "Home", account: "iCloud", provider: .apple),
            CalendarInfo(id: "w", title: "Work", account: "Google", provider: .google)
        ])
        model.layout = .collapsed
        model.showEventPrompt(sample[0])
        render(model, name: "banner-event", to: directory)
        model.nudge = Nudge(title: "Drink water", message: "Every 35 min", symbol: "drop.fill", tint: .mint)
        render(model, name: "banner-event-and-nudge", to: directory)
        model.nudge = nil
        model.layout = .expanded
        model.tab = .calendar
        render(model, name: "calendar-reminder-expanded", to: directory)
        model.showEventPrompt(nil)
        model.layout = .collapsed

        let focusList = SpotifyPlaylist(name: "Deep Focus", uri: "spotify:playlist:a1")
        let lists = [SpotifyPlaylist(name: "Lo-fi beats", uri: "spotify:playlist:a2"),
                     SpotifyPlaylist(name: "Coding mix", uri: "spotify:playlist:a3"),
                     SpotifyPlaylist(name: "Piano", uri: "spotify:playlist:a4")]
        model.workMusic.setPreview(saved: [focusList], selected: focusList)
        model.spotify.setPreview(playlists: lists, results: [], connected: false)
        model.layout = .expanded
        model.tab = .focus
        model.pomodoro.startSession(title: "Write quarterly report", duration: 5400)
        render(model, name: "focus-work-music", to: directory)
        model.pomodoro.reset()
        model.music.setPreview(source: .spotify)
        model.tab = .music
        model.spotify.showsAccount = true
        render(model, name: "spotify-account", to: directory)
        model.spotify.showsAccount = false
        model.spotify.setPreview(playlists: lists, results: [], connected: true)
        model.music.section = .playlists
        render(model, name: "spotify-playlists", to: directory)
        model.spotify.setPreview(playlists: lists, results: [
            SpotifyTrack(uri: "spotify:track:t1", title: "Weightless", artist: "Marconi Union", album: "Weightless", albumURI: nil)
        ], connected: true)
        model.music.section = .search
        render(model, name: "spotify-search", to: directory)
        model.music.section = .nowPlaying
        model.layout = .collapsed

        // Cat poses, large.
        let cats = HStack(spacing: 16) {
            ForEach([PetState.sleeping, .music, .focusing, .celebrating], id: \.self) { state in
                CatView(state: state).frame(width: 200, height: 150)
            }
        }
        .padding(20)
        .background(Color.black)
        renderView(cats, size: CGSize(width: 900, height: 190), name: "cats", to: directory)

        model.pomodoro.start()
        model.layout = .collapsed
        render(model, name: "collapsed-focus", to: directory)
        model.pomodoro.reset()

        model.downloads.setPreview(progress: 0)
        render(model, name: "download-00", to: directory)
        model.downloads.setPreview(progress: 1)
        render(model, name: "download-100", to: directory)
        model.downloads.setPreview(progress: 0.25)
        render(model, name: "download-25", to: directory)
        model.downloads.setPreview(progress: 0.05)
        render(model, name: "download-05", to: directory)
        model.downloads.setPreview(progress: 0.5)
        render(model, name: "download-50", to: directory)
        model.layout = .expanded
        render(model, name: "download-50-expanded", to: directory)
        model.layout = .collapsed
        model.downloads.setPreview(progress: nil)
        render(model, name: "download-unknown", to: directory)

        model.music.setPreview()
        model.habits.setPreview([
            Habit(title: "Drink water", emoji: "💧", rule: .interval(minutes: 35), weekdays: Weekday.workdays.sorted(),
                  lastFired: Date()),
            Habit(title: "Go to gym", rule: .daily(hour: 16, minute: 0), weekdays: [2, 4, 6]),
            Habit(title: "Stretch", emoji: "🤸", rule: .interval(minutes: 60),
                  snoozedUntil: Date().addingTimeInterval(1500))
        ], quiet: QuietHours(enabled: true, startMinute: 22 * 60, endMinute: 7 * 60))
        model.layout = .expanded
        model.tab = .music
        for section in MusicSection.allCases {
            model.music.section = section
            render(model, name: "music-\(section.rawValue.replacingOccurrences(of: " ", with: "-").lowercased())", to: directory)
        }
        model.music.section = .nowPlaying

        model.tab = .tasks
        model.celebrate()
        render(model, name: "tasks-celebrating", to: directory)

        for tab in NotchTab.allCases {
            model.tab = tab
            render(model, name: "tab-\(tab.rawValue)", to: directory)
        }
    }

    private static func render(_ model: AppModel, name: String, to directory: URL) {
        let view = ZStack {
            Color(white: 0.35)
            NotchRootView().environmentObject(model)
        }

        renderView(view, size: NotchGeometry.windowSize, name: name, to: directory)
    }

    private static func renderView<V: View>(_ view: V, size: CGSize, name: String, to directory: URL) {
        let renderer = ImageRenderer(content: view.frame(width: size.width, height: size.height))
        renderer.scale = 2
        guard let cgImage = renderer.cgImage else { return }
        let rep = NSBitmapImageRep(cgImage: cgImage)
        if let data = rep.representation(using: .png, properties: [:]) {
            try? data.write(to: directory.appendingPathComponent("\(name).png"))
        }
    }
}
