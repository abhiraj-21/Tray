import AppKit

let application = NSApplication.shared

if let flag = CommandLine.arguments.firstIndex(of: "--snapshot") {
    // Developer aid: render the UI to PNG files and exit.
    let directory = CommandLine.arguments.indices.contains(flag + 1) ? CommandLine.arguments[flag + 1] : "snapshots"
    MainActor.assumeIsolated { DevSnapshot.run(outputDirectory: directory) }
    exit(0)
}

if CommandLine.arguments.contains("--habit-test") {
    // Developer aid: verify the habit scheduling rules and exit.
    exit(DevHabitTest.run())
}

if CommandLine.arguments.contains("--todo-test") {
    // Developer aid: verify the to-do ordering rules and exit.
    exit(DevTodoTest.run())
}

if CommandLine.arguments.contains("--calendar-test") {
    // Developer aid: verify the event reminder rules and exit.
    exit(MainActor.assumeIsolated { DevCalendarTest.run() })
}

if CommandLine.arguments.contains("--spotify-test") {
    // Developer aid: verify Spotify links, sign-in helpers and work music rules, then exit.
    Task { @MainActor in exit(await DevSpotifyTest.run()) }
    application.run()
}

if let flag = CommandLine.arguments.firstIndex(of: "--music-test"),
   CommandLine.arguments.indices.contains(flag + 1) {
    // Developer aid: exercise the read-only Music search/playlist calls and print the results.
    let query = CommandLine.arguments[flag + 1]
    MainActor.assumeIsolated { DevMusicTest.run(query: query) }
    application.run()
}

if let flag = CommandLine.arguments.firstIndex(of: "--watch-downloads"),
   CommandLine.arguments.indices.contains(flag + 1) {
    // Developer aid: print the download monitor's published progress for a folder.
    let folder = URL(fileURLWithPath: CommandLine.arguments[flag + 1], isDirectory: true)
    MainActor.assumeIsolated { DevDownloadWatch.run(folder: folder) }
    application.run()
}

MainActor.assumeIsolated {
    let delegate = AppDelegate()
    // `NSApplication.delegate` is weak; keep a strong reference for the app's lifetime.
    AppDelegate.retained = delegate
    application.delegate = delegate
    application.setActivationPolicy(.accessory)
}
application.run()
