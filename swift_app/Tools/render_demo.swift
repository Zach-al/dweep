import AppKit
import AVFoundation
import CoreGraphics
import CoreImage
import CoreMedia
import CoreVideo
import Foundation

guard CommandLine.arguments.count >= 2 else {
    fputs("Usage: render_demo <output.mp4>\n", stderr)
    exit(1)
}

let outPath = CommandLine.arguments[1]
let outURL = URL(fileURLWithPath: outPath)
try? FileManager.default.removeItem(at: outURL)
try FileManager.default.createDirectory(at: outURL.deletingLastPathComponent(), withIntermediateDirectories: true)

let width = 1920
let height = 1080
let fps: Int32 = 60
let totalDuration: Double = 18.0
let totalFrames = Int(totalDuration * Double(fps))

// MARK: - Math & Spring Easing
@Sendable func clamp(_ x: Double, _ a: Double = 0, _ b: Double = 1) -> Double { min(b, max(a, x)) }
@Sendable func smoothstep(_ edge0: Double, _ edge1: Double, _ x: Double) -> Double {
    let t = clamp((x - edge0) / (edge1 - edge0))
    return t * t * (3 - 2 * t)
}
@Sendable func springOut(_ edge0: Double, _ edge1: Double, _ x: Double) -> Double {
    let t = clamp((x - edge0) / (edge1 - edge0))
    if t >= 1 { return 1 }
    if t <= 0 { return 0 }
    return 1 - exp(-6.8 * t) * cos(8.5 * t)
}
@Sendable func lerp(_ a: Double, _ b: Double, _ t: Double) -> Double { a + (b - a) * t }
@Sendable func lerp(_ a: CGFloat, _ b: CGFloat, _ t: Double) -> CGFloat { a + (b - a) * CGFloat(t) }

// MARK: - CoreGraphics & SF Symbol Primitives
@Sendable func measureTextWidth(_ text: String, size: CGFloat, weight: NSFont.Weight = .medium) -> CGFloat {
    let font = NSFont.systemFont(ofSize: size, weight: weight)
    return NSAttributedString(string: text, attributes: [.font: font]).size().width
}

@Sendable func drawText(
    _ ctx: CGContext,
    text: String,
    at pt: CGPoint,
    size: CGFloat,
    weight: NSFont.Weight = .regular,
    color: NSColor = .white,
    align: NSTextAlignment = .left,
    maxWidth: CGFloat? = nil,
    monospaced: Bool = false
) {
    let font: NSFont = monospaced
        ? NSFont.monospacedDigitSystemFont(ofSize: size, weight: weight)
        : NSFont.systemFont(ofSize: size, weight: weight)
    let para = NSMutableParagraphStyle()
    para.alignment = align
    para.lineBreakMode = .byTruncatingTail
    let attrs: [NSAttributedString.Key: Any] = [
        .font: font,
        .foregroundColor: color,
        .paragraphStyle: para,
    ]
    let str = NSAttributedString(string: text, attributes: attrs)
    let lineSize = str.size()
    let drawW = maxWidth ?? ceil(lineSize.width + 6)
    let rect = CGRect(
        x: align == .center ? pt.x - drawW / 2 : (align == .right ? pt.x - drawW : pt.x),
        y: pt.y,
        width: drawW,
        height: ceil(lineSize.height + 3)
    )

    NSGraphicsContext.saveGraphicsState()
    let nsCtx = NSGraphicsContext(cgContext: ctx, flipped: true)
    NSGraphicsContext.current = nsCtx
    str.draw(in: rect)
    NSGraphicsContext.restoreGraphicsState()
}

@Sendable func drawSFSymbol(_ ctx: CGContext, name: String, center: CGPoint, pointSize: CGFloat, color: NSColor) {
    guard let base = NSImage(systemSymbolName: name, accessibilityDescription: nil) else { return }
    let cfg = NSImage.SymbolConfiguration(pointSize: pointSize, weight: .semibold)
    let img = base.withSymbolConfiguration(cfg) ?? base
    let tinted = NSImage(size: img.size, flipped: false) { rect in
        color.set()
        img.draw(in: rect)
        rect.fill(using: .sourceAtop)
        return true
    }
    let sz = tinted.size
    let rect = CGRect(x: center.x - sz.width / 2, y: center.y - sz.height / 2, width: sz.width, height: sz.height)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
    tinted.draw(in: rect)
    NSGraphicsContext.restoreGraphicsState()
}

@Sendable func fillRoundedRect(_ ctx: CGContext, rect: CGRect, radius: CGFloat, color: CGColor) {
    let path = CGPath(roundedRect: rect, cornerWidth: min(radius, rect.width / 2), cornerHeight: min(radius, rect.height / 2), transform: nil)
    ctx.addPath(path)
    ctx.setFillColor(color)
    ctx.fillPath()
}

@Sendable func strokeRoundedRect(_ ctx: CGContext, rect: CGRect, radius: CGFloat, color: CGColor, lineWidth: CGFloat) {
    let path = CGPath(roundedRect: rect, cornerWidth: min(radius, rect.width / 2), cornerHeight: min(radius, rect.height / 2), transform: nil)
    ctx.addPath(path)
    ctx.setStrokeColor(color)
    ctx.setLineWidth(lineWidth)
    ctx.strokePath()
}

@Sendable func drawNotchShape(
    _ ctx: CGContext,
    centerX: CGFloat,
    topY: CGFloat,
    stemW: CGFloat,
    stemH: CGFloat,
    bodyW: CGFloat,
    bodyH: CGFloat,
    earR: CGFloat,
    bottomR: CGFloat,
    rimColor: CGColor
) {
    let p = CGMutablePath()
    if bodyH <= 1 {
        let totalW = max(stemW, bodyW)
        let x0 = centerX - totalW / 2
        let x1 = centerX + totalW / 2
        let b = topY + stemH
        let ear = min(earR, totalW * 0.14)
        let br = min(bottomR, totalW * 0.4)
        if ear > 0.5 {
            p.move(to: CGPoint(x: x0, y: topY))
            p.addLine(to: CGPoint(x: x1, y: topY))
            p.addCurve(to: CGPoint(x: x1 - ear, y: topY + ear), control1: CGPoint(x: x1 - ear * 0.58, y: topY), control2: CGPoint(x: x1 - ear, y: topY + ear * 0.42))
            p.addLine(to: CGPoint(x: x1 - ear, y: b - br))
            p.addQuadCurve(to: CGPoint(x: x1 - ear - br, y: b), control: CGPoint(x: x1 - ear, y: b))
            p.addLine(to: CGPoint(x: x0 + ear + br, y: b))
            p.addQuadCurve(to: CGPoint(x: x0 + ear, y: b - br), control: CGPoint(x: x0 + ear, y: b))
            p.addLine(to: CGPoint(x: x0 + ear, y: topY + ear))
            p.addCurve(to: CGPoint(x: x0, y: topY), control1: CGPoint(x: x0 + ear, y: topY + ear * 0.42), control2: CGPoint(x: x0 + ear * 0.58, y: topY))
            p.closeSubpath()
        } else {
            p.addRoundedRect(in: CGRect(x: x0, y: topY, width: totalW, height: stemH), cornerWidth: br, cornerHeight: br)
        }
    } else {
        let sL = centerX - stemW / 2
        let sR = centerX + stemW / 2
        let bL = centerX - bodyW / 2
        let bR = centerX + bodyW / 2
        let neckY = topY + stemH
        let b = neckY + bodyH
        let ear = earR
        let shR: CGFloat = min(22, bodyH * 0.42, (bodyW - stemW) * 0.35)
        let br = min(bottomR, bodyH * 0.46)

        p.move(to: CGPoint(x: sL, y: topY))
        p.addLine(to: CGPoint(x: sR, y: topY))
        p.addCurve(to: CGPoint(x: sR - ear, y: topY + ear), control1: CGPoint(x: sR - ear * 0.58, y: topY), control2: CGPoint(x: sR - ear, y: topY + ear * 0.42))
        p.addLine(to: CGPoint(x: sR - ear, y: neckY - 6))
        p.addQuadCurve(to: CGPoint(x: min(bR - shR, sR + 12), y: neckY), control: CGPoint(x: sR - ear, y: neckY))
        p.addLine(to: CGPoint(x: bR - shR, y: neckY))
        p.addQuadCurve(to: CGPoint(x: bR, y: neckY + shR), control: CGPoint(x: bR, y: neckY))
        p.addLine(to: CGPoint(x: bR, y: b - br))
        p.addQuadCurve(to: CGPoint(x: bR - br, y: b), control: CGPoint(x: bR, y: b))
        p.addLine(to: CGPoint(x: bL + br, y: b))
        p.addQuadCurve(to: CGPoint(x: bL, y: b - br), control: CGPoint(x: bL, y: b))
        p.addLine(to: CGPoint(x: bL, y: neckY + shR))
        p.addQuadCurve(to: CGPoint(x: bL + shR, y: neckY), control: CGPoint(x: bL, y: neckY))
        p.addLine(to: CGPoint(x: max(bL + shR, sL - 12), y: neckY))
        p.addQuadCurve(to: CGPoint(x: sL + ear, y: neckY - 6), control: CGPoint(x: sL + ear, y: neckY))
        p.addLine(to: CGPoint(x: sL + ear, y: topY + ear))
        p.addCurve(to: CGPoint(x: sL, y: topY), control1: CGPoint(x: sL + ear, y: topY + ear * 0.42), control2: CGPoint(x: sL + ear * 0.58, y: topY))
        p.closeSubpath()
    }

    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: 14), blur: 32, color: CGColor(red: 0, green: 0, blue: 0, alpha: 0.72))
    ctx.addPath(p)
    ctx.setFillColor(CGColor(red: 0.02, green: 0.02, blue: 0.025, alpha: 1))
    ctx.fillPath()
    ctx.restoreGState()

    ctx.addPath(p)
    ctx.setStrokeColor(rimColor)
    ctx.setLineWidth(1.2)
    ctx.strokePath()
}

@Sendable func drawQRPattern(_ ctx: CGContext, rect: CGRect, alpha: CGFloat) {
    fillRoundedRect(ctx, rect: rect, radius: 10, color: CGColor(red: 1, green: 1, blue: 1, alpha: alpha))
    let pad: CGFloat = 8
    let inner = rect.insetBy(dx: pad, dy: pad)
    let cells = 9
    let cellSz = inner.width / CGFloat(cells)
    let pattern: [[Int]] = [
        [1,1,1,0,1,0,1,1,1],
        [1,0,1,0,0,1,1,0,1],
        [1,1,1,0,1,0,1,1,1],
        [0,0,0,1,0,1,0,0,0],
        [1,0,1,1,1,0,1,0,1],
        [0,1,0,0,1,1,0,1,0],
        [1,1,1,0,1,0,1,0,1],
        [1,0,1,0,0,1,0,1,0],
        [1,1,1,0,1,0,1,0,1],
    ]
    ctx.setFillColor(CGColor(red: 0.05, green: 0.06, blue: 0.08, alpha: alpha))
    for r in 0..<cells {
        for c in 0..<cells where pattern[r][c] == 1 {
            let cell = CGRect(x: inner.minX + CGFloat(c) * cellSz, y: inner.minY + CGFloat(r) * cellSz, width: cellSz - 0.8, height: cellSz - 0.8)
            ctx.fill(cell)
        }
    }
}

@Sendable func drawCursor(_ ctx: CGContext, at pt: CGPoint, scale: CGFloat = 1.0) {
    ctx.saveGState()
    ctx.translateBy(x: pt.x, y: pt.y)
    ctx.scaleBy(x: scale, y: scale)
    let arrow = CGMutablePath()
    arrow.move(to: .zero)
    arrow.addLine(to: CGPoint(x: 0, y: 24))
    arrow.addLine(to: CGPoint(x: 6, y: 18))
    arrow.addLine(to: CGPoint(x: 11, y: 29))
    arrow.addLine(to: CGPoint(x: 14.5, y: 27.5))
    arrow.addLine(to: CGPoint(x: 9.5, y: 16.5))
    arrow.addLine(to: CGPoint(x: 17, y: 16.5))
    arrow.closeSubpath()

    ctx.setShadow(offset: CGSize(width: 0, height: 3), blur: 6, color: CGColor(red: 0, green: 0, blue: 0, alpha: 0.55))
    ctx.addPath(arrow)
    ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
    ctx.fillPath()
    ctx.addPath(arrow)
    ctx.setStrokeColor(CGColor(red: 0, green: 0, blue: 0, alpha: 0.9))
    ctx.setLineWidth(1.4)
    ctx.strokePath()
    ctx.restoreGState()
}

// MARK: - Frame Renderer
@Sendable func renderFrame(frameIdx: Int, to buffer: CVPixelBuffer) {
    let t = Double(frameIdx) / Double(fps)
    CVPixelBufferLockBaseAddress(buffer, [])
    defer { CVPixelBufferUnlockBaseAddress(buffer, []) }

    let colorSpace = CGColorSpaceCreateDeviceRGB()
    guard let ctx = CGContext(
        data: CVPixelBufferGetBaseAddress(buffer),
        width: width,
        height: height,
        bitsPerComponent: 8,
        bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
    ) else { return }

    ctx.interpolationQuality = .high
    ctx.translateBy(x: 0, y: CGFloat(height))
    ctx.scaleBy(x: 1, y: -1)

    // 1. Studio Keynote Obsidian Background
    let bgGrad = CGGradient(colorsSpace: colorSpace, colors: [
        CGColor(red: 0.04, green: 0.045, blue: 0.065, alpha: 1),
        CGColor(red: 0.012, green: 0.014, blue: 0.02, alpha: 1),
    ] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(bgGrad, start: CGPoint(x: 960, y: 0), end: CGPoint(x: 960, y: 1080), options: [])

    let glowGrad = CGGradient(colorsSpace: colorSpace, colors: [
        CGColor(red: 0.16, green: 0.72, blue: 0.96, alpha: 0.16),
        CGColor(red: 0.16, green: 0.72, blue: 0.96, alpha: 0.0),
    ] as CFArray, locations: [0, 1])!
    ctx.drawRadialGradient(glowGrad, startCenter: CGPoint(x: 960, y: 340), startRadius: 20, endCenter: CGPoint(x: 960, y: 340), endRadius: 680, options: [])

    let endSlateAlpha = smoothstep(15.2, 16.0, t)

    if endSlateAlpha < 0.99 {
        ctx.saveGState()
        if endSlateAlpha > 0 {
            ctx.setAlpha(CGFloat(1.0 - endSlateAlpha))
        }

        // 2. MacBook Pro Display Bezel (1520 x 830 UI frame)
        let screenRect = CGRect(x: 200, y: 74, width: 1520, height: 830)
        fillRoundedRect(ctx, rect: screenRect.insetBy(dx: -10, dy: -10), radius: 28, color: CGColor(red: 0.12, green: 0.13, blue: 0.15, alpha: 1))
        strokeRoundedRect(ctx, rect: screenRect.insetBy(dx: -10, dy: -10), radius: 28, color: CGColor(red: 1, green: 1, blue: 1, alpha: 0.14), lineWidth: 1.5)

        // Clipped display interior
        ctx.saveGState()
        ctx.addPath(CGPath(roundedRect: screenRect, cornerWidth: 18, cornerHeight: 18, transform: nil))
        ctx.clip()

        let wallGrad = CGGradient(colorsSpace: colorSpace, colors: [
            CGColor(red: 0.09, green: 0.11, blue: 0.18, alpha: 1),
            CGColor(red: 0.05, green: 0.06, blue: 0.10, alpha: 1),
            CGColor(red: 0.07, green: 0.04, blue: 0.11, alpha: 1),
        ] as CFArray, locations: [0, 0.55, 1])!
        ctx.drawLinearGradient(wallGrad, start: CGPoint(x: screenRect.minX, y: screenRect.minY), end: CGPoint(x: screenRect.maxX, y: screenRect.maxY), options: [])

        let appWin = CGRect(x: screenRect.minX + 60, y: screenRect.minY + 46, width: screenRect.width - 120, height: screenRect.height - 96)
        fillRoundedRect(ctx, rect: appWin, radius: 14, color: CGColor(red: 0.10, green: 0.105, blue: 0.12, alpha: 0.92))
        strokeRoundedRect(ctx, rect: appWin, radius: 14, color: CGColor(red: 1, green: 1, blue: 1, alpha: 0.09), lineWidth: 1)

        for (idx, c) in [(0, CGColor(red: 1, green: 0.37, blue: 0.34, alpha: 0.9)), (1, CGColor(red: 1, green: 0.74, blue: 0.18, alpha: 0.9)), (2, CGColor(red: 0.16, green: 0.80, blue: 0.25, alpha: 0.9))] {
            ctx.setFillColor(c)
            ctx.fillEllipse(in: CGRect(x: appWin.minX + 18 + CGFloat(idx) * 20, y: appWin.minY + 16, width: 12, height: 12))
        }
        fillRoundedRect(ctx, rect: CGRect(x: appWin.minX + 110, y: appWin.minY + 10, width: 256, height: 26), radius: 8, color: CGColor(red: 1, green: 1, blue: 1, alpha: 0.07))
        drawText(ctx, text: "Midnight Drive — Beats | YouTube", at: CGPoint(x: appWin.minX + 124, y: appWin.minY + 15), size: 12, weight: .medium, color: .white.withAlphaComponent(0.75))

        let videoBox = CGRect(x: appWin.minX + 44, y: appWin.minY + 62, width: 780, height: 438)
        let vidGrad = CGGradient(colorsSpace: colorSpace, colors: [
            CGColor(red: 0.17, green: 0.06, blue: 0.09, alpha: 1),
            CGColor(red: 0.07, green: 0.08, blue: 0.14, alpha: 1),
        ] as CFArray, locations: [0, 1])!
        ctx.saveGState()
        ctx.addPath(CGPath(roundedRect: videoBox, cornerWidth: 14, cornerHeight: 14, transform: nil))
        ctx.clip()
        ctx.drawLinearGradient(vidGrad, start: videoBox.origin, end: CGPoint(x: videoBox.maxX, y: videoBox.maxY), options: [])
        ctx.restoreGState()
        fillRoundedRect(ctx, rect: CGRect(x: videoBox.midX - 28, y: videoBox.midY - 28, width: 56, height: 56), radius: 28, color: CGColor(red: 0, green: 0, blue: 0, alpha: 0.48))
        drawSFSymbol(ctx, name: "play.fill", center: CGPoint(x: videoBox.midX + 2, y: videoBox.midY), pointSize: 20, color: .white.withAlphaComponent(0.92))
        fillRoundedRect(ctx, rect: CGRect(x: videoBox.minX + 20, y: videoBox.maxY - 18, width: videoBox.width - 40, height: 3), radius: 1.5, color: CGColor(red: 1, green: 1, blue: 1, alpha: 0.16))
        fillRoundedRect(ctx, rect: CGRect(x: videoBox.minX + 20, y: videoBox.maxY - 18, width: 260, height: 3), radius: 1.5, color: CGColor(red: 1.0, green: 0.25, blue: 0.30, alpha: 0.90))
        drawText(ctx, text: "Midnight Drive — Late Night Beats", at: CGPoint(x: videoBox.minX + 2, y: videoBox.maxY + 14), size: 20, weight: .semibold, color: .white.withAlphaComponent(0.90))
        drawText(ctx, text: "YouTube  ·  1.2M views", at: CGPoint(x: videoBox.minX + 2, y: videoBox.maxY + 42), size: 13.5, weight: .regular, color: .white.withAlphaComponent(0.45))

        // Top Menu Bar with accurate metrics so ALL menus including Window + Help sit cleanly left of camera!
        let menuH: CGFloat = 38
        fillRoundedRect(ctx, rect: CGRect(x: screenRect.minX, y: screenRect.minY, width: screenRect.width, height: menuH), radius: 0, color: CGColor(red: 0.04, green: 0.045, blue: 0.06, alpha: 0.88))

        let leftMenus = ["", "Chrome", "File", "Edit", "View", "History", "Bookmarks", "Profiles", "Tab", "Window", "Help"]
        var mx: CGFloat = screenRect.minX + 20
        for (i, item) in leftMenus.enumerated() {
            let isHelp = item == "Help"
            let wt: NSFont.Weight = i <= 1 ? .semibold : .medium
            let w = measureTextWidth(item, size: 13.5, weight: wt)
            let highlightHelp = isHelp && t > 2.8 && t < 6.4
            if highlightHelp {
                fillRoundedRect(ctx, rect: CGRect(x: mx - 6, y: screenRect.minY + 6, width: w + 12, height: 26), radius: 6, color: CGColor(red: 0.25, green: 0.85, blue: 1.0, alpha: 0.16))
            }
            let col: NSColor = highlightHelp
                ? NSColor(red: 0.45, green: 0.94, blue: 1.0, alpha: 1.0)
                : NSColor.white.withAlphaComponent(i <= 1 ? 0.95 : 0.84)
            drawText(ctx, text: item, at: CGPoint(x: mx, y: screenRect.minY + 10), size: 13.5, weight: wt, color: col)
            mx += w + 15
        }

        // Right Status Bar (SF symbols + Battery + Time)
        drawSFSymbol(ctx, name: "wifi", center: CGPoint(x: screenRect.maxX - 154, y: screenRect.minY + 19), pointSize: 12.5, color: .white.withAlphaComponent(0.88))
        drawText(ctx, text: "98%   Fri 02:45", at: CGPoint(x: screenRect.maxX - 18, y: screenRect.minY + 10), size: 13.5, weight: .medium, color: .white.withAlphaComponent(0.88), align: .right, maxWidth: 120)

        // 3. Animated Dweep Island Geometry
        let cx = screenRect.midX
        let topY = screenRect.minY
        let stemH: CGFloat = 38
        let hardwareStemW: CGFloat = 216
        let peekTotalW: CGFloat = 314

        let peekProgress = springOut(2.5, 3.05, t) * (1.0 - smoothstep(14.9, 15.2, t))
        let expandProgress = springOut(6.6, 7.15, t) * (1.0 - smoothstep(14.6, 15.05, t))
        let hudFlash = smoothstep(4.7, 4.9, t) * (1.0 - smoothstep(6.1, 6.4, t))

        let stemW = lerp(hardwareStemW, peekTotalW, peekProgress)
        let bodyW = lerp(peekTotalW, CGFloat(560), expandProgress)
        let bodyH = lerp(CGFloat(0), CGFloat(250), expandProgress)
        let earR = lerp(CGFloat(0), CGFloat(9), peekProgress)
        let bottomR = lerp(CGFloat(10), CGFloat(26), expandProgress)

        let rimAlpha = 0.08 + 0.25 * expandProgress + 0.16 * peekProgress
        let rimColor: CGColor = t > 11.0 && t < 14.5
            ? CGColor(red: 0.25, green: 0.85, blue: 1.0, alpha: rimAlpha)
            : (t > 2.6 && t < 11.0
                ? CGColor(red: 1.0, green: 0.30, blue: 0.36, alpha: rimAlpha)
                : CGColor(red: 1, green: 1, blue: 1, alpha: rimAlpha))

        drawNotchShape(ctx, centerX: cx, topY: topY, stemW: stemW, stemH: stemH, bodyW: bodyW, bodyH: bodyH, earR: earR, bottomR: bottomR, rimColor: rimColor)

        // Hardware camera lens dot
        ctx.setFillColor(CGColor(red: 0.08, green: 0.10, blue: 0.15, alpha: 1))
        ctx.fillEllipse(in: CGRect(x: cx - 5.5, y: topY + 13, width: 11, height: 11))
        ctx.setFillColor(CGColor(red: 0.18, green: 0.32, blue: 0.52, alpha: 0.7))
        ctx.fillEllipse(in: CGRect(x: cx - 2.5, y: topY + 16, width: 5, height: 5))

        // Beside-Camera Peek Ears
        if peekProgress > 0.12 {
            let leftEarCenter = cx - hardwareStemW / 2 - 22
            let rightEarCenter = cx + hardwareStemW / 2 + 22
            let earAlpha = CGFloat(peekProgress)

            if hudFlash > 0.1 {
                ctx.saveGState()
                ctx.setAlpha(CGFloat(hudFlash))
                drawSFSymbol(ctx, name: "speaker.wave.3.fill", center: CGPoint(x: leftEarCenter, y: topY + 19), pointSize: 12, color: .white)
                let hudBar = CGRect(x: rightEarCenter - 16, y: topY + 16, width: 32, height: 6)
                fillRoundedRect(ctx, rect: hudBar, radius: 3, color: CGColor(red: 1, green: 1, blue: 1, alpha: 0.25))
                fillRoundedRect(ctx, rect: CGRect(x: hudBar.minX, y: hudBar.minY, width: 24, height: 6), radius: 3, color: CGColor(red: 1, green: 1, blue: 1, alpha: 0.95))
                ctx.restoreGState()
            } else {
                ctx.saveGState()
                ctx.setAlpha(earAlpha)
                let artThumb = CGRect(x: leftEarCenter - 11, y: topY + 8, width: 22, height: 22)
                fillRoundedRect(ctx, rect: artThumb, radius: 6, color: CGColor(red: 0.96, green: 0.25, blue: 0.34, alpha: 0.95))
                drawSFSymbol(ctx, name: "play.fill", center: CGPoint(x: artThumb.midX + 0.5, y: artThumb.midY), pointSize: 9, color: .white)

                for b in 0..<4 {
                    let wave = 0.28 + 0.72 * abs(sin(t * (3.8 + Double(b) * 0.9) + Double(b) * 1.1))
                    let bh = CGFloat(16 * wave)
                    let bx = rightEarCenter - 11 + CGFloat(b) * 6.2
                    let by = topY + 19 - bh / 2
                    fillRoundedRect(ctx, rect: CGRect(x: bx, y: by, width: 3.4, height: bh), radius: 1.7, color: CGColor(red: 1, green: 0.32, blue: 0.38, alpha: 0.96))
                }
                ctx.restoreGState()
            }
        }

        // Expanded Body UI
        if expandProgress > 0.25 {
            let bAlpha = CGFloat(smoothstep(0.25, 0.85, expandProgress))
            let bL = cx - bodyW / 2
            let bTop = topY + stemH
            ctx.saveGState()
            ctx.setAlpha(bAlpha)

            let activeTabIndex: Int = (t < 10.9) ? 0 : ((t < 13.0) ? 1 : 2)
            let pillSlide01 = smoothstep(10.8, 11.2, t)
            let pillSlide12 = smoothstep(12.9, 13.3, t)
            let visualTabPos = pillSlide01 + pillSlide12

            let tabBar = CGRect(x: bL + 18, y: bTop + 12, width: 246, height: 32)
            fillRoundedRect(ctx, rect: tabBar, radius: 16, color: CGColor(red: 1, green: 1, blue: 1, alpha: 0.07))
            let pillW: CGFloat = 78
            let activePill = CGRect(x: tabBar.minX + 3 + CGFloat(visualTabPos) * (pillW + 3), y: tabBar.minY + 3, width: pillW, height: 26)
            fillRoundedRect(ctx, rect: activePill, radius: 13, color: CGColor(red: 1, green: 1, blue: 1, alpha: 0.18))

            let tabTitles = ["Now", "Drop", "Clips"]
            for (idx, title) in tabTitles.enumerated() {
                let isSel = activeTabIndex == idx
                drawText(ctx, text: title, at: CGPoint(x: tabBar.minX + 3 + CGFloat(idx) * (pillW + 3) + pillW / 2, y: tabBar.minY + 7), size: 13.5, weight: .semibold, color: .white.withAlphaComponent(isSel ? 0.98 : 0.55), align: .center, maxWidth: pillW)
            }

            let rightSyms = ["pin", "gearshape", "eye.fill", "chevron.up"]
            for (i, sym) in rightSyms.enumerated() {
                let rx = bL + bodyW - 18 - CGFloat(4 - i) * 30
                let box = CGRect(x: rx, y: bTop + 15, width: 24, height: 24)
                fillRoundedRect(ctx, rect: box, radius: 12, color: CGColor(red: 1, green: 1, blue: 1, alpha: 0.08))
                drawSFSymbol(ctx, name: sym, center: CGPoint(x: box.midX, y: box.midY), pointSize: 10.5, color: .white.withAlphaComponent(0.70))
            }

            let contentRect = CGRect(x: bL + 18, y: bTop + 54, width: bodyW - 36, height: 178)

            if activeTabIndex == 0 {
                let mediaCard = CGRect(x: contentRect.minX, y: contentRect.minY, width: contentRect.width, height: 74)
                fillRoundedRect(ctx, rect: mediaCard, radius: 16, color: CGColor(red: 1, green: 1, blue: 1, alpha: 0.08))

                let thumb = CGRect(x: mediaCard.minX + 12, y: mediaCard.minY + 12, width: 76, height: 50)
                fillRoundedRect(ctx, rect: thumb, radius: 10, color: CGColor(red: 0.92, green: 0.22, blue: 0.30, alpha: 0.92))
                drawSFSymbol(ctx, name: "play.fill", center: CGPoint(x: thumb.midX + 1, y: thumb.midY), pointSize: 18, color: .white)

                drawText(ctx, text: "Midnight Drive — Beats", at: CGPoint(x: thumb.maxX + 14, y: mediaCard.minY + 16), size: 15, weight: .semibold, color: .white)
                drawText(ctx, text: "YouTube · Chrome", at: CGPoint(x: thumb.maxX + 14, y: mediaCard.minY + 38), size: 12.5, weight: .regular, color: .white.withAlphaComponent(0.58))

                drawSFSymbol(ctx, name: "backward.fill", center: CGPoint(x: mediaCard.maxX - 88, y: mediaCard.midY), pointSize: 13, color: .white.withAlphaComponent(0.9))
                drawSFSymbol(ctx, name: "pause.circle.fill", center: CGPoint(x: mediaCard.maxX - 55, y: mediaCard.midY), pointSize: 24, color: .white)
                drawSFSymbol(ctx, name: "forward.fill", center: CGPoint(x: mediaCard.maxX - 22, y: mediaCard.midY), pointSize: 13, color: .white.withAlphaComponent(0.9))

                let calRow = CGRect(x: contentRect.minX, y: mediaCard.maxY + 8, width: contentRect.width, height: 34)
                fillRoundedRect(ctx, rect: calRow, radius: 11, color: CGColor(red: 1, green: 1, blue: 1, alpha: 0.07))
                drawSFSymbol(ctx, name: "calendar", center: CGPoint(x: calRow.minX + 18, y: calRow.midY), pointSize: 11.5, color: NSColor(red: 1, green: 0.65, blue: 0.16, alpha: 1))
                drawText(ctx, text: "Design Sync · in 8m", at: CGPoint(x: calRow.minX + 34, y: calRow.minY + 8), size: 13, weight: .medium, color: .white.withAlphaComponent(0.92))
                let joinPill = CGRect(x: calRow.maxX - 72, y: calRow.minY + 6, width: 60, height: 22)
                fillRoundedRect(ctx, rect: joinPill, radius: 11, color: CGColor(red: 0.18, green: 0.82, blue: 0.44, alpha: 0.28))
                drawText(ctx, text: "Join ↗", at: CGPoint(x: joinPill.midX, y: joinPill.minY + 3), size: 11.5, weight: .semibold, color: NSColor(red: 0.30, green: 0.94, blue: 0.56, alpha: 1), align: .center, maxWidth: 56)

                let footY = calRow.maxY + 8
                let volBox = CGRect(x: contentRect.minX, y: footY, width: 254, height: 42)
                let timerBox = CGRect(x: volBox.maxX + 8, y: footY, width: 156, height: 42)
                let batBox = CGRect(x: timerBox.maxX + 8, y: footY, width: contentRect.width - volBox.width - timerBox.width - 16, height: 42)
                for r in [volBox, timerBox, batBox] { fillRoundedRect(ctx, rect: r, radius: 12, color: CGColor(red: 1, green: 1, blue: 1, alpha: 0.07)) }

                drawSFSymbol(ctx, name: "speaker.wave.2.fill", center: CGPoint(x: volBox.minX + 18, y: volBox.midY), pointSize: 12, color: .white.withAlphaComponent(0.88))
                fillRoundedRect(ctx, rect: CGRect(x: volBox.minX + 36, y: volBox.midY - 3, width: 156, height: 6), radius: 3, color: CGColor(red: 1, green: 1, blue: 1, alpha: 0.18))
                fillRoundedRect(ctx, rect: CGRect(x: volBox.minX + 36, y: volBox.midY - 3, width: 114, height: 6), radius: 3, color: CGColor(red: 1, green: 1, blue: 1, alpha: 0.92))
                drawText(ctx, text: "73%", at: CGPoint(x: volBox.maxX - 10, y: volBox.minY + 13), size: 11, weight: .medium, color: .white.withAlphaComponent(0.72), align: .right, maxWidth: 40, monospaced: true)

                drawSFSymbol(ctx, name: "timer", center: CGPoint(x: timerBox.minX + 17, y: timerBox.midY), pointSize: 11.5, color: .cyan)
                drawText(ctx, text: "25:00  15  25", at: CGPoint(x: timerBox.minX + 31, y: timerBox.minY + 12), size: 12, weight: .semibold, color: .white.withAlphaComponent(0.92), monospaced: true)

                drawSFSymbol(ctx, name: "bolt.fill", center: CGPoint(x: batBox.minX + 22, y: batBox.midY), pointSize: 11, color: NSColor(red: 0.35, green: 0.94, blue: 0.56, alpha: 1))
                drawText(ctx, text: "98%", at: CGPoint(x: batBox.minX + 35, y: batBox.minY + 12), size: 12.5, weight: .semibold, color: .white.withAlphaComponent(0.94))
            } else if activeTabIndex == 1 {
                let btnAdd = CGRect(x: contentRect.minX, y: contentRect.minY, width: 88, height: 28)
                let btnShare = CGRect(x: btnAdd.maxX + 8, y: contentRect.minY, width: 128, height: 28)
                let btnMerge = CGRect(x: btnShare.maxX + 8, y: contentRect.minY, width: 118, height: 28)
                fillRoundedRect(ctx, rect: btnAdd, radius: 14, color: CGColor(red: 1, green: 1, blue: 1, alpha: 0.15))
                fillRoundedRect(ctx, rect: btnShare, radius: 14, color: CGColor(red: 0.22, green: 0.82, blue: 0.98, alpha: 0.32))
                fillRoundedRect(ctx, rect: btnMerge, radius: 14, color: CGColor(red: 1, green: 1, blue: 1, alpha: 0.11))
                drawText(ctx, text: "+ Add Files", at: CGPoint(x: btnAdd.midX, y: btnAdd.minY + 6), size: 12, weight: .medium, color: .white, align: .center, maxWidth: 84)
                drawText(ctx, text: "Sharing QR", at: CGPoint(x: btnShare.midX, y: btnShare.minY + 6), size: 12, weight: .semibold, color: .cyan, align: .center, maxWidth: 122)
                drawText(ctx, text: "Combine PDFs", at: CGPoint(x: btnMerge.midX, y: btnMerge.minY + 6), size: 12, weight: .medium, color: .white, align: .center, maxWidth: 112)

                let listW: CGFloat = contentRect.width - 120
                let files = ["Boarding_Pass.pdf", "Q3_Invoice.pdf", "Desk_Photo.png"]
                for (i, fn) in files.enumerated() {
                    let row = CGRect(x: contentRect.minX, y: contentRect.minY + 40 + CGFloat(i) * 42, width: listW, height: 34)
                    fillRoundedRect(ctx, rect: row, radius: 10, color: CGColor(red: 1, green: 1, blue: 1, alpha: 0.08))
                    drawSFSymbol(ctx, name: i < 2 ? "doc.richtext.fill" : "photo.fill", center: CGPoint(x: row.minX + 18, y: row.midY), pointSize: 12, color: .white.withAlphaComponent(0.78))
                    drawText(ctx, text: fn, at: CGPoint(x: row.minX + 34, y: row.minY + 8), size: 12.5, weight: .medium, color: .white.withAlphaComponent(0.92))
                }

                let qrShow = smoothstep(11.4, 11.8, t)
                if qrShow > 0.05 {
                    let qrCard = CGRect(x: contentRect.maxX - 108, y: contentRect.minY + 38, width: 108, height: 128)
                    fillRoundedRect(ctx, rect: qrCard, radius: 14, color: CGColor(red: 1, green: 1, blue: 1, alpha: 0.10))
                    drawQRPattern(ctx, rect: CGRect(x: qrCard.minX + 11, y: qrCard.minY + 10, width: 86, height: 86), alpha: CGFloat(qrShow))
                    drawText(ctx, text: "Scan on Phone", at: CGPoint(x: qrCard.midX, y: qrCard.maxY - 24), size: 10.5, weight: .semibold, color: .cyan, align: .center, maxWidth: 100)
                }
            } else {
                let searchBar = CGRect(x: contentRect.minX, y: contentRect.minY, width: contentRect.width - 66, height: 28)
                fillRoundedRect(ctx, rect: searchBar, radius: 14, color: CGColor(red: 1, green: 1, blue: 1, alpha: 0.09))
                drawSFSymbol(ctx, name: "magnifyingglass", center: CGPoint(x: searchBar.minX + 16, y: searchBar.midY), pointSize: 11, color: .white.withAlphaComponent(0.5))
                drawText(ctx, text: "Search clipboard…", at: CGPoint(x: searchBar.minX + 30, y: searchBar.minY + 6), size: 12, color: .white.withAlphaComponent(0.5))

                let clickCopy = smoothstep(13.9, 14.1, t)
                let rows: [(badge: String, badgeBg: CGColor, txt: String, action: String)] = [
                    ("IMG", CGColor(red: 0.20, green: 0.78, blue: 0.96, alpha: 0.35), "Screenshot (1512×982) · Just now", clickCopy > 0.5 ? "Copied" : "To Drop"),
                    ("#0A84FF", CGColor(red: 0.04, green: 0.52, blue: 1.0, alpha: 0.95), "#0A84FF · 1m ago", "Color"),
                    ("Protected", CGColor(red: 0.68, green: 0.32, blue: 0.87, alpha: 0.35), "Private password hidden · 3m ago", "Masked"),
                ]
                for (i, item) in rows.enumerated() {
                    let row = CGRect(x: contentRect.minX, y: contentRect.minY + 38 + CGFloat(i) * 44, width: contentRect.width, height: 36)
                    let rowHighlight = (i == 0 && clickCopy > 0.5)
                    fillRoundedRect(ctx, rect: row, radius: 10, color: rowHighlight ? CGColor(red: 0.16, green: 0.82, blue: 0.44, alpha: 0.16) : CGColor(red: 1, green: 1, blue: 1, alpha: 0.07))

                    let pill = CGRect(x: row.minX + 10, y: row.minY + 8, width: 68, height: 20)
                    fillRoundedRect(ctx, rect: pill, radius: 10, color: item.badgeBg)
                    drawText(ctx, text: item.badge, at: CGPoint(x: pill.midX, y: pill.minY + 3), size: 10, weight: .semibold, color: .white, align: .center, maxWidth: 64)

                    drawText(ctx, text: item.txt, at: CGPoint(x: pill.maxX + 10, y: row.minY + 9), size: 12, weight: .medium, color: .white.withAlphaComponent(i == 2 ? 0.65 : 0.92))

                    let actPill = CGRect(x: row.maxX - 76, y: row.minY + 7, width: 66, height: 22)
                    fillRoundedRect(ctx, rect: actPill, radius: 11, color: rowHighlight ? CGColor(red: 0.18, green: 0.85, blue: 0.45, alpha: 0.32) : CGColor(red: 1, green: 1, blue: 1, alpha: 0.11))
                    drawText(ctx, text: item.action, at: CGPoint(x: actPill.midX, y: actPill.minY + 4), size: 10.5, weight: .semibold, color: rowHighlight ? NSColor(red: 0.32, green: 0.96, blue: 0.58, alpha: 1) : .white.withAlphaComponent(0.9), align: .center, maxWidth: 62)
                }
            }

            ctx.restoreGState()
        }

        // Animated Cursor inside screenRect
        var cursorPt = CGPoint(x: 1120, y: 540)
        if t < 2.2 {
            let p = smoothstep(0.5, 2.0, t)
            cursorPt = CGPoint(x: lerp(1120, cx, p), y: lerp(540, topY + 20, p))
        } else if t < 6.6 {
            cursorPt = CGPoint(x: cx, y: topY + 20)
        } else if t < 7.5 {
            let p = smoothstep(6.6, 7.2, t)
            cursorPt = CGPoint(x: lerp(cx, cx + 10, p), y: lerp(topY + 20, topY + 80, p))
        } else if t < 11.2 {
            let p = smoothstep(10.6, 11.0, t)
            cursorPt = CGPoint(x: lerp(cx + 10, cx - 108, p), y: lerp(topY + 80, topY + 66, p))
        } else if t < 13.3 {
            let p = smoothstep(12.8, 13.2, t)
            cursorPt = CGPoint(x: lerp(cx - 108, cx - 24, p), y: topY + 66)
        } else if t < 14.5 {
            let p = smoothstep(13.4, 13.9, t)
            cursorPt = CGPoint(x: lerp(cx - 24, cx - 40, p), y: lerp(topY + 66, topY + 148, p))
        } else {
            let p = smoothstep(14.5, 15.1, t)
            cursorPt = CGPoint(x: lerp(cx - 40, 1160, p), y: lerp(topY + 148, 560, p))
        }
        drawCursor(ctx, at: cursorPt)

        // End screenRect clip BEFORE drawing below-bezel Keynote Caption!
        ctx.restoreGState()

        let captionText: String
        if t < 2.6 {
            captionText = "Lives cleanly inside your MacBook notch"
        } else if t < 4.7 {
            captionText = "Fits beside the camera — never blocks Help or browser tabs"
        } else if t < 6.5 {
            captionText = "Volume and brightness right beside the camera"
        } else if t < 10.9 {
            captionText = "Hover to control music, meetings, and focus timers"
        } else if t < 13.1 {
            captionText = "Drop files to send straight to your phone — or merge PDFs"
        } else {
            captionText = "Instant clipboard history for screenshots, colors, and secrets"
        }
        drawText(ctx, text: captionText, at: CGPoint(x: 960, y: 958), size: 28, weight: .semibold, color: .white.withAlphaComponent(0.94), align: .center, maxWidth: 1400)

        ctx.restoreGState()
    }

    // 4. End Keynote Brand Slate
    if endSlateAlpha > 0.01 {
        ctx.saveGState()
        ctx.setAlpha(CGFloat(endSlateAlpha))

        let iconBox = CGRect(x: 960 - 68, y: 310, width: 136, height: 136)
        fillRoundedRect(ctx, rect: iconBox, radius: 31, color: CGColor(red: 0.06, green: 0.07, blue: 0.09, alpha: 1))
        strokeRoundedRect(ctx, rect: iconBox, radius: 31, color: CGColor(red: 1, green: 1, blue: 1, alpha: 0.18), lineWidth: 1.5)
        fillRoundedRect(ctx, rect: CGRect(x: iconBox.minX + 31, y: iconBox.minY + 22, width: 74, height: 22), radius: 11, color: CGColor(red: 0, green: 0, blue: 0, alpha: 1))
        strokeRoundedRect(ctx, rect: CGRect(x: iconBox.minX + 31, y: iconBox.minY + 22, width: 74, height: 22), radius: 11, color: CGColor(red: 0.34, green: 0.86, blue: 1.0, alpha: 0.55), lineWidth: 1.2)
        for (i, h) in [18, 30, 38, 26, 16].enumerated() {
            fillRoundedRect(ctx, rect: CGRect(x: iconBox.minX + 41 + CGFloat(i) * 12, y: iconBox.minY + 86 - CGFloat(h) / 2, width: 5, height: CGFloat(h)), radius: 2.5, color: CGColor(red: 0.34, green: 0.86, blue: 0.99, alpha: 0.95))
        }

        drawText(ctx, text: "Dweep", at: CGPoint(x: 960, y: 478), size: 64, weight: .bold, color: .white, align: .center, maxWidth: 800)
        drawText(ctx, text: "Your MacBook notch, finally useful.", at: CGPoint(x: 960, y: 560), size: 28, weight: .medium, color: .white.withAlphaComponent(0.74), align: .center, maxWidth: 1100)
        drawText(ctx, text: "Free & Open Source for macOS  ·  github.com/Zach-al/dweep", at: CGPoint(x: 960, y: 616), size: 20, weight: .medium, color: NSColor(red: 0.34, green: 0.86, blue: 0.99, alpha: 0.95), align: .center, maxWidth: 960)

        ctx.restoreGState()
    }
}

// MARK: - AVAssetWriter Setup & Encode Loop
let writer = try AVAssetWriter(outputURL: outURL, fileType: .mp4)
let videoSettings: [String: Any] = [
    AVVideoCodecKey: AVVideoCodecType.h264,
    AVVideoWidthKey: width,
    AVVideoHeightKey: height,
    AVVideoCompressionPropertiesKey: [
        AVVideoAverageBitRateKey: 3_500_000,
        AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
        AVVideoMaxKeyFrameIntervalKey: 60,
    ],
]
let input = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
input.expectsMediaDataInRealTime = false

let adaptor = AVAssetWriterInputPixelBufferAdaptor(
    assetWriterInput: input,
    sourcePixelBufferAttributes: [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
        kCVPixelBufferWidthKey as String: width,
        kCVPixelBufferHeightKey as String: height,
    ]
)

writer.add(input)
writer.startWriting()
writer.startSession(atSourceTime: .zero)

let queue = DispatchQueue(label: "dweep.video.render")
let sem = DispatchSemaphore(value: 0)

final class RenderCounter: @unchecked Sendable {
    var index = 0
}
let counter = RenderCounter()

input.requestMediaDataWhenReady(on: queue) {
    while input.isReadyForMoreMediaData {
        if counter.index >= totalFrames {
            input.markAsFinished()
            sem.signal()
            return
        }
        guard let pool = adaptor.pixelBufferPool else { continue }
        var pxBuf: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(nil, pool, &pxBuf)
        if let pxBuf {
            renderFrame(frameIdx: counter.index, to: pxBuf)
            let pts = CMTime(value: CMTimeValue(counter.index), timescale: fps)
            adaptor.append(pxBuf, withPresentationTime: pts)
        }
        counter.index += 1
    }
}

sem.wait()
let finishSem = DispatchSemaphore(value: 0)
writer.finishWriting {
    finishSem.signal()
}
finishSem.wait()

if writer.status != .completed {
    fputs("Render failed: \(writer.error?.localizedDescription ?? "unknown")\n", stderr)
    exit(1)
}
print("RENDERED_VIDEO: \(outURL.path) (\(totalFrames) frames @ \(fps)fps)")
