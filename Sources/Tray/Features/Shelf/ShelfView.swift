import SwiftUI
import AppKit

struct ShelfView: View {
    @ObservedObject var shelf: ShelfStore

    var body: some View {
        VStack(spacing: 8) {
            if shelf.items.isEmpty {
                EmptyState(symbol: "tray.and.arrow.down",
                           text: "Drop files on the notch to park them here.\nDrag them out whenever you need them.")
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(shelf.items) { item in
                            ShelfTile(shelf: shelf, item: item)
                        }
                    }
                    .padding(.vertical, 4)
                }
                .frame(maxHeight: .infinity)

                HStack {
                    Text("\(shelf.items.count) item\(shelf.items.count == 1 ? "" : "s")")
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.5))
                    Spacer()
                    Button("Clear Shelf") { shelf.clear() }
                        .buttonStyle(PillButtonStyle(tint: .red))
                }
            }
        }
    }
}

private struct ShelfTile: View {
    @ObservedObject var shelf: ShelfStore
    let item: ShelfItem
    @State private var hovering = false

    var body: some View {
        ZStack(alignment: .topTrailing) {
            VStack(spacing: 5) {
                Image(nsImage: icon)
                    .resizable()
                    .frame(width: 52, height: 52)
                Text(item.name)
                    .font(.system(size: 10))
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .frame(width: 74)
            }
            .padding(8)
            .background(RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(Color.white.opacity(hovering ? 0.14 : 0.07)))
            // Native AppKit drag source (see FileDragSource) — drag out, double-click to reveal.
            .overlay(FileDragSource(url: item.url, icon: icon, iconSize: 52, topInset: 8,
                                    onDoubleClick: { shelf.reveal(item) }))

            if hovering {
                Button { shelf.remove(item) } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.white, .black.opacity(0.7))
                }
                .buttonStyle(.plain)
                .padding(.top, 2)
                .padding(.trailing, 13)
            }
        }
        .onHover { hovering = $0 }
        .help("Drag into another app or Finder · double-click to reveal")
    }

    private var icon: NSImage { NSWorkspace.shared.icon(forFile: item.url.path) }
}

/// Drags the file out as a plain file-URL pasteboard item, exactly like Finder does.
///
/// SwiftUI's `onDrag` wraps files in an `NSItemProvider`, which sandboxed receivers such as WhatsApp
/// can't open (they report "This document cannot be shared"). AppKit's own file-URL pasteboard writer
/// lets the system grant the receiving app access to the file, so every file type works.
private struct FileDragSource: NSViewRepresentable {
    let url: URL
    let icon: NSImage
    let iconSize: CGFloat
    let topInset: CGFloat
    let onDoubleClick: () -> Void

    func makeNSView(context: Context) -> DragView { DragView() }

    func updateNSView(_ view: DragView, context: Context) {
        view.url = url
        view.icon = icon
        view.iconSize = iconSize
        view.topInset = topInset
        view.onDoubleClick = onDoubleClick
    }

    final class DragView: NSView, NSDraggingSource {
        var url: URL?
        var icon: NSImage?
        var iconSize: CGFloat = 52
        var topInset: CGFloat = 8
        var onDoubleClick: () -> Void = {}

        private var mouseDownPoint: NSPoint?
        private var didDrag = false

        override var isFlipped: Bool { true }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        override func mouseDown(with event: NSEvent) {
            mouseDownPoint = convert(event.locationInWindow, from: nil)
            didDrag = false
            if event.clickCount == 2 { onDoubleClick() }
        }

        override func mouseDragged(with event: NSEvent) {
            guard !didDrag, let start = mouseDownPoint, let url else { return }
            let point = convert(event.locationInWindow, from: nil)
            guard hypot(point.x - start.x, point.y - start.y) > 3 else { return }
            didDrag = true

            let item = NSDraggingItem(pasteboardWriter: url as NSURL)
            let frame = NSRect(x: (bounds.width - iconSize) / 2, y: topInset, width: iconSize, height: iconSize)
            item.setDraggingFrame(frame, contents: icon)
            beginDraggingSession(with: [item], event: event, source: self)
        }

        func draggingSession(_ session: NSDraggingSession,
                             sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
            context == .outsideApplication ? [.copy, .generic] : .copy
        }
    }
}
