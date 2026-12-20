// Draws the app icon (a screen with the drawer open under the notch) into an .iconset folder.
// Usage: swift Scripts/make_icon.swift build/AppIcon.iconset
import AppKit

let outDir = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? "AppIcon.iconset", isDirectory: true)
try? FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

func rgb(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: a)
}

func roundedBottom(_ r: CGRect, radius: CGFloat) -> CGPath {
    let p = CGMutablePath()
    p.move(to: CGPoint(x: r.minX, y: r.minY))
    p.addLine(to: CGPoint(x: r.maxX, y: r.minY))
    p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - radius))
    p.addQuadCurve(to: CGPoint(x: r.maxX - radius, y: r.maxY), control: CGPoint(x: r.maxX, y: r.maxY))
    p.addLine(to: CGPoint(x: r.minX + radius, y: r.maxY))
    p.addQuadCurve(to: CGPoint(x: r.minX, y: r.maxY - radius), control: CGPoint(x: r.minX, y: r.maxY))
    p.closeSubpath()
    return p
}

/// Draws on a 1024×1024 canvas with a top-left origin.
func draw(_ ctx: CGContext) {
    let body = CGRect(x: 100, y: 100, width: 824, height: 824)
    let bodyPath = CGPath(roundedRect: body, cornerWidth: 185, cornerHeight: 185, transform: nil)

    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: rgb(0x000000, 0.25))
    ctx.addPath(bodyPath)
    ctx.setFillColor(rgb(0xFFFFFF))
    ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(bodyPath)
    ctx.clip()
    // A soft lavender-to-pink desktop.
    let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                              colors: [rgb(0xD9CCFF), rgb(0xFFD3E2)] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(gradient, start: CGPoint(x: 100, y: 100), end: CGPoint(x: 924, y: 924), options: [])

    // The drawer, hanging from the top edge.
    let drawer = CGRect(x: 190, y: 100, width: 644, height: 330)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: 18), blur: 40, color: rgb(0x2A1650, 0.35))
    ctx.addPath(roundedBottom(drawer, radius: 96))
    ctx.setFillColor(rgb(0x0B0B0F))
    ctx.fillPath()
    ctx.restoreGState()

    // Album cover.
    let cover = CGRect(x: 250, y: 200, width: 170, height: 170)
    ctx.saveGState()
    ctx.addPath(CGPath(roundedRect: cover, cornerWidth: 38, cornerHeight: 38, transform: nil))
    ctx.clip()
    let art = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                         colors: [rgb(0xFF9E4D), rgb(0xEC4D80), rgb(0x7340BF)] as CFArray, locations: [0, 0.55, 1])!
    ctx.drawLinearGradient(art, start: CGPoint(x: cover.minX, y: cover.minY), end: CGPoint(x: cover.maxX, y: cover.maxY), options: [])
    ctx.restoreGState()

    // Two shortcut pills.
    ctx.setFillColor(rgb(0xFFFFFF, 0.16))
    for y in [214.0, 300.0] {
        ctx.addPath(CGPath(roundedRect: CGRect(x: 456, y: y, width: 190, height: 58), cornerWidth: 29, cornerHeight: 29, transform: nil))
    }
    ctx.fillPath()
    ctx.setFillColor(rgb(0xFFD24D))
    for y in [243.0, 329.0] {
        ctx.fillEllipse(in: CGRect(x: 478, y: y - 9, width: 18, height: 18))
    }

    // The mirror.
    ctx.setFillColor(rgb(0x8F7BFF))
    ctx.fillEllipse(in: CGRect(x: 672, y: 214, width: 130, height: 130))
    ctx.setFillColor(rgb(0xFFFFFF, 0.9))
    ctx.fillEllipse(in: CGRect(x: 717, y: 248, width: 40, height: 40))
    ctx.addPath(CGPath(roundedRect: CGRect(x: 702, y: 296, width: 70, height: 48), cornerWidth: 24, cornerHeight: 24, transform: nil))
    ctx.fillPath()
    ctx.restoreGState()
}

let sizes: [(String, Int)] = [
    ("icon_16x16", 16), ("icon_16x16@2x", 32), ("icon_32x32", 32), ("icon_32x32@2x", 64),
    ("icon_128x128", 128), ("icon_128x128@2x", 256), ("icon_256x256", 256), ("icon_256x256@2x", 512),
    ("icon_512x512", 512), ("icon_512x512@2x", 1024),
]

for (name, px) in sizes {
    let ctx = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let scale = CGFloat(px) / 1024
    ctx.translateBy(x: 0, y: CGFloat(px))
    ctx.scaleBy(x: scale, y: -scale)
    draw(ctx)
    let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
    try! rep.representation(using: .png, properties: [:])!.write(to: outDir.appendingPathComponent("\(name).png"))
}
print("Wrote \(sizes.count) icons to \(outDir.path)")
