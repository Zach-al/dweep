import AppKit
import CoreGraphics
import Foundation

// Renders a clean Apple-style obsidian squircle icon featuring a subtle MacBook notch bezel & cyan pulse.
guard CommandLine.arguments.count >= 2 else {
    fputs("Usage: make_icon <output.icns>\n", stderr)
    exit(1)
}

let outputICNS = URL(fileURLWithPath: CommandLine.arguments[1])
let fm = FileManager.default
let tmpDir = fm.temporaryDirectory.appendingPathComponent("dweep_iconset_\(ProcessInfo.processInfo.processIdentifier).iconset")
try? fm.removeItem(at: tmpDir)
try fm.createDirectory(at: tmpDir, withIntermediateDirectories: true)
defer { try? fm.removeItem(at: tmpDir) }

func renderIconPNG(px: Int, to url: URL) throws {
    let s = CGFloat(px)
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    guard let ctx = CGContext(
        data: nil,
        width: px,
        height: px,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else {
        throw NSError(domain: "DweepIcon", code: 1)
    }

    ctx.interpolationQuality = .high
    // Flip to top-left origin for intuitive geometry
    ctx.translateBy(x: 0, y: s)
    ctx.scaleBy(x: 1, y: -1)

    let pad = s * 0.08
    let box = CGRect(x: pad, y: pad, width: s - pad * 2, height: s - pad * 2)
    let corner = box.width * 0.225
    let squircle = CGPath(roundedRect: box, cornerWidth: corner, cornerHeight: corner, transform: nil)

    // Soft outer ambient shadow
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: s * 0.025), blur: s * 0.055, color: CGColor(red: 0, green: 0, blue: 0, alpha: 0.45))
    ctx.addPath(squircle)
    ctx.setFillColor(CGColor(red: 0.05, green: 0.06, blue: 0.08, alpha: 1.0))
    ctx.fillPath()
    ctx.restoreGState()

    // Deep obsidian brushed metal gradient inside squircle
    ctx.saveGState()
    ctx.addPath(squircle)
    ctx.clip()

    let bgColors = [
        CGColor(red: 0.13, green: 0.14, blue: 0.17, alpha: 1.0),
        CGColor(red: 0.03, green: 0.035, blue: 0.05, alpha: 1.0),
    ] as CFArray
    if let grad = CGGradient(colorsSpace: colorSpace, colors: bgColors, locations: [0.0, 1.0]) {
        ctx.drawLinearGradient(grad, start: CGPoint(x: s / 2, y: box.minY), end: CGPoint(x: s / 2, y: box.maxY), options: [])
    }

    // Subtle cool cyan top-center ambient glow under the notch
    let glowColors = [
        CGColor(red: 0.20, green: 0.80, blue: 0.98, alpha: 0.26),
        CGColor(red: 0.20, green: 0.80, blue: 0.98, alpha: 0.0),
    ] as CFArray
    if let glow = CGGradient(colorsSpace: colorSpace, colors: glowColors, locations: [0.0, 1.0]) {
        ctx.drawRadialGradient(
            glow,
            startCenter: CGPoint(x: s / 2, y: box.minY + box.height * 0.28),
            startRadius: 0,
            endCenter: CGPoint(x: s / 2, y: box.minY + box.height * 0.28),
            endRadius: box.width * 0.44,
            options: []
        )
    }

    // Inner hairline metallic rim
    ctx.addPath(squircle)
    ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.16))
    ctx.setLineWidth(max(1, s * 0.012))
    ctx.strokePath()

    // Iconic Dweep Notch pill anchored inside top center
    let pillW = box.width * 0.54
    let pillH = box.height * 0.17
    let pillX = (s - pillW) / 2.0
    let pillY = box.minY + box.height * 0.16
    let pillRect = CGRect(x: pillX, y: pillY, width: pillW, height: pillH)
    let pillPath = CGPath(roundedRect: pillRect, cornerWidth: pillH * 0.48, cornerHeight: pillH * 0.48, transform: nil)
    ctx.addPath(pillPath)
    ctx.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1.0))
    ctx.fillPath()
    ctx.addPath(pillPath)
    ctx.setStrokeColor(CGColor(red: 0.35, green: 0.88, blue: 1.0, alpha: 0.48))
    ctx.setLineWidth(max(1, s * 0.010))
    ctx.strokePath()

    // Mini glowing waveform bars centered below the pill (signature Dweep live pulse)
    let barHeights: [CGFloat] = [0.42, 0.78, 1.0, 0.65, 0.38]
    let barW = box.width * 0.036
    let barGap = box.width * 0.028
    let totalBarsW = CGFloat(barHeights.count) * barW + CGFloat(barHeights.count - 1) * barGap
    let startX = (s - totalBarsW) / 2.0
    let maxBarH = box.height * 0.24
    let baseCenterY = box.minY + box.height * 0.62

    for (idx, mult) in barHeights.enumerated() {
        let bh = maxBarH * mult
        let bx = startX + CGFloat(idx) * (barW + barGap)
        let by = baseCenterY - bh / 2.0
        let barRect = CGRect(x: bx, y: by, width: barW, height: bh)
        let barPath = CGPath(roundedRect: barRect, cornerWidth: barW * 0.5, cornerHeight: barW * 0.5, transform: nil)
        ctx.addPath(barPath)
        ctx.setFillColor(CGColor(red: 0.34, green: 0.86, blue: 0.99, alpha: 0.92))
        ctx.fillPath()
    }

    ctx.restoreGState()

    guard let cgImg = ctx.makeImage() else {
        throw NSError(domain: "DweepIcon", code: 2)
    }
    let rep = NSBitmapImageRep(cgImage: cgImg)
    guard let png = rep.representation(using: .png, properties: [:]) else {
        throw NSError(domain: "DweepIcon", code: 3)
    }
    try png.write(to: url)
}

let entries: [(String, Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024),
]

for (name, size) in entries {
    try renderIconPNG(px: size, to: tmpDir.appendingPathComponent(name))
}

let proc = Process()
proc.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
proc.arguments = ["-c", "icns", tmpDir.path, "-o", outputICNS.path]
try proc.run()
proc.waitUntilExit()
if proc.terminationStatus != 0 {
    exit(proc.terminationStatus)
}
