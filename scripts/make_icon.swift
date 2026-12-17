import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

// Renders the app icon PNGs at build time (repo only stores text files).
func renderIcon(size: Int, to path: String) {
    let s = CGFloat(size)
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    guard let ctx = CGContext(
        data: nil,
        width: size,
        height: size,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
    ) else { fatalError("icon: cannot create context for \(path)") }

    // Diagonal gradient background: indigo -> violet -> magenta.
    let colors = [
        CGColor(red: 0.30, green: 0.27, blue: 0.90, alpha: 1),
        CGColor(red: 0.55, green: 0.25, blue: 0.95, alpha: 1),
        CGColor(red: 0.85, green: 0.30, blue: 0.75, alpha: 1)
    ] as CFArray
    let locations: [CGFloat] = [0, 0.55, 1]
    if let gradient = CGGradient(colorsSpace: colorSpace, colors: colors, locations: locations) {
        ctx.drawLinearGradient(
            gradient,
            start: CGPoint(x: 0, y: s),
            end: CGPoint(x: s, y: 0),
            options: []
        )
    }

    // White download glyph: arrow + tray. CG origin is bottom-left.
    ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)
    ctx.setLineWidth(s * 0.085)
    let cx = s / 2

    // Arrow shaft.
    ctx.move(to: CGPoint(x: cx, y: s * 0.74))
    ctx.addLine(to: CGPoint(x: cx, y: s * 0.42))
    ctx.strokePath()

    // Arrow head (chevron pointing down).
    ctx.move(to: CGPoint(x: cx - s * 0.17, y: s * 0.55))
    ctx.addLine(to: CGPoint(x: cx, y: s * 0.38))
    ctx.addLine(to: CGPoint(x: cx + s * 0.17, y: s * 0.55))
    ctx.strokePath()

    // Tray line.
    ctx.move(to: CGPoint(x: cx - s * 0.26, y: s * 0.24))
    ctx.addLine(to: CGPoint(x: cx + s * 0.26, y: s * 0.24))
    ctx.strokePath()

    guard let image = ctx.makeImage() else { fatalError("icon: cannot render \(path)") }
    let url = URL(fileURLWithPath: path)
    guard let dest = CGImageDestinationCreateWithURL(
        url as CFURL,
        UTType.png.identifier as CFString,
        1,
        nil
    ) else { fatalError("icon: cannot create destination for \(path)") }
    CGImageDestinationAddImage(dest, image, nil)
    if !CGImageDestinationFinalize(dest) { fatalError("icon: cannot write \(path)") }
}

let outDir = "VideoDownloader/Assets.xcassets/AppIcon.appiconset"
let sizes: [(String, Int)] = [
    ("icon-40.png", 40),
    ("icon-60.png", 60),
    ("icon-58.png", 58),
    ("icon-87.png", 87),
    ("icon-80.png", 80),
    ("icon-120.png", 120),
    ("icon-180.png", 180),
    ("icon-1024.png", 1024)
]
for (name, size) in sizes {
    renderIcon(size: size, to: "\(outDir)/\(name)")
    print("wrote \(name)")
}
