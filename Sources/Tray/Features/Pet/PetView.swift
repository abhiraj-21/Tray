import SwiftUI
import AppKit

/// Pet shown on the collapsed notch. Uses the built-in cat unless a custom sprite is installed.
struct PetView: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject private var pets = AppModel.shared.pets
    @ObservedObject private var music = AppModel.shared.music

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 20)) { timeline in
            let state = model.petState(at: timeline.date)
            if pets.hasCustomPet {
                CustomPetView(store: pets, state: state, date: timeline.date)
            } else {
                CatView(state: state)
            }
        }
        .allowsHitTesting(false)
    }
}

/// Plays a user-supplied pet and applies the same reactive motion as the cat.
struct CustomPetView: View {
    @ObservedObject var store: PetStore
    let state: PetState
    let date: Date

    var body: some View {
        let t = date.timeIntervalSinceReferenceDate
        content(t)
            .modifier(PetMotion(state: state, t: t))
    }

    @ViewBuilder
    private func content(_ t: Double) -> some View {
        switch store.kind {
        case .animatedGIF:
            if let image = store.image { AnimatedImageView(image: image) }
        case .staticImage:
            if let image = store.image {
                Image(nsImage: image).resizable().interpolation(.none).scaledToFit()
            }
        case .spriteSheet:
            if !store.frames.isEmpty {
                let index = Int(t * 8) % store.frames.count
                Image(decorative: store.frames[index], scale: 1).resizable().interpolation(.none).scaledToFit()
            }
        case nil:
            EmptyView()
        }
    }
}

private struct PetMotion: ViewModifier {
    let state: PetState
    let t: Double

    func body(content: Content) -> some View {
        switch state {
        case .sleeping:
            content
                .scaleEffect(y: 1 + 0.04 * sin(t * 1.8), anchor: .bottom)
                .opacity(0.8)
        case .music:
            content
                .rotationEffect(.degrees(6 * sin(t * 2 * .pi * 1.7)), anchor: .bottom)
                .offset(y: -abs(sin(t * 2 * .pi * 1.7)) * 2)
        case .focusing:
            content.scaleEffect(1 + 0.025 * sin(t * 3), anchor: .bottom)
        case .celebrating:
            content.offset(y: -abs(sin(t * 2 * .pi * 1.6)) * 7)
        }
    }
}

/// `NSImageView` renders animated GIFs natively.
struct AnimatedImageView: NSViewRepresentable {
    let image: NSImage

    func makeNSView(context: Context) -> NSImageView {
        let view = NSImageView()
        view.imageScaling = .scaleProportionallyUpOrDown
        view.animates = true
        view.isEditable = false
        view.image = image
        return view
    }

    func updateNSView(_ view: NSImageView, context: Context) {
        if view.image !== image { view.image = image }
        view.animates = true
    }
}
