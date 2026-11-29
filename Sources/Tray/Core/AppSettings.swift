import Foundation

/// User-facing preferences, persisted in `UserDefaults`.
@MainActor
final class AppSettings: ObservableObject {
    private let defaults = UserDefaults.standard

    @Published var hoverToExpand: Bool {
        didSet { defaults.set(hoverToExpand, forKey: "hoverToExpand") }
    }
    @Published var hideInFullScreen: Bool {
        didSet { defaults.set(hideInFullScreen, forKey: "hideInFullScreen") }
    }
    @Published var petEnabled: Bool {
        didSet { defaults.set(petEnabled, forKey: "petEnabled") }
    }
    @Published var playSounds: Bool {
        didSet { defaults.set(playSounds, forKey: "playSounds") }
    }

    init() {
        defaults.register(defaults: [
            "hoverToExpand": true,
            "hideInFullScreen": true,
            "petEnabled": true,
            "playSounds": true
        ])
        hoverToExpand = defaults.bool(forKey: "hoverToExpand")
        hideInFullScreen = defaults.bool(forKey: "hideInFullScreen")
        petEnabled = defaults.bool(forKey: "petEnabled")
        playSounds = defaults.bool(forKey: "playSounds")
    }
}
