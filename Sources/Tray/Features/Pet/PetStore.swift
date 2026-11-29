import AppKit
import ImageIO
import UniformTypeIdentifiers

/// Manages the optional custom pet sprite stored in
/// `~/Library/Application Support/Tray/CustomPet/`.
///
/// Supported formats:
/// - `.gif` — animated GIF with a transparent background (64×64 px recommended)
/// - `.png` — a static image, or a horizontal sprite sheet of square frames (frame width = image height)
@MainActor
final class PetStore: ObservableObject {
    enum PetError: LocalizedError {
        case unsupportedFormat
        case tooLarge
        case unreadable
        case dimensions

        var errorDescription: String? {
            switch self {
            case .unsupportedFormat: return "Unsupported file. Choose a .gif (animated) or .png (static or horizontal sprite sheet)."
            case .tooLarge: return "That file is larger than 5 MB."
            case .unreadable: return "That file couldn't be read as an image."
            case .dimensions: return "The image is too big. Keep sprites at 256 px tall or less (64×64 recommended)."
            }
        }
    }

    enum Kind { case animatedGIF, staticImage, spriteSheet }

    static let maxBytes = 5 * 1024 * 1024
    static let maxHeight = 256
    static let maxWidth = 4096

    @Published private(set) var kind: Kind?
    @Published private(set) var image: NSImage?        // GIF / static image
    @Published private(set) var frames: [CGImage] = [] // sprite sheet frames
    @Published var lastError: String?

    var hasCustomPet: Bool { kind != nil }

    init() {
        loadExisting()
    }

    // MARK: Import / remove

    func importPet(from source: URL) {
        do {
            try validateAndCopy(source)
            lastError = nil
        } catch {
            lastError = error.localizedDescription
        }
    }

    func removeCustomPet() {
        clearDirectory()
        kind = nil
        image = nil
        frames = []
        lastError = nil
    }

    private func validateAndCopy(_ source: URL) throws {
        let ext = source.pathExtension.lowercased()
        guard ext == "gif" || ext == "png" else { throw PetError.unsupportedFormat }

        let size = (try? source.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
        guard size <= Self.maxBytes else { throw PetError.tooLarge }

        guard let imageSource = CGImageSourceCreateWithURL(source as CFURL, nil),
              let type = CGImageSourceGetType(imageSource) as String?,
              type == UTType.gif.identifier || type == UTType.png.identifier,
              let first = CGImageSourceCreateImageAtIndex(imageSource, 0, nil) else {
            throw PetError.unreadable
        }
        guard first.height <= Self.maxHeight, first.width <= Self.maxWidth else { throw PetError.dimensions }

        clearDirectory()
        let destination = AppPaths.customPet.appendingPathComponent("pet.\(ext)")
        try FileManager.default.copyItem(at: source, to: destination)
        loadExisting()
        guard kind != nil else { throw PetError.unreadable }
    }

    // MARK: Loading

    private func clearDirectory() {
        let urls = (try? FileManager.default.contentsOfDirectory(at: AppPaths.customPet, includingPropertiesForKeys: nil)) ?? []
        urls.forEach { try? FileManager.default.removeItem(at: $0) }
    }

    private func loadExisting() {
        kind = nil; image = nil; frames = []
        let urls = (try? FileManager.default.contentsOfDirectory(at: AppPaths.customPet, includingPropertiesForKeys: nil)) ?? []
        guard let url = urls.first(where: { ["gif", "png"].contains($0.pathExtension.lowercased()) }) else { return }

        if url.pathExtension.lowercased() == "gif" {
            guard let loaded = NSImage(contentsOf: url) else { return }
            image = loaded
            kind = .animatedGIF
            return
        }

        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let sheet = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return }

        let height = sheet.height
        if height > 0, sheet.width >= height * 2, sheet.width % height == 0 {
            let count = sheet.width / height
            frames = (0..<count).compactMap { sheet.cropping(to: CGRect(x: $0 * height, y: 0, width: height, height: height)) }
            kind = frames.isEmpty ? nil : .spriteSheet
        } else {
            image = NSImage(cgImage: sheet, size: NSSize(width: sheet.width, height: sheet.height))
            kind = .staticImage
        }
    }
}
