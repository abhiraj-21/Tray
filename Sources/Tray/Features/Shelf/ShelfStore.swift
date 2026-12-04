import AppKit
import Foundation

struct ShelfItem: Identifiable, Equatable {
    let id: UUID
    let url: URL
    var name: String { url.lastPathComponent }
}

/// Temporary file shelf. Dropped files are copied into
/// `~/Library/Application Support/Tray/Shelf/<uuid>/` so they survive the original moving.
@MainActor
final class ShelfStore: ObservableObject {
    @Published private(set) var items: [ShelfItem] = []

    private let fileManager = FileManager.default

    init() {
        loadExisting()
    }

    func add(urls: [URL]) {
        for source in urls {
            let id = UUID()
            let folder = AppPaths.shelf.appendingPathComponent(id.uuidString, isDirectory: true)
            let destination = folder.appendingPathComponent(source.lastPathComponent)
            do {
                try fileManager.createDirectory(at: folder, withIntermediateDirectories: true)
                try fileManager.copyItem(at: source, to: destination)
                items.insert(ShelfItem(id: id, url: destination), at: 0)
            } catch {
                try? fileManager.removeItem(at: folder)
                NSLog("Tray: could not add \(source.lastPathComponent) to shelf: \(error.localizedDescription)")
            }
        }
    }

    func remove(_ item: ShelfItem) {
        try? fileManager.removeItem(at: item.url.deletingLastPathComponent())
        items.removeAll { $0.id == item.id }
    }

    func clear() {
        for item in items {
            try? fileManager.removeItem(at: item.url.deletingLastPathComponent())
        }
        items.removeAll()
    }

    func reveal(_ item: ShelfItem) {
        NSWorkspace.shared.activateFileViewerSelecting([item.url])
    }

    private func loadExisting() {
        let root = AppPaths.shelf
        guard let folders = try? fileManager.contentsOfDirectory(
            at: root, includingPropertiesForKeys: [.contentModificationDateKey]) else { return }

        var loaded: [(ShelfItem, Date)] = []
        for folder in folders {
            guard let id = UUID(uuidString: folder.lastPathComponent),
                  let file = (try? fileManager.contentsOfDirectory(
                    at: folder, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]))?.first
            else { continue }
            let date = (try? folder.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
            loaded.append((ShelfItem(id: id, url: file), date))
        }
        items = loaded.sorted { $0.1 > $1.1 }.map(\.0)
    }
}
