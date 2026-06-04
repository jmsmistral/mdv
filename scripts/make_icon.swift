import AppKit
import Foundation

struct IconVariant {
    let filename: String
    let pixels: Int
}

let variants = [
    IconVariant(filename: "icon_16x16.png", pixels: 16),
    IconVariant(filename: "icon_16x16@2x.png", pixels: 32),
    IconVariant(filename: "icon_32x32.png", pixels: 32),
    IconVariant(filename: "icon_32x32@2x.png", pixels: 64),
    IconVariant(filename: "icon_128x128.png", pixels: 128),
    IconVariant(filename: "icon_128x128@2x.png", pixels: 256),
    IconVariant(filename: "icon_256x256.png", pixels: 256),
    IconVariant(filename: "icon_256x256@2x.png", pixels: 512),
    IconVariant(filename: "icon_512x512.png", pixels: 512),
    IconVariant(filename: "icon_512x512@2x.png", pixels: 1024),
]

let artworkScale = 0.86

func fail(_ message: String) -> Never {
    fputs("make_icon: \(message)\n", stderr)
    exit(1)
}

guard CommandLine.arguments.count == 3 else {
    fail("usage: swift scripts/make_icon.swift <source.png> <output.icns>")
}

let sourceURL = URL(fileURLWithPath: CommandLine.arguments[1])
let outputURL = URL(fileURLWithPath: CommandLine.arguments[2])
let buildURL = URL(fileURLWithPath: "build_icon", isDirectory: true)
let iconsetURL = buildURL.appendingPathComponent("AppIcon.iconset", isDirectory: true)

guard let source = NSImage(contentsOf: sourceURL) else {
    fail("unable to read \(sourceURL.path)")
}

let fileManager = FileManager.default
try? fileManager.removeItem(at: buildURL)

do {
    try fileManager.createDirectory(at: iconsetURL, withIntermediateDirectories: true)
    try fileManager.createDirectory(at: outputURL.deletingLastPathComponent(), withIntermediateDirectories: true)
} catch {
    fail("unable to create output directories: \(error.localizedDescription)")
}

func drawRect(for imageSize: NSSize, in canvasSize: CGFloat) -> NSRect {
    guard imageSize.width > 0, imageSize.height > 0 else {
        let scaledCanvasSize = canvasSize * artworkScale
        let inset = (canvasSize - scaledCanvasSize) / 2
        return NSRect(x: inset, y: inset, width: scaledCanvasSize, height: scaledCanvasSize)
    }

    let scaledCanvasSize = canvasSize * artworkScale
    let scale = min(scaledCanvasSize / imageSize.width, scaledCanvasSize / imageSize.height)
    let width = imageSize.width * scale
    let height = imageSize.height * scale
    return NSRect(
        x: (canvasSize - width) / 2,
        y: (canvasSize - height) / 2,
        width: width,
        height: height
    )
}

func writeIconPNG(pixels: Int, to url: URL) throws {
    guard let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pixels,
        pixelsHigh: pixels,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else {
        fail("unable to allocate \(pixels)x\(pixels) bitmap")
    }

    bitmap.size = NSSize(width: pixels, height: pixels)

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    NSGraphicsContext.current?.imageInterpolation = .high
    NSColor.clear.setFill()
    NSRect(x: 0, y: 0, width: pixels, height: pixels).fill()
    source.draw(
        in: drawRect(for: source.size, in: CGFloat(pixels)),
        from: .zero,
        operation: .sourceOver,
        fraction: 1.0
    )
    NSGraphicsContext.restoreGraphicsState()

    guard let data = bitmap.representation(using: .png, properties: [:]) else {
        fail("unable to encode \(url.lastPathComponent)")
    }

    try data.write(to: url)
}

do {
    for variant in variants {
        try writeIconPNG(
            pixels: variant.pixels,
            to: iconsetURL.appendingPathComponent(variant.filename)
        )
    }
} catch {
    fail("unable to write icon PNGs: \(error.localizedDescription)")
}

let xattr = Process()
xattr.executableURL = URL(fileURLWithPath: "/usr/bin/xattr")
xattr.arguments = ["-cr", iconsetURL.path]
try? xattr.run()
xattr.waitUntilExit()

let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", iconsetURL.path, "-o", outputURL.path]

do {
    try iconutil.run()
    iconutil.waitUntilExit()
} catch {
    fail("unable to run iconutil: \(error.localizedDescription)")
}

guard iconutil.terminationStatus == 0 else {
    fail("iconutil failed with status \(iconutil.terminationStatus)")
}
