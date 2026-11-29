import AppKit

struct DockItem: Identifiable, Equatable {
    let id: String              // bundle URL path
    let name: String
    let icon: NSImage
    let isRunning: Bool
    let isFavorite: Bool
    let url: URL
}

/// Favorites plus running apps ordered by most recent use.
@MainActor
final class DockStore: ObservableObject {
    @Published private(set) var items: [DockItem] = []

    private var favoritePaths: [String] {
        didSet { UserDefaults.standard.set(favoritePaths, forKey: "dock.favorites") }
    }
    private var lastActivated: [String: Date] = [:]

    init() {
        let saved = UserDefaults.standard.stringArray(forKey: "dock.favorites")
        favoritePaths = saved ?? [
            "/System/Applications/Music.app",
            "/System/Cryptexes/App/System/Applications/Safari.app",
            "/System/Applications/Utilities/Terminal.app",
            "/System/Library/CoreServices/Finder.app"
        ].filter { FileManager.default.fileExists(atPath: $0) }
    }

    func start() {
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            MainActor.assumeIsolated {
                if let path = app?.bundleURL?.path { self?.lastActivated[path] = Date() }
                self?.refresh()
            }
        }
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refresh() }
            }
        }
        refresh()
    }

    func refresh() {
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let running = NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular && $0.processIdentifier != ownPID && $0.bundleURL != nil
        }
        let runningByPath = Dictionary(running.compactMap { app in app.bundleURL.map { ($0.path, app) } },
                                       uniquingKeysWith: { first, _ in first })

        var result: [DockItem] = favoritePaths.compactMap { path in
            guard FileManager.default.fileExists(atPath: path) else { return nil }
            return makeItem(path: path, running: runningByPath[path] != nil, favorite: true)
        }

        let others = running
            .compactMap { $0.bundleURL?.path }
            .filter { !favoritePaths.contains($0) }
            .sorted { (lastActivated[$0] ?? .distantPast) > (lastActivated[$1] ?? .distantPast) }
        result += others.map { makeItem(path: $0, running: true, favorite: false) }

        if result != items { items = result }
    }

    private func makeItem(path: String, running: Bool, favorite: Bool) -> DockItem {
        let url = URL(fileURLWithPath: path)
        let name = FileManager.default.displayName(atPath: path).replacingOccurrences(of: ".app", with: "")
        return DockItem(id: path, name: name, icon: NSWorkspace.shared.icon(forFile: path),
                        isRunning: running, isFavorite: favorite, url: url)
    }

    // MARK: Actions

    func open(_ item: DockItem) {
        if let running = NSWorkspace.shared.runningApplications.first(where: { $0.bundleURL?.path == item.id }) {
            running.activate(options: [.activateAllWindows])
        } else {
            NSWorkspace.shared.openApplication(at: item.url, configuration: NSWorkspace.OpenConfiguration())
        }
    }

    func togglePin(_ item: DockItem) {
        if item.isFavorite {
            favoritePaths.removeAll { $0 == item.id }
        } else {
            favoritePaths.append(item.id)
        }
        refresh()
    }

    func addFavoriteViaPicker() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = false
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.message = "Choose an app to pin to Tray"
        guard panel.runModal() == .OK, let url = panel.url, !favoritePaths.contains(url.path) else { return }
        favoritePaths.append(url.path)
        refresh()
    }
}
