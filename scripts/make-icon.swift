// Renders Resources/AppIcon.png and Resources/AppIcon.icns. Run: swift scripts/make-icon.swift
import AppKit

let space = CGColorSpace(name: CGColorSpace.sRGB)!

func color(_ hex: Int, _ alpha: CGFloat = 1) -> CGColor {
    let parts = [16, 8, 0].map { CGFloat(hex >> $0 & 255) / 255 }
    return CGColor(colorSpace: space, components: parts + [alpha])!
}

/// Draws on a 1024 × 1024 canvas.
func drawIcon(in ctx: CGContext) {
    // Background, with a light edge so the shape stays visible on dark backgrounds
    let shape = CGPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824),
                       cornerWidth: 186, cornerHeight: 186, transform: nil)
    ctx.saveGState()
    ctx.addPath(shape)
    ctx.clip()
    let gradient = CGGradient(colorsSpace: space, colors: [color(0x2B3350), color(0x12172A)] as CFArray,
                              locations: [0, 1])!
    ctx.drawLinearGradient(gradient, start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])
    ctx.addPath(shape)
    ctx.setStrokeColor(color(0xFFFFFF, 0.22))
    ctx.setLineWidth(20) // the outer half is clipped
    ctx.strokePath()
    ctx.restoreGState()

    // Gauge: 270° arc, 70% full
    let center = CGPoint(x: 512, y: 470)
    let start: CGFloat = 225, sweep: CGFloat = 270
    let value = start - sweep * 0.7
    func arc(to end: CGFloat, _ stroke: CGColor) {
        ctx.addArc(center: center, radius: 268, startAngle: start * .pi / 180, endAngle: end * .pi / 180, clockwise: true)
        ctx.setStrokeColor(stroke)
        ctx.setLineWidth(96)
        ctx.strokePath()
    }
    ctx.setLineCap(.round)
    arc(to: start - sweep, color(0xFFFFFF, 0.13))
    arc(to: value, color(0xFFB02E))

    // Needle
    let cream = color(0xFFF3DF)
    ctx.move(to: center)
    ctx.addLine(to: CGPoint(x: center.x + 135 * cos(value * .pi / 180), y: center.y + 135 * sin(value * .pi / 180)))
    ctx.setStrokeColor(cream)
    ctx.setLineWidth(52)
    ctx.strokePath()
    ctx.setFillColor(cream)
    ctx.fillEllipse(in: CGRect(x: center.x - 54, y: center.y - 54, width: 108, height: 108))
}

func png(size: Int) -> Data {
    let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.scaleBy(x: CGFloat(size) / 1024, y: CGFloat(size) / 1024)
    drawIcon(in: ctx)
    return NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(using: .png, properties: [:])!
}

let resources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    .appendingPathComponent("Resources")
let iconset = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).iconset")
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: iconset) }
for size in [16, 32, 128, 256, 512] {
    try png(size: size).write(to: iconset.appendingPathComponent("icon_\(size)x\(size).png"))
    try png(size: size * 2).write(to: iconset.appendingPathComponent("icon_\(size)x\(size)@2x.png"))
}
try png(size: 1024).write(to: resources.appendingPathComponent("AppIcon.png"))

let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", "-o", resources.appendingPathComponent("AppIcon.icns").path, iconset.path]
try iconutil.run()
iconutil.waitUntilExit()
print(iconutil.terminationStatus == 0 ? "Wrote Resources/AppIcon.png and AppIcon.icns" : "iconutil failed")
