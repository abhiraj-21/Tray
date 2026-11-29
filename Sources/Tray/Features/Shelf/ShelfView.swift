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
        VStack(spacing: 5) {
            ZStack(alignment: .topTrailing) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: item.url.path))
                    .resizable()
                    .frame(width: 52, height: 52)
                if hovering {
                    Button { shelf.remove(item) } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.white, .black.opacity(0.7))
                    }
                    .buttonStyle(.plain)
                    .offset(x: 6, y: -6)
                }
            }
            Text(item.name)
                .font(.system(size: 10))
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .frame(width: 74)
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 11, style: .continuous)
            .fill(Color.white.opacity(hovering ? 0.14 : 0.07)))
        .onHover { hovering = $0 }
        .onDrag {
            NSItemProvider(contentsOf: item.url) ?? NSItemProvider(object: item.url as NSURL)
        }
        .onTapGesture(count: 2) { shelf.reveal(item) }
        .help("Drag into another app or Finder · double-click to reveal")
    }
}
