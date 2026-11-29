import SwiftUI

struct AppDockView: View {
    @ObservedObject var dock: DockStore

    var body: some View {
        VStack(spacing: 10) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(dock.items) { item in
                        DockTile(dock: dock, item: item)
                    }
                    Button { dock.addFavoriteViaPicker() } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 16, weight: .medium))
                            .frame(width: 48, height: 48)
                            .background(RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(Color.white.opacity(0.08)))
                    }
                    .buttonStyle(.plain)
                    .help("Pin an app")
                }
                .padding(.vertical, 6)
            }
            .frame(maxHeight: .infinity)

            Text("Click to launch or switch · right-click to pin or unpin")
                .font(.system(size: 10))
                .foregroundStyle(.white.opacity(0.4))
        }
    }
}

private struct DockTile: View {
    @ObservedObject var dock: DockStore
    let item: DockItem
    @State private var hovering = false

    var body: some View {
        Button { dock.open(item) } label: {
            VStack(spacing: 4) {
                Image(nsImage: item.icon)
                    .resizable()
                    .frame(width: 48, height: 48)
                    .scaleEffect(hovering ? 1.12 : 1)
                    .animation(.spring(response: 0.25, dampingFraction: 0.6), value: hovering)
                Circle()
                    .fill(Color.white.opacity(item.isRunning ? 0.8 : 0))
                    .frame(width: 4, height: 4)
            }
            .frame(width: 60)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(item.name)
        .contextMenu {
            Button(item.isFavorite ? "Unpin from Tray" : "Pin to Tray") { dock.togglePin(item) }
        }
    }
}
