import AppKit
import Foundation

guard CommandLine.arguments.count > 1 else {
    fputs("Usage: generate_icon.swift <output.iconset>\n", stderr)
    exit(1)
}

let iconsetURL = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: iconsetURL, withIntermediateDirectories: true)

let specs: [(name: String, px: Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024)
]

for spec in specs {
    let size = CGFloat(spec.px)
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: spec.px,
        pixelsHigh: spec.px,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    )!

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

    let rect = NSRect(x: 0, y: 0, width: size, height: size)
    let inset = size * 0.08
    let iconRect = rect.insetBy(dx: inset, dy: inset)
    let cornerRadius = iconRect.width * 0.225

    // Clean white rounded-square background
    let bgPath = NSBezierPath(roundedRect: iconRect, xRadius: cornerRadius, yRadius: cornerRadius)
    NSColor.white.setFill()
    bgPath.fill()

    // Subtle border for light-background contrast
    NSColor(white: 0.88, alpha: 1.0).setStroke()
    bgPath.lineWidth = max(1.0, size * 0.008)
    bgPath.stroke()

    // Centered bold black "cloy" text
    let fontSize = iconRect.width * 0.31
    let font = NSFont.systemFont(ofSize: fontSize, weight: .bold)
    let attrs: [NSAttributedString.Key: Any] = [
        .font: font,
        .foregroundColor: NSColor(white: 0.07, alpha: 1.0),
        .kern: -fontSize * 0.03
    ]
    let str = NSAttributedString(string: "cloy", attributes: attrs)
    let textSize = str.size()
    let textOrigin = NSPoint(
        x: iconRect.midX - textSize.width / 2.0,
        y: iconRect.midY - textSize.height / 2.0 - (size * 0.01)
    )
    str.draw(at: textOrigin)

    NSGraphicsContext.restoreGraphicsState()

    let pngData = rep.representation(using: .png, properties: [:])!
    try pngData.write(to: iconsetURL.appendingPathComponent(spec.name))
}
