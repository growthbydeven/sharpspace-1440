// Generates AppIcon.iconset PNGs: navy glass tile, display glyph, "1440".
import AppKit

let fm = FileManager.default
let outDir = "AppIcon.iconset"
try? fm.createDirectory(atPath: outDir, withIntermediateDirectories: true)

func drawIcon(size: CGFloat) -> NSImage {
    let image = NSImage(size: NSSize(width: size, height: size))
    image.lockFocus()
    let rect = NSRect(x: size * 0.06, y: size * 0.06, width: size * 0.88, height: size * 0.88)
    let path = NSBezierPath(roundedRect: rect, xRadius: size * 0.20, yRadius: size * 0.20)
    let gradient = NSGradient(colors: [
        NSColor(red: 0.0, green: 0.13, blue: 0.24, alpha: 1),   // #00203D
        NSColor(red: 0.0, green: 0.51, blue: 0.98, alpha: 1),   // #0083FA
    ])!
    gradient.draw(in: path, angle: -55)
    NSColor.white.withAlphaComponent(0.35).setStroke()
    path.lineWidth = max(1, size * 0.006)
    path.stroke()
    // Screen outline
    let screen = NSRect(x: size * 0.22, y: size * 0.34, width: size * 0.56, height: size * 0.34)
    let screenPath = NSBezierPath(roundedRect: screen, xRadius: size * 0.035, yRadius: size * 0.035)
    NSColor.white.withAlphaComponent(0.92).setStroke()
    screenPath.lineWidth = size * 0.028
    screenPath.stroke()
    // Stand
    let stand = NSBezierPath()
    stand.move(to: NSPoint(x: size * 0.50, y: size * 0.34))
    stand.line(to: NSPoint(x: size * 0.50, y: size * 0.26))
    stand.move(to: NSPoint(x: size * 0.38, y: size * 0.24))
    stand.line(to: NSPoint(x: size * 0.62, y: size * 0.24))
    stand.lineWidth = size * 0.028
    stand.lineCapStyle = .round
    stand.stroke()
    image.unlockFocus()
    return image
}

let sizes: [(String, CGFloat)] = [
    ("icon_16x16.png", 16), ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32), ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128), ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256), ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512), ("icon_512x512@2x.png", 1024),
]
for (name, size) in sizes {
    let image = drawIcon(size: size)
    guard let tiff = image.tiffRepresentation,
          let rep = NSBitmapImageRep(data: tiff),
          let png = rep.representation(using: .png, properties: [:]) else { continue }
    try? png.write(to: URL(fileURLWithPath: "\(outDir)/\(name)"))
}
print("iconset written")
