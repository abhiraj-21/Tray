// Generates AppIcon.iconset PNGs: a dark squircle with a notch-shaped pill and a tiny cat.
// Usage: swift Scripts/make_icon.swift <output.iconset>
import AppKit

func draw(size: Int) -> Data? {
    let s = CGFloat(size)
    let image = NSImage(size: NSSize(width: s, height: s))
    image.lockFocus()
    let rect = NSRect(x: s * 0.05, y: s * 0.05, width: s * 0.9, height: s * 0.9)
    let squircle = NSBezierPath(roundedRect: rect, xRadius: s * 0.205, yRadius: s * 0.205)
    NSGradient(colors: [NSColor(white: 0.20, alpha: 1), NSColor(white: 0.07, alpha: 1)])?.draw(in: squircle, angle: -90)

    // Notch pill hanging from the top edge.
    let pillW = s * 0.56, pillH = s * 0.2
    let pill = NSBezierPath(roundedRect: NSRect(x: (s - pillW) / 2, y: rect.maxY - pillH, width: pillW, height: pillH),
                            xRadius: pillH * 0.45, yRadius: pillH * 0.45)
    NSColor.black.setFill(); pill.fill()

    // Tray body: a rounded rectangle with a soft accent glow line.
    let tray = NSBezierPath(roundedRect: NSRect(x: s * 0.2, y: s * 0.2, width: s * 0.6, height: s * 0.36),
                            xRadius: s * 0.07, yRadius: s * 0.07)
    NSColor(calibratedRed: 0.2, green: 0.8, blue: 1.0, alpha: 0.18).setFill(); tray.fill()
    NSColor(calibratedRed: 0.2, green: 0.8, blue: 1.0, alpha: 0.9).setStroke()
    tray.lineWidth = s * 0.018; tray.stroke()

    // Cat silhouette peeking out of the notch.
    let cx = s / 2, cy = rect.maxY - pillH - s * 0.05, r = s * 0.075
    NSColor(white: 0.9, alpha: 1).setFill()
    NSBezierPath(ovalIn: NSRect(x: cx - r, y: cy - r, width: r * 2, height: r * 1.8)).fill()
    for dx in [-1.0, 1.0] {
        let ear = NSBezierPath()
        ear.move(to: NSPoint(x: cx + dx * r * 0.95, y: cy + r * 0.5))
        ear.line(to: NSPoint(x: cx + dx * r * 0.7, y: cy + r * 1.5))
        ear.line(to: NSPoint(x: cx + dx * r * 0.15, y: cy + r * 0.85))
        ear.close(); ear.fill()
    }
    image.unlockFocus()

    guard let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) else { return nil }
    return rep.representation(using: .png, properties: [:])
}

guard CommandLine.arguments.count > 1 else { print("usage: make_icon.swift <out.iconset>"); exit(1) }
let out = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
let sizes: [(Int, String)] = [(16, "16x16"), (32, "16x16@2x"), (32, "32x32"), (64, "32x32@2x"), (128, "128x128"),
                              (256, "128x128@2x"), (256, "256x256"), (512, "256x256@2x"), (512, "512x512"), (1024, "512x512@2x")]
for (px, name) in sizes {
    if let data = draw(size: px) { try? data.write(to: out.appendingPathComponent("icon_\(name).png")) }
}
