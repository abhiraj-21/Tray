import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct SettingsView: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject private var settings = AppModel.shared.settings
    @ObservedObject private var pets = AppModel.shared.pets

    var body: some View {
        HStack(alignment: .top, spacing: 18) {
            VStack(alignment: .leading, spacing: 10) {
                Text("General").font(.system(size: 11, weight: .semibold)).foregroundStyle(.white.opacity(0.55))
                Toggle("Expand when hovering the notch", isOn: $settings.hoverToExpand)
                Toggle("Hide while another app is full screen", isOn: $settings.hideInFullScreen)
                Toggle("Play sounds", isOn: $settings.playSounds)
                Toggle("Show pet on the notch", isOn: $settings.petEnabled)
                Spacer(minLength: 0)
                HStack {
                    Button("Pin Open") { model.pinned.toggle() }
                        .buttonStyle(PillButtonStyle())
                    Button("Quit Tray") { NSApp.terminate(nil) }
                        .buttonStyle(PillButtonStyle(tint: .red))
                }
            }
            .toggleStyle(.switch)
            .controlSize(.small)
            .font(.system(size: 12))
            .frame(maxWidth: .infinity, alignment: .leading)

            petCard.frame(width: 270)
        }
    }

    private var petCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Notch pet").font(.system(size: 11, weight: .semibold)).foregroundStyle(.white.opacity(0.55))

            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.black)
                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .stroke(Color.white.opacity(0.15)))
                    PetView().padding(6)
                }
                .frame(width: 76, height: 58)

                VStack(alignment: .leading, spacing: 6) {
                    Text(pets.hasCustomPet ? "Custom pet" : "Cat (default)")
                        .font(.system(size: 12, weight: .semibold))
                    Button("Upload Pet…") { pickPet() }
                        .buttonStyle(PillButtonStyle(tint: .cyan))
                    if pets.hasCustomPet {
                        Button("Reset to Cat") { pets.removeCustomPet() }
                            .buttonStyle(PillButtonStyle(tint: .white))
                    }
                }
            }

            Text("Accepts **.gif** (animated, transparent background, 64×64 px recommended) or **.png** (static, or a horizontal sprite sheet of square frames). Max 5 MB.")
                .font(.system(size: 10))
                .foregroundStyle(.white.opacity(0.5))
                .fixedSize(horizontal: false, vertical: true)

            if let error = pets.lastError {
                Text(error).font(.system(size: 10)).foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .card()
    }

    private func pickPet() {
        let panel = NSOpenPanel()
        panel.title = "Choose a pet sprite"
        panel.message = "Choose a .gif (animated) or .png (static image or horizontal sprite sheet)."
        panel.allowedContentTypes = [.gif, .png]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        if panel.runModal() == .OK, let url = panel.url {
            pets.importPet(from: url)
        }
    }
}
