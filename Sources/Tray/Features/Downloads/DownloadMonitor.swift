import Foundation

/// Publishes real, determinate download progress for the notch's bottom-edge progress bar.
///
/// `progress` is a fraction from `0.0` to `1.0`, or `nil` when no source can report a size.
/// Sources, in priority order:
///
/// 1. **File progress published by the downloading app** (`NSProgress`). Every app that shows download
///    progress in Finder publishes this (Safari, Chrome, Firefox, …). Tray subscribes to the Downloads
///    folder with `Progress.addSubscriber(forFileURL:)` and receives live `fractionCompleted` updates.
/// 2. **Safari's `.download` bundle**, whose `Info.plist` holds total and received byte counts.
///
/// A partial file with no readable size (`.crdownload`, `.part`) still marks a download as active, but
/// `progress` stays `nil` — the notch then shows only its idle track instead of inventing a percentage.
@MainActor
final class DownloadMonitor: ObservableObject {
    /// `true` while a download is in flight (and briefly after it completes so the bar can reach 100%).
    @Published private(set) var isActive = false
    /// Fraction completed, `0.0 ... 1.0`; `nil` if the size is unknown.
    @Published private(set) var progress: Double?
    @Published private(set) var activeNames: [String] = []

    private static let partialExtensions: Set<String> = ["download", "crdownload", "part", "partial", "opdownload"]

    private let directory: URL?
    private var source: DispatchSourceFileSystemObject?
    private var descriptor: CInt = -1
    private var pollTimer: Timer?
    private var finishTask: Task<Void, Never>?
    private var finishing = false
    private var lastPublishedFraction: Double = 0

    /// Progress objects published by other apps for files in the folder.
    private final class Tracked {
        let progress: Progress
        var observation: NSKeyValueObservation?
        init(_ progress: Progress) { self.progress = progress }
    }
    private var tracked: [ObjectIdentifier: Tracked] = [:]
    private var subscription: Any?

    init(directory: URL? = nil) {
        if let directory {
            self.directory = directory
        } else if let override = ProcessInfo.processInfo.environment["TRAY_DOWNLOADS_DIR"] {
            self.directory = URL(fileURLWithPath: override, isDirectory: true)
        } else {
            self.directory = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
        }
    }

    func start() {
        guard source == nil, let directory else { return }

        descriptor = open(directory.path, O_EVTONLY)
        if descriptor >= 0 {
            let source = DispatchSource.makeFileSystemObjectSource(
                fileDescriptor: descriptor,
                eventMask: [.write, .rename, .delete, .extend],
                queue: .main)
            source.setEventHandler { [weak self] in
                MainActor.assumeIsolated { self?.refresh() }
            }
            source.setCancelHandler { [descriptor] in close(descriptor) }
            source.resume()
            self.source = source
        }

        subscribeToFileProgress(in: directory)
        refresh()
    }

    func stop() {
        source?.cancel()
        source = nil
        if let subscription { Progress.removeSubscriber(subscription) }
        subscription = nil
        tracked.values.forEach { $0.observation?.invalidate() }
        tracked.removeAll()
        pollTimer?.invalidate()
        pollTimer = nil
    }

    /// Developer aid for `--snapshot`: shows a fixed progress without touching the Downloads folder.
    func setPreview(progress value: Double?) {
        isActive = true
        progress = value
    }

    // MARK: NSProgress subscription (real byte-level progress)

    private func subscribeToFileProgress(in directory: URL) {
        subscription = Progress.addSubscriber(forFileURL: directory) { [weak self] published in
            // Called on an arbitrary queue when an app publishes (or re-publishes) file progress.
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.track(published) }
            }
            return {
                DispatchQueue.main.async {
                    MainActor.assumeIsolated { self?.untrack(published) }
                }
            }
        }
    }

    private func track(_ progress: Progress) {
        // Ignore Finder copies/uploads that happen to touch the folder.
        let operation = progress.userInfo[.fileOperationKindKey] as? Progress.FileOperationKind
        if operation == .copying || operation == .uploading { return }

        let id = ObjectIdentifier(progress)
        guard tracked[id] == nil else { return }

        let entry = Tracked(progress)
        entry.observation = progress.observe(\.fractionCompleted, options: [.new]) { [weak self] _, _ in
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.refresh() }
            }
        }
        tracked[id] = entry
        refresh()
    }

    private func untrack(_ progress: Progress) {
        let id = ObjectIdentifier(progress)
        guard let entry = tracked[id] else { return }
        // Remember the last value so completion and cancellation can be told apart.
        lastPublishedFraction = max(lastPublishedFraction, entry.progress.fractionCompleted)
        entry.observation?.invalidate()
        tracked[id] = nil
        refresh()
    }

    // MARK: Aggregation

    private func refresh() {
        guard let directory else { return }
        let contents = (try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
        let partials = contents.filter { Self.partialExtensions.contains($0.pathExtension.lowercased()) }

        guard !partials.isEmpty || !tracked.isEmpty else {
            if isActive && !finishing { finish(in: directory) }
            return
        }

        finishTask?.cancel()
        finishing = false

        activeNames = partials.map { $0.deletingPathExtension().lastPathComponent }
        isActive = true
        let value = publishedProgress() ?? safariProgress(for: partials)
        progress = value
        if let value { lastPublishedFraction = max(lastPublishedFraction, value) }
        ensurePolling()
    }

    /// Weighted average over every progress object that reports a known size.
    private func publishedProgress() -> Double? {
        var completed: Double = 0
        var total: Double = 0
        for entry in tracked.values where !entry.progress.isIndeterminate && entry.progress.totalUnitCount > 0 {
            completed += Double(entry.progress.completedUnitCount)
            total += Double(entry.progress.totalUnitCount)
        }
        guard total > 0 else { return nil }
        return min(1, max(0, completed / total))
    }

    private func safariProgress(for partials: [URL]) -> Double? {
        var loaded: Double = 0
        var total: Double = 0
        for url in partials {
            guard let known = Self.safariBytes(for: url) else { continue }
            loaded += known.loaded
            total += known.total
        }
        guard total > 0 else { return nil }
        return min(1, max(0, loaded / total))
    }

    /// Safari stores byte counts in `<name>.download/Info.plist`.
    private static func safariBytes(for url: URL) -> (loaded: Double, total: Double)? {
        guard url.pathExtension.lowercased() == "download" else { return nil }
        let plistURL = url.appendingPathComponent("Info.plist")
        guard let data = try? Data(contentsOf: plistURL),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let total = (plist["DownloadEntryProgressTotalToLoad"] as? NSNumber)?.doubleValue,
              total > 0 else { return nil }

        let loaded = (plist["DownloadEntryProgressBytesSoFar"] as? NSNumber)?.doubleValue ?? folderSize(url)
        return (loaded, total)
    }

    private static func folderSize(_ url: URL) -> Double {
        let files = (try? FileManager.default.contentsOfDirectory(
            at: url, includingPropertiesForKeys: [.fileSizeKey])) ?? []
        return files.reduce(0) { sum, file in
            sum + Double((try? file.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0)
        }
    }

    private func ensurePolling() {
        guard pollTimer == nil else { return }
        // Directory events don't fire while a file grows in place; Safari's plist also needs polling.
        pollTimer = Timer.scheduledTimer(withTimeInterval: 0.7, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
    }

    // MARK: Completion

    /// Everything is gone: the download either completed (final file exists, or it was essentially done)
    /// or was cancelled. Completed fills to 100% before fading; cancelled fades at once.
    private func finish(in directory: URL) {
        finishing = true
        pollTimer?.invalidate()
        pollTimer = nil

        let finalFileExists = activeNames.contains {
            FileManager.default.fileExists(atPath: directory.appendingPathComponent($0).path)
        }
        let completed = finalFileExists || max(progress ?? 0, lastPublishedFraction) > 0.95

        if completed { progress = 1 }
        finishTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: completed ? 1_000_000_000 : 50_000_000)
            guard !Task.isCancelled else { return }
            self?.isActive = false
            self?.progress = nil
            self?.activeNames = []
            self?.lastPublishedFraction = 0
            self?.finishing = false
        }
    }
}
