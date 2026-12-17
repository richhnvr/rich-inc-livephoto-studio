import AppKit
import CoreGraphics
import Foundation

let rootDir = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let defaultIconset = rootDir.appendingPathComponent("apps/macos/Resources/AppIcon.iconset").path
let iconsetPath = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : defaultIconset
let fm = FileManager.default
try? fm.removeItem(atPath: iconsetPath)
try fm.createDirectory(atPath: iconsetPath, withIntermediateDirectories: true)

func renderIcon(size: Int) -> Data? {
    let s = CGFloat(size)
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: size,
        pixelsHigh: size,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    )
    guard let rep, let nsCtx = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = nsCtx
    let ctx = nsCtx.cgContext

    // Transparent margin + macOS rounded squircle background
    let pad = s * 0.08
    let rect = CGRect(x: pad, y: pad, width: s - 2 * pad, height: s - 2 * pad)
    let radius = rect.width * 0.22
    let path = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)

    ctx.saveGState()
    ctx.addPath(path)
    ctx.clip()

    // Quiet dark studio gradient (#1E1E22 -> #111114)
    let cs = CGColorSpaceCreateDeviceRGB()
    let colors = [
        CGColor(red: 0.145, green: 0.145, blue: 0.165, alpha: 1.0),
        CGColor(red: 0.070, green: 0.070, blue: 0.082, alpha: 1.0)
    ] as CFArray
    if let grad = CGGradient(colorsSpace: cs, colors: colors, locations: [0.0, 1.0]) {
        ctx.drawLinearGradient(grad, start: CGPoint(x: s / 2, y: s - pad), end: CGPoint(x: s / 2, y: pad), options: [])
    }
    ctx.restoreGState()

    // Subtle 1px inner border
    ctx.addPath(path)
    ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.14))
    ctx.setLineWidth(max(1.0, s * 0.015))
    ctx.strokePath()

    // Live Photo concentric motif in center
    let center = CGPoint(x: s / 2, y: s / 2)
    let outerR = rect.width * 0.30
    let midR = rect.width * 0.21
    let innerR = rect.width * 0.095

    // Outer dashed ring (yellow #FFD60A)
    ctx.saveGState()
    ctx.setStrokeColor(CGColor(red: 1.0, green: 0.839, blue: 0.039, alpha: 0.95))
    ctx.setLineWidth(max(1.5, s * 0.028))
    let dashLen = max(2.0, s * 0.036)
    ctx.setLineDash(phase: 0, lengths: [dashLen, dashLen * 0.72])
    ctx.addArc(center: center, radius: outerR, startAngle: 0, endAngle: .pi * 2, clockwise: false)
    ctx.strokePath()
    ctx.restoreGState()

    // Middle crisp white ring
    ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.90))
    ctx.setLineWidth(max(1.2, s * 0.022))
    ctx.addArc(center: center, radius: midR, startAngle: 0, endAngle: .pi * 2, clockwise: false)
    ctx.strokePath()

    // Inner solid white aperture dot
    ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.95))
    ctx.addArc(center: center, radius: innerR, startAngle: 0, endAngle: .pi * 2, clockwise: false)
    ctx.fillPath()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])
}

let specs: [(Int, String)] = [
    (16, "icon_16x16.png"),
    (32, "icon_16x16@2x.png"),
    (32, "icon_32x32.png"),
    (64, "icon_32x32@2x.png"),
    (128, "icon_128x128.png"),
    (256, "icon_128x128@2x.png"),
    (256, "icon_256x256.png"),
    (512, "icon_256x256@2x.png"),
    (512, "icon_512x512.png"),
    (1024, "icon_512x512@2x.png"),
]

let xcassetsPath = CommandLine.arguments.count > 2 ? CommandLine.arguments[2] : nil

for (sz, name) in specs {
    if let data = renderIcon(size: sz) {
        try data.write(to: URL(fileURLWithPath: "\(iconsetPath)/\(name)"))
        if let xc = xcassetsPath {
            try fm.createDirectory(atPath: xc, withIntermediateDirectories: true)
            try data.write(to: URL(fileURLWithPath: "\(xc)/\(name)"))
        }
    }
}
print("Iconset generated at", iconsetPath)
