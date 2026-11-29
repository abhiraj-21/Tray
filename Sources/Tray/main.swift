import AppKit

let application = NSApplication.shared

if let flag = CommandLine.arguments.firstIndex(of: "--snapshot") {
    // Developer aid: render the UI to PNG files and exit.
    let directory = CommandLine.arguments.indices.contains(flag + 1) ? CommandLine.arguments[flag + 1] : "snapshots"
    MainActor.assumeIsolated { DevSnapshot.run(outputDirectory: directory) }
    exit(0)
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
