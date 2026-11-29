import AppKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    static var retained: AppDelegate?

    private var windowController: NotchWindowController?
    private var statusItem: NSStatusItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let model = AppModel.shared
        windowController = NotchWindowController(model: model)
        windowController?.show()
        model.startServices()
        setupStatusItem()
    }

    func applicationWillTerminate(_ notification: Notification) {
        AppModel.shared.shutdown()
    }

    // MARK: - Menu bar item

    private func setupStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item.button {
            button.image = NSImage(systemSymbolName: "rectangle.topthird.inset.filled",
                                   accessibilityDescription: "Tray")
        }
        let menu = NSMenu()
        menu.addItem(withTitle: "Open Tray", action: #selector(openTray), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Settings…", action: #selector(openSettings), keyEquivalent: ",").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Tray", action: #selector(quit), keyEquivalent: "q").target = self
        item.menu = menu
        statusItem = item
    }

    @objc private func openTray() {
        AppModel.shared.expand(pin: true)
    }

    @objc private func openSettings() {
        AppModel.shared.expand(tab: .settings, pin: true)
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }
}
