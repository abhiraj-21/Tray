import AppKit
import SwiftUI

/// Borderless, floating panel that hosts the notch UI.
final class NotchPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    /// Never let AppKit nudge the panel below the menu bar.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }
}

/// Hosting view that accepts file drops anywhere on the notch (NSDraggingDestination).
final class DropHostingView<Content: View>: NSHostingView<Content> {
    var onFilesDropped: (([URL]) -> Void)?
    var onDragStateChanged: ((Bool) -> Void)?
    /// Files already inside this folder are our own shelf items being dragged out.
    var ignoredFolder: URL?

    required init(rootView: Content) {
        super.init(rootView: rootView)
        registerForDraggedTypes([.fileURL])
    }

    @MainActor required dynamic init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    private func fileURLs(from sender: NSDraggingInfo) -> [URL] {
        let options: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true]
        let urls = sender.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: options) as? [URL] ?? []
        guard let folder = ignoredFolder?.standardizedFileURL.path else { return urls }
        return urls.filter { !$0.standardizedFileURL.path.hasPrefix(folder) }
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard !fileURLs(from: sender).isEmpty else { return [] }
        onDragStateChanged?(true)
        return .copy
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        fileURLs(from: sender).isEmpty ? [] : .copy
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        onDragStateChanged?(false)
    }

    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
        !fileURLs(from: sender).isEmpty
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let urls = fileURLs(from: sender)
        onDragStateChanged?(false)
        guard !urls.isEmpty else { return false }
        onFilesDropped?(urls)
        return true
    }
}
