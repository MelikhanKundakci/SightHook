#!/usr/bin/env swift

import AppKit
import CoreGraphics
import CoreText
import Foundation
import ImageIO
import UniformTypeIdentifiers

// MARK: - Paths and errors

let repoRoot = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent()
    .deletingLastPathComponent()
let assetsDir = repoRoot.appendingPathComponent("docs/assets")
let logoURL = assetsDir.appendingPathComponent("logo.png")
let fileManager = FileManager.default

enum MediaError: Error, CustomStringConvertible {
    case render(String)
    case tool(String)
    case missing(String)

    var description: String {
        switch self {
        case .render(let detail):
            return "Rendering failed: \(detail)"
        case .tool(let detail):
            return "Media tool failed: \(detail)"
        case .missing(let detail):
            return "Missing dependency: \(detail)"
        }
    }
}

var logoImage: CGImage!

func loadLogo() -> CGImage? {
    guard let source = CGImageSourceCreateWithURL(logoURL as CFURL, nil) else {
        return nil
    }
    return CGImageSourceCreateImageAtIndex(source, 0, nil)
}

// MARK: - Palette

enum C {
    static let ink: UInt32 = 0xF2F7FA
    static let secondary: UInt32 = 0x9AA6B5
    static let tertiary: UInt32 = 0x6E7A89
    static let cyan: UInt32 = 0x5CE7F2
    static let indigo: UInt32 = 0x6B8CFF
    static let green: UInt32 = 0x6EE7A8
    static let amber: UInt32 = 0xF6C177
    static let red: UInt32 = 0xFF7A8A
    static let violet: UInt32 = 0xB59CFF
    static let hairline: UInt32 = 0xFFFFFF

    static let bg0: UInt32 = 0x05070A
    static let bg1: UInt32 = 0x0A0E14
    static let bg2: UInt32 = 0x11161E
    static let panel: UInt32 = 0x0C1117
    static let panel2: UInt32 = 0x121821
    static let card: UInt32 = 0x10161E
    static let terminal: UInt32 = 0x0E141B
    static let terminalChrome: UInt32 = 0x1A222C

    static let syntaxKeyword: UInt32 = 0x7C93FF
    static let syntaxFunction: UInt32 = 0x5CE7F2
    static let syntaxString: UInt32 = 0x79E6B4
    static let syntaxNumber: UInt32 = 0xF6C177
    static let syntaxText: UInt32 = 0xC3CEDB
    static let syntaxProperty: UInt32 = 0x9FB0C4

    static func n(_ hex: UInt32, _ alpha: CGFloat = 1) -> NSColor {
        let r = CGFloat((hex >> 16) & 0xFF) / 255
        let g = CGFloat((hex >> 8) & 0xFF) / 255
        let b = CGFloat(hex & 0xFF) / 255
        return NSColor(srgbRed: r, green: g, blue: b, alpha: alpha)
    }
}

func sf(_ size: CGFloat, _ weight: NSFont.Weight = .regular) -> NSFont {
    NSFont.systemFont(ofSize: size, weight: weight)
}

func mono(_ size: CGFloat, _ weight: NSFont.Weight = .regular) -> NSFont {
    NSFont.monospacedSystemFont(ofSize: size, weight: weight)
}

// MARK: - Math

func clamp01(_ value: Double) -> Double {
    min(max(value, 0), 1)
}

func ramp(_ value: Double, _ start: Double, _ end: Double) -> Double {
    guard end > start else { return value >= end ? 1 : 0 }
    return clamp01((value - start) / (end - start))
}

func easeInOut(_ t: Double) -> Double {
    t < 0.5 ? 4 * t * t * t : 1 - pow(-2 * t + 2, 3) / 2
}

func easeOutCubic(_ t: Double) -> Double {
    1 - pow(1 - t, 3)
}

func easeOutBack(_ t: Double) -> Double {
    let c1 = 1.70158
    let c3 = c1 + 1
    return 1 + c3 * pow(t - 1, 3) + c1 * pow(t - 1, 2)
}

func lerp(_ a: CGFloat, _ b: CGFloat, _ t: CGFloat) -> CGFloat {
    a + (b - a) * t
}

func lerp(_ a: CGPoint, _ b: CGPoint, _ t: CGFloat) -> CGPoint {
    CGPoint(x: lerp(a.x, b.x, t), y: lerp(a.y, b.y, t))
}

// MARK: - Drawer

struct TextMetrics {
    let width: CGFloat
    let ascent: CGFloat
    let descent: CGFloat
}

enum Align {
    case left
    case center
    case right
}

final class Drawer {
    let ctx: CGContext
    let width: CGFloat
    let height: CGFloat
    let scale: CGFloat
    private var alpha: CGFloat = 1

    var fullRect: CGRect {
        CGRect(x: 0, y: 0, width: width, height: height)
    }

    init?(width: CGFloat, height: CGFloat, scale: CGFloat = 1, buffer: UnsafeMutableRawPointer? = nil) {
        self.width = width
        self.height = height
        self.scale = scale

        let pixelWidth = Int((width * scale).rounded())
        let pixelHeight = Int((height * scale).rounded())
        let bytesPerRow = pixelWidth * 4
        guard pixelWidth > 0, pixelHeight > 0 else { return nil }
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let info = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue

        guard let ctx = CGContext(
            data: buffer,
            width: pixelWidth,
            height: pixelHeight,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: colorSpace,
            bitmapInfo: info
        ) else {
            return nil
        }

        self.ctx = ctx
        ctx.clear(CGRect(x: 0, y: 0, width: CGFloat(pixelWidth), height: CGFloat(pixelHeight)))
        ctx.scaleBy(x: scale, y: scale)
        ctx.setAllowsAntialiasing(true)
        ctx.setShouldAntialias(true)
        ctx.setShouldSmoothFonts(true)
        ctx.interpolationQuality = .high
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
    }

    var image: CGImage? {
        ctx.makeImage()
    }

    func userPoint(_ point: CGPoint) -> CGPoint {
        CGPoint(x: point.x, y: height - point.y)
    }

    private func rect(_ value: CGRect) -> CGRect {
        CGRect(x: value.minX, y: height - value.maxY, width: value.width, height: value.height)
    }

    func tinted(_ color: NSColor) -> NSColor {
        color.withAlphaComponent(color.alphaComponent * alpha)
    }

    func withAlpha(_ value: CGFloat, _ body: () -> Void) {
        let previous = alpha
        alpha = previous * value
        body()
        alpha = previous
    }

    func fill(_ value: CGRect, _ color: NSColor) {
        ctx.setFillColor(tinted(color).cgColor)
        ctx.fill(rect(value))
    }

    func fillRound(_ value: CGRect, _ radius: CGFloat, _ color: NSColor) {
        let converted = rect(value)
        let corner = min(radius, min(converted.width, converted.height) / 2)
        ctx.addPath(CGPath(
            roundedRect: converted,
            cornerWidth: corner,
            cornerHeight: corner,
            transform: nil
        ))
        ctx.setFillColor(tinted(color).cgColor)
        ctx.fillPath()
    }

    func strokeRound(_ value: CGRect, _ radius: CGFloat, _ color: NSColor, _ lineWidth: CGFloat) {
        let converted = rect(value)
        let corner = min(radius, min(converted.width, converted.height) / 2)
        ctx.addPath(CGPath(
            roundedRect: converted,
            cornerWidth: corner,
            cornerHeight: corner,
            transform: nil
        ))
        ctx.setStrokeColor(tinted(color).cgColor)
        ctx.setLineWidth(lineWidth)
        ctx.strokePath()
    }

    func fillCircle(_ center: CGPoint, _ radius: CGFloat, _ color: NSColor) {
        let p = userPoint(center)
        ctx.setFillColor(tinted(color).cgColor)
        ctx.fillEllipse(in: CGRect(x: p.x - radius, y: p.y - radius, width: radius * 2, height: radius * 2))
    }

    func ring(_ center: CGPoint, _ radius: CGFloat, _ color: NSColor, _ lineWidth: CGFloat) {
        let p = userPoint(center)
        ctx.setStrokeColor(tinted(color).cgColor)
        ctx.setLineWidth(lineWidth)
        ctx.strokeEllipse(in: CGRect(x: p.x - radius, y: p.y - radius, width: radius * 2, height: radius * 2))
    }

    func line(_ from: CGPoint, _ to: CGPoint, _ color: NSColor, _ lineWidth: CGFloat) {
        ctx.setStrokeColor(tinted(color).cgColor)
        ctx.setLineWidth(lineWidth)
        ctx.move(to: userPoint(from))
        ctx.addLine(to: userPoint(to))
        ctx.strokePath()
    }

    func polyline(_ points: [CGPoint], _ color: NSColor, _ lineWidth: CGFloat, closed: Bool = false) {
        guard let first = points.first else { return }
        ctx.setStrokeColor(tinted(color).cgColor)
        ctx.setLineWidth(lineWidth)
        ctx.move(to: userPoint(first))
        for point in points.dropFirst() {
            ctx.addLine(to: userPoint(point))
        }
        if closed {
            ctx.closePath()
        }
        ctx.strokePath()
    }

    func fillPolygon(_ points: [CGPoint], _ color: NSColor) {
        guard let first = points.first else { return }
        ctx.setFillColor(tinted(color).cgColor)
        ctx.move(to: userPoint(first))
        for point in points.dropFirst() {
            ctx.addLine(to: userPoint(point))
        }
        ctx.closePath()
        ctx.fillPath()
    }

    func gradient(
        _ value: CGRect,
        colors: [NSColor],
        locations: [CGFloat]? = nil,
        start: CGPoint,
        end: CGPoint
    ) {
        guard colors.count >= 2, let gradient = makeGradient(colors, locations: locations) else { return }
        ctx.saveGState()
        ctx.clip(to: rect(value))
        ctx.drawLinearGradient(
            gradient,
            start: userPoint(start),
            end: userPoint(end),
            options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
        )
        ctx.restoreGState()
    }

    func fillRoundGradient(
        _ value: CGRect,
        radius: CGFloat,
        colors: [NSColor],
        locations: [CGFloat]? = nil,
        start: CGPoint,
        end: CGPoint
    ) {
        guard colors.count >= 2, let gradient = makeGradient(colors, locations: locations) else { return }
        let converted = rect(value)
        let corner = min(radius, min(converted.width, converted.height) / 2)
        ctx.saveGState()
        ctx.addPath(CGPath(
            roundedRect: converted,
            cornerWidth: corner,
            cornerHeight: corner,
            transform: nil
        ))
        ctx.clip()
        ctx.drawLinearGradient(
            gradient,
            start: userPoint(start),
            end: userPoint(end),
            options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
        )
        ctx.restoreGState()
    }

    private func makeGradient(_ colors: [NSColor], locations: [CGFloat]?) -> CGGradient? {
        let resolved = colors.map { tinted($0) }
        let stops = locations ?? (0..<resolved.count).map {
            CGFloat($0) / CGFloat(max(resolved.count - 1, 1))
        }
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        return CGGradient(
            colorsSpace: colorSpace,
            colors: resolved.map { $0.cgColor } as CFArray,
            locations: stops
        )
    }

    func radialGlow(center: CGPoint, radius: CGFloat, color: NSColor, opacity: CGFloat) {
        let resolved = tinted(color)
        let clear = resolved.withAlphaComponent(0)
        let strong = resolved.withAlphaComponent(resolved.alphaComponent * opacity)
        guard let gradient = CGGradient(
            colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
            colors: [strong.cgColor, clear.cgColor] as CFArray,
            locations: [0, 1]
        ) else {
            return
        }
        let p = userPoint(center)
        ctx.drawRadialGradient(
            gradient,
            startCenter: p,
            startRadius: 0,
            endCenter: p,
            endRadius: radius,
            options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
        )
    }

    func radialVignette(color: NSColor, inner: CGFloat, outer: CGFloat) {
        let resolved = tinted(color)
        guard let gradient = CGGradient(
            colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
            colors: [resolved.withAlphaComponent(0).cgColor, resolved.withAlphaComponent(resolved.alphaComponent * outer).cgColor] as CFArray,
            locations: [inner, 1]
        ) else {
            return
        }
        let center = userPoint(CGPoint(x: width / 2, y: height / 2))
        ctx.drawRadialGradient(
            gradient,
            startCenter: center,
            startRadius: 0,
            endCenter: center,
            endRadius: max(width, height) * 0.78,
            options: [.drawsAfterEndLocation]
        )
    }

    func shadow(
        blur: CGFloat,
        dy: CGFloat,
        shadowColor: NSColor = NSColor.black.withAlphaComponent(0.5),
        _ body: () -> Void
    ) {
        ctx.saveGState()
        ctx.setShadow(
            offset: CGSize(width: 0, height: -dy),
            blur: blur,
            color: tinted(shadowColor).cgColor
        )
        body()
        ctx.restoreGState()
    }

    func clip(_ value: CGRect, _ body: () -> Void) {
        ctx.saveGState()
        ctx.clip(to: rect(value))
        body()
        ctx.restoreGState()
    }

    func clipRound(_ value: CGRect, radius: CGFloat, _ body: () -> Void) {
        let converted = rect(value)
        let corner = min(radius, min(converted.width, converted.height) / 2)
        ctx.saveGState()
        ctx.addPath(CGPath(
            roundedRect: converted,
            cornerWidth: corner,
            cornerHeight: corner,
            transform: nil
        ))
        ctx.clip()
        body()
        ctx.restoreGState()
    }

    func drawImage(_ image: CGImage, in value: CGRect, cornerRadius: CGFloat = 0, alpha imageAlpha: CGFloat = 1) {
        ctx.saveGState()
        ctx.setAlpha(alpha * imageAlpha)
        if cornerRadius > 0 {
            let converted = rect(value)
            let corner = min(cornerRadius, min(converted.width, converted.height) / 2)
            ctx.addPath(CGPath(
                roundedRect: converted,
                cornerWidth: corner,
                cornerHeight: corner,
                transform: nil
            ))
            ctx.clip()
        }
        ctx.draw(image, in: rect(value))
        ctx.restoreGState()
    }

    // MARK: Text

    func measure(_ string: String, font: NSFont, tracking: CGFloat = 0) -> TextMetrics {
        var attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font
        ]
        if tracking != 0 {
            attributes[NSAttributedString.Key(kCTKernAttributeName as String)] = tracking
        }
        let attributed = NSAttributedString(string: string, attributes: attributes)
        let line = CTLineCreateWithAttributedString(attributed)
        var ascent: CGFloat = 0
        var descent: CGFloat = 0
        var leading: CGFloat = 0
        let width = CGFloat(CTLineGetTypographicBounds(line, &ascent, &descent, &leading))
        return TextMetrics(width: width, ascent: ascent, descent: descent)
    }

    private func fitted(
        _ string: String,
        font: NSFont,
        tracking: CGFloat,
        maxWidth: CGFloat?
    ) -> (String, TextMetrics) {
        let full = measure(string, font: font, tracking: tracking)
        guard let maxWidth, maxWidth > 0, full.width > maxWidth else {
            return (string, full)
        }
        var characters = Array(string)
        while !characters.isEmpty {
            characters.removeLast()
            let candidate = String(characters) + "…"
            let metrics = measure(candidate, font: font, tracking: tracking)
            if metrics.width <= maxWidth {
                return (candidate, metrics)
            }
        }
        return ("…", measure("…", font: font, tracking: tracking))
    }

    @discardableResult
    func text(
        _ string: String,
        x: CGFloat,
        top: CGFloat,
        font: NSFont,
        color: NSColor,
        align: Align = .left,
        tracking: CGFloat = 0,
        maxWidth: CGFloat? = nil
    ) -> CGFloat {
        let (fittedString, metrics) = fitted(
            string,
            font: font,
            tracking: tracking,
            maxWidth: maxWidth
        )

        var attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): tinted(color).cgColor
        ]
        if tracking != 0 {
            attributes[NSAttributedString.Key(kCTKernAttributeName as String)] = tracking
        }
        let line = CTLineCreateWithAttributedString(
            NSAttributedString(string: fittedString, attributes: attributes)
        )
        let width = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))

        let drawX: CGFloat
        switch align {
        case .left:
            drawX = x
        case .center:
            drawX = x - width / 2
        case .right:
            drawX = x - width
        }

        ctx.textMatrix = .identity
        ctx.textPosition = CGPoint(x: drawX, y: height - (top + metrics.ascent))
        CTLineDraw(line, ctx)
        return width
    }

    @discardableResult
    func textIn(
        _ string: String,
        rect value: CGRect,
        font: NSFont,
        color: NSColor,
        align: Align = .left,
        tracking: CGFloat = 0
    ) -> CGFloat {
        let metrics = measure(string, font: font, tracking: tracking)
        let top = value.midY - (metrics.ascent + metrics.descent) / 2
        let x: CGFloat
        switch align {
        case .left:
            x = value.minX
        case .center:
            x = value.midX
        case .right:
            x = value.maxX
        }
        return text(
            string,
            x: x,
            top: top,
            font: font,
            color: color,
            align: align,
            tracking: tracking,
            maxWidth: value.width
        )
    }
}

// MARK: - Shared chrome

func drawWallpaper(_ d: Drawer) {
    d.gradient(
        d.fullRect,
        colors: [C.n(0x0D131B), C.n(0x080B10), C.n(0x05070A)],
        locations: [0, 0.55, 1],
        start: CGPoint(x: 0, y: 0),
        end: CGPoint(x: 0, y: d.height)
    )
    d.radialGlow(
        center: CGPoint(x: d.width * 0.84, y: d.height * 0.04),
        radius: d.width * 0.5,
        color: C.n(C.cyan),
        opacity: 0.10
    )
    d.radialGlow(
        center: CGPoint(x: d.width * 0.14, y: d.height * 0.94),
        radius: d.width * 0.46,
        color: C.n(C.indigo),
        opacity: 0.11
    )
    d.radialGlow(
        center: CGPoint(x: d.width * 0.52, y: d.height * 0.46),
        radius: d.width * 0.42,
        color: C.n(0x26365E),
        opacity: 0.20
    )
    d.gradient(
        CGRect(x: 0, y: 0, width: d.width, height: d.height * 0.22),
        colors: [C.n(C.hairline, 0.04), C.n(C.hairline, 0)],
        start: CGPoint(x: 0, y: 0),
        end: CGPoint(x: 0, y: d.height * 0.22)
    )
    d.radialVignette(color: C.n(0x000000, 0.9), inner: 0.42, outer: 0.55)
}

enum SightHookIconState {
    case idle
    case watching
    case triggered
}

func drawSightHookGlyph(
    _ d: Drawer,
    center: CGPoint,
    size: CGFloat,
    color: NSColor,
    lineWidth: CGFloat = 1.7,
    glow: CGFloat = 0
) {
    if glow > 0 {
        d.radialGlow(
            center: center,
            radius: size * 2.6,
            color: color,
            opacity: 0.55 * glow
        )
    }
    let half = size / 2
    let arm = size * 0.36
    let lw = lineWidth
    let corners: [[CGPoint]] = [
        [
            CGPoint(x: center.x - half, y: center.y - half + arm),
            CGPoint(x: center.x - half, y: center.y - half),
            CGPoint(x: center.x - half + arm, y: center.y - half)
        ],
        [
            CGPoint(x: center.x + half - arm, y: center.y - half),
            CGPoint(x: center.x + half, y: center.y - half),
            CGPoint(x: center.x + half, y: center.y - half + arm)
        ],
        [
            CGPoint(x: center.x + half, y: center.y + half - arm),
            CGPoint(x: center.x + half, y: center.y + half),
            CGPoint(x: center.x + half - arm, y: center.y + half)
        ],
        [
            CGPoint(x: center.x - half + arm, y: center.y + half),
            CGPoint(x: center.x - half, y: center.y + half),
            CGPoint(x: center.x - half, y: center.y + half - arm)
        ]
    ]
    for corner in corners {
        d.polyline(corner, color, lw)
    }
    d.fillCircle(center, size * 0.12, color)
}

func drawWiFi(_ d: Drawer, center: CGPoint, scale: CGFloat) {
    let color = C.n(C.hairline, 0.68)
    let base = CGPoint(x: center.x, y: center.y + 4 * scale)
    let userBase = d.userPoint(base)
    for radius in [3.0, 6.0, 9.0] {
        d.ctx.addArc(
            center: userBase,
            radius: radius * scale,
            startAngle: .pi * 0.22,
            endAngle: .pi * 0.78,
            clockwise: false
        )
    }
    d.ctx.setStrokeColor(d.tinted(color).cgColor)
    d.ctx.setLineWidth(1.25 * scale)
    d.ctx.strokePath()
    d.fillCircle(base, 1.15 * scale, color)
}

func drawBattery(_ d: Drawer, rect: CGRect, level: CGFloat) {
    d.strokeRound(rect, 2.5, C.n(C.hairline, 0.42), 1)
    let inner = rect.insetBy(dx: 1.6, dy: 1.6)
    let fillWidth = max(0, inner.width * level)
    if fillWidth > 0 {
        d.fillRound(
            CGRect(x: inner.minX, y: inner.minY, width: fillWidth, height: inner.height),
            1.2,
            C.n(C.hairline, 0.72)
        )
    }
    d.fillRound(
        CGRect(x: rect.maxX + 1, y: rect.midY - 2, width: 2, height: 4),
        1,
        C.n(C.hairline, 0.38)
    )
}

@discardableResult
func drawMenuBar(_ d: Drawer, state: SightHookIconState, pulse: CGFloat) -> CGPoint {
    let height: CGFloat = 30
    d.gradient(
        CGRect(x: 0, y: 0, width: d.width, height: height),
        colors: [C.n(0x0A0E14, 0.92), C.n(0x070A0E, 0.9)],
        start: CGPoint(x: 0, y: 0),
        end: CGPoint(x: 0, y: height)
    )
    d.fill(
        CGRect(x: 0, y: height - 1, width: d.width, height: 1),
        C.n(C.hairline, 0.08)
    )

    let menuFont = sf(13, .medium)
    let appFont = sf(13, .semibold)
    _ = d.text(
        "\u{F8FF}",
        x: 18,
        top: 6.5,
        font: sf(15),
        color: C.n(C.ink, 0.88)
    )

    var menuX: CGFloat = 44
    let menus = ["SightHook", "File", "Edit", "View", "Window", "Help"]
    for (index, name) in menus.enumerated() {
        let font = index == 0 ? appFont : menuFont
        let color = index == 0 ? C.n(C.ink, 0.94) : C.n(C.ink, 0.66)
        let width = d.text(name, x: menuX, top: 7, font: font, color: color)
        menuX += width + 20
    }

    let clockFont = sf(12.5, .medium)
    let clockText = "9:41"
    let clockWidth = d.measure(clockText, font: clockFont).width
    let clockRight = d.width - 18
    _ = d.text(
        clockText,
        x: clockRight,
        top: 7.5,
        font: clockFont,
        color: C.n(C.ink, 0.8),
        align: .right
    )

    let clockLeft = clockRight - clockWidth
    let batteryRect = CGRect(x: clockLeft - 42, y: 10.5, width: 22, height: 9)
    drawBattery(d, rect: batteryRect, level: 0.84)

    let wifiCenter = CGPoint(x: batteryRect.minX - 22, y: 15)
    drawWiFi(d, center: wifiCenter, scale: 1)

    let iconCenter = CGPoint(x: wifiCenter.x - 30, y: 15)
    let iconColor: NSColor
    switch state {
    case .idle:
        iconColor = C.n(C.ink, 0.82)
    case .watching:
        iconColor = C.n(C.cyan, 0.95)
    case .triggered:
        iconColor = C.n(C.cyan)
    }
    drawSightHookGlyph(
        d,
        center: iconCenter,
        size: 15,
        color: iconColor,
        lineWidth: 1.75,
        glow: max(0, pulse)
    )
    return iconCenter
}

func windowBase(_ d: Drawer, rect: CGRect, radius: CGFloat, fill: NSColor, shadowBlur: CGFloat = 38) {
    d.shadow(
        blur: shadowBlur,
        dy: shadowBlur * 0.38,
        shadowColor: NSColor.black.withAlphaComponent(0.5)
    ) {
        d.fillRound(rect, radius, fill)
    }
}

func windowBorder(_ d: Drawer, rect: CGRect, radius: CGFloat) {
    d.strokeRound(rect.insetBy(dx: 0.5, dy: 0.5), max(radius - 0.5, 1), C.n(C.hairline, 0.09), 1)
}

func drawTrafficLights(_ d: Drawer, origin: CGPoint, radius: CGFloat = 5.5) {
    let colors: [UInt32] = [0xFF5F57, 0xFEBC2E, 0x28C840]
    for (index, hex) in colors.enumerated() {
        let center = CGPoint(x: origin.x + CGFloat(index) * (radius * 3.3), y: origin.y)
        d.fillCircle(center, radius, C.n(hex))
        d.ring(center, radius, C.n(0x000000, 0.22), 1)
        d.fillCircle(
            CGPoint(x: center.x - radius * 0.3, y: center.y - radius * 0.32),
            radius * 0.34,
            C.n(C.hairline, 0.22)
        )
    }
}

@discardableResult
func drawPill(
    _ d: Drawer,
    text label: String,
    x: CGFloat,
    y: CGFloat,
    height: CGFloat = 20,
    font: NSFont,
    textColor: NSColor,
    fill: NSColor,
    border: NSColor? = nil,
    padding: CGFloat = 9,
    tracking: CGFloat = 0
) -> CGFloat {
    let width = ceil(d.measure(label, font: font, tracking: tracking).width + padding * 2)
    let rect = CGRect(x: x, y: y, width: width, height: height)
    d.fillRound(rect, height / 2, fill)
    if let border {
        d.strokeRound(rect, height / 2, border, 1)
    }
    _ = d.textIn(
        label,
        rect: CGRect(x: rect.minX + padding, y: rect.minY, width: rect.width - padding * 2, height: height),
        font: font,
        color: textColor,
        align: .center,
        tracking: tracking
    )
    return width
}

func drawCheck(_ d: Drawer, center: CGPoint, radius: CGFloat, color: NSColor) {
    d.fillCircle(center, radius, color.withAlphaComponent(0.14))
    d.ring(center, radius, color.withAlphaComponent(0.42), 1)
    d.polyline(
        [
            CGPoint(x: center.x - radius * 0.44, y: center.y + radius * 0.02),
            CGPoint(x: center.x - radius * 0.12, y: center.y + radius * 0.34),
            CGPoint(x: center.x + radius * 0.46, y: center.y - radius * 0.34)
        ],
        color,
        max(1.2, radius * 0.18)
    )
}

func drawCardBackground(
    _ d: Drawer,
    rect: CGRect,
    radius: CGFloat = 12,
    fill: NSColor = C.n(C.card),
    border: NSColor = C.n(C.hairline, 0.06),
    shadowBlur: CGFloat? = nil
) {
    if let shadowBlur {
        d.shadow(
            blur: shadowBlur,
            dy: shadowBlur * 0.35,
            shadowColor: NSColor.black.withAlphaComponent(0.45)
        ) {
            d.fillRound(rect, radius, fill)
        }
    } else {
        d.fillRound(rect, radius, fill)
    }
    d.strokeRound(rect.insetBy(dx: 0.5, dy: 0.5), max(radius - 0.5, 1), border, 1)
}

// MARK: - Terminal

struct TerminalMetrics {
    let rect: CGRect
    let contentX: CGFloat
    let promptTop: CGFloat
    let compileTop: CGFloat
    let progressTop: CGFloat
    let logTop: CGFloat
}

func terminalMetrics(_ rect: CGRect) -> TerminalMetrics {
    let bodyTop = rect.minY + 38
    return TerminalMetrics(
        rect: rect,
        contentX: rect.minX + 26,
        promptTop: bodyTop + 22,
        compileTop: bodyTop + 52,
        progressTop: bodyTop + 84,
        logTop: bodyTop + 118
    )
}

func drawTerminalWindow(_ d: Drawer, rect: CGRect, progress: Double, time: Double) {
    let radius: CGFloat = 14
    windowBase(d, rect: rect, radius: radius, fill: C.n(C.terminal), shadowBlur: 46)

    d.clipRound(rect, radius: radius) {
        d.fill(CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: 38), C.n(C.terminalChrome))
        d.fill(CGRect(x: rect.minX, y: rect.minY + 37, width: rect.width, height: 1), C.n(C.hairline, 0.06))
        d.fill(CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: 1), C.n(C.hairline, 0.08))
    }

    drawTrafficLights(d, origin: CGPoint(x: rect.minX + 20, y: rect.minY + 19))

    let tabFont = mono(11, .medium)
    let tabLabel = "build — zsh"
    let tabWidth = d.measure(tabLabel, font: tabFont).width + 46
    let tabRect = CGRect(x: rect.minX + 70, y: rect.minY + 8, width: tabWidth, height: 22)
    d.fillRound(tabRect, 6, C.n(C.hairline, 0.055))
    _ = d.text(
        ">_",
        x: tabRect.minX + 10,
        top: tabRect.minY + 4.5,
        font: mono(9.5, .semibold),
        color: C.n(C.cyan, 0.9)
    )
    _ = d.text(
        tabLabel,
        x: tabRect.minX + 29,
        top: tabRect.minY + 4.5,
        font: tabFont,
        color: C.n(0xE6EEF7, 0.9),
        maxWidth: tabRect.width - 38
    )
    _ = d.text(
        "zsh",
        x: rect.maxX - 18,
        top: rect.minY + 12,
        font: mono(9.5),
        color: C.n(C.tertiary),
        align: .right
    )

    let m = terminalMetrics(rect)
    let lineFont = mono(13.5)

    let promptLabel = "> ./Scripts/build-release.sh"
    let promptWidth = d.text(
        promptLabel,
        x: m.contentX,
        top: m.promptTop,
        font: lineFont,
        color: C.n(0xD8E4F0)
    )

    let count = min(88, 2 + Int(progress * 86))
    if progress >= 1 {
        var x = d.text(
            "** BUILD SUCCEEDED **",
            x: m.contentX,
            top: m.compileTop,
            font: mono(13.5, .semibold),
            color: C.n(C.green)
        ) + m.contentX
        x = d.text(
            " in 12.4s",
            x: x,
            top: m.compileTop,
            font: mono(13),
            color: C.n(C.tertiary)
        )
        _ = x
    } else {
        var x = m.contentX + d.text(
            "Compiling ",
            x: m.contentX,
            top: m.compileTop,
            font: lineFont,
            color: C.n(0xD8E4F0, 0.86)
        )
        x += d.text(
            "SightHookCore",
            x: x,
            top: m.compileTop,
            font: lineFont,
            color: C.n(C.cyan)
        )
        _ = d.text(
            " [\(count)/88]...",
            x: x,
            top: m.compileTop,
            font: lineFont,
            color: C.n(C.tertiary)
        )
    }

    let barWidth = min(rect.width * 0.44, 440)
    let barRect = CGRect(x: m.contentX, y: m.progressTop, width: barWidth, height: 6)
    d.fillRound(barRect, 3, C.n(C.hairline, 0.07))
    if progress > 0 {
        let fillWidth = max(6, barWidth * CGFloat(progress))
        d.fillRoundGradient(
            CGRect(x: m.contentX, y: m.progressTop, width: fillWidth, height: 6),
            radius: 3,
            colors: [C.n(C.cyan), C.n(C.indigo)],
            start: CGPoint(x: m.contentX, y: m.progressTop),
            end: CGPoint(x: m.contentX + barWidth, y: m.progressTop)
        )
    }
    _ = d.text(
        "\(Int(progress * 100))%",
        x: m.contentX + barWidth + 12,
        top: m.progressTop - 4.5,
        font: mono(10),
        color: C.n(C.tertiary)
    )

    let logs: [(String, String, UInt32)]
    if progress >= 1 {
        logs = [
            ("✓", "Build completed in 12.4s", C.green),
            ("✓", "Pixel diff matched", C.green),
            ("→", "Dispatched 3 actions", C.cyan)
        ]
    } else {
        logs = [
            ("✓", "Linked SightHookCore", C.green),
            ("✓", "Compiled OCRRegion.swift", C.green),
            ("→", "Watching for completion", C.tertiary)
        ]
    }
    for (index, entry) in logs.enumerated() {
        let y = m.logTop + CGFloat(index) * 23
        _ = d.text(
            entry.0,
            x: m.contentX,
            top: y,
            font: mono(10.5, .semibold),
            color: C.n(entry.2, 0.82)
        )
        _ = d.text(
            entry.1,
            x: m.contentX + 18,
            top: y,
            font: mono(10.5),
            color: C.n(0x7F8C9C),
            maxWidth: rect.width - 80
        )
    }

    let blink = 0.55 + 0.45 * CGFloat(sin(time * 5.4))
    if blink > 0.3 {
        d.fillRound(
            CGRect(x: m.contentX + promptWidth + 6, y: m.promptTop + 1, width: 7, height: 15),
            1.5,
            C.n(C.cyan, 0.7)
        )
    }

    windowBorder(d, rect: rect, radius: radius)
}

// MARK: - Editor

struct CodeSegment {
    let text: String
    let color: UInt32
}

func seg(_ text: String, _ color: UInt32) -> CodeSegment {
    CodeSegment(text: text, color: color)
}

let editorCode: [[CodeSegment]] = [
    [seg("import", C.syntaxKeyword), seg(" ", C.syntaxText), seg("ScreenCaptureKit", C.syntaxText)],
    [seg("import", C.syntaxKeyword), seg(" ", C.syntaxText), seg("Vision", C.syntaxText)],
    [seg("import", C.syntaxKeyword), seg(" ", C.syntaxText), seg("CoreImage", C.syntaxText)],
    [],
    [seg("public", C.syntaxKeyword), seg(" ", C.syntaxText), seg("actor", C.syntaxKeyword), seg(" ", C.syntaxText), seg("WatcherCoordinator", C.syntaxFunction), seg(" {", C.syntaxText)],
    [seg("    private", C.syntaxKeyword), seg(" ", C.syntaxText), seg("var", C.syntaxKeyword), seg(" ", C.syntaxText), seg("rules", C.syntaxProperty), seg(": [", C.syntaxText), seg("WatcherRule", C.syntaxFunction), seg("] = []", C.syntaxText)],
    [seg("    private", C.syntaxKeyword), seg(" ", C.syntaxText), seg("var", C.syntaxKeyword), seg(" ", C.syntaxText), seg("lastFrame", C.syntaxProperty), seg(": ", C.syntaxText), seg("CGImage", C.syntaxFunction), seg("?", C.syntaxText)],
    [],
    [seg("    public", C.syntaxKeyword), seg(" ", C.syntaxText), seg("func", C.syntaxKeyword), seg(" ", C.syntaxText), seg("poll", C.syntaxFunction), seg("() ", C.syntaxText), seg("async", C.syntaxKeyword), seg(" -> ", C.syntaxText), seg("WatcherPollResult", C.syntaxFunction), seg(" {", C.syntaxText)],
    [seg("        guard", C.syntaxKeyword), seg(" ", C.syntaxText), seg("let", C.syntaxKeyword), seg(" ", C.syntaxText), seg("frame", C.syntaxProperty), seg(" = ", C.syntaxText), seg("try?", C.syntaxKeyword), seg(" ", C.syntaxText), seg("await", C.syntaxKeyword), seg(" ", C.syntaxText), seg("capture", C.syntaxProperty), seg(".", C.syntaxText), seg("frame", C.syntaxFunction), seg("() ", C.syntaxText), seg("else", C.syntaxKeyword), seg(" {", C.syntaxText)],
    [seg("            return", C.syntaxKeyword), seg(" ", C.syntaxText), seg(".unchanged", C.syntaxText)],
    [seg("        }", C.syntaxText)],
    [seg("        let", C.syntaxKeyword), seg(" ", C.syntaxText), seg("text", C.syntaxProperty), seg(" = ", C.syntaxText), seg("try?", C.syntaxKeyword), seg(" ", C.syntaxText), seg("ocr", C.syntaxProperty), seg(".", C.syntaxText), seg("recognize", C.syntaxFunction), seg("(", C.syntaxText), seg("frame", C.syntaxProperty), seg(")", C.syntaxText)],
    [seg("        return", C.syntaxKeyword), seg(" ", C.syntaxText), seg("diff", C.syntaxProperty), seg(".", C.syntaxText), seg("evaluate", C.syntaxFunction), seg("(", C.syntaxText), seg("text", C.syntaxProperty), seg(", against: ", C.syntaxText), seg("lastFrame", C.syntaxProperty), seg(")", C.syntaxText)],
    [seg("    }", C.syntaxText)],
    [seg("}", C.syntaxText)]
]

func drawEditorWindow(_ d: Drawer, rect: CGRect, time: Double) {
    let radius: CGFloat = 16
    windowBase(d, rect: rect, radius: radius, fill: C.n(0x0D1219), shadowBlur: 52)

    let chromeHeight: CGFloat = 38
    let tabHeight: CGFloat = 30
    let statusHeight: CGFloat = 24
    let bodyTop = rect.minY + chromeHeight + tabHeight
    let bodyBottom = rect.maxY - statusHeight

    d.clipRound(rect, radius: radius) {
        d.fill(CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: chromeHeight), C.n(0x121A23))
        d.fill(CGRect(x: rect.minX, y: rect.minY + chromeHeight, width: rect.width, height: tabHeight), C.n(0x0F151D))
        d.fill(CGRect(x: rect.minX, y: bodyTop, width: rect.width, height: bodyBottom - bodyTop), C.n(0x0B0F15))
        d.fill(CGRect(x: rect.minX, y: rect.minY + chromeHeight - 0.5, width: rect.width, height: 1), C.n(C.hairline, 0.06))
        d.fill(CGRect(x: rect.minX, y: rect.minY + chromeHeight + tabHeight - 0.5, width: rect.width, height: 1), C.n(C.hairline, 0.05))
    }

    drawTrafficLights(d, origin: CGPoint(x: rect.minX + 20, y: rect.minY + 19))
    _ = d.text(
        "sighthook — WatcherCoordinator.swift",
        x: rect.midX,
        top: rect.minY + 13,
        font: sf(11),
        color: C.n(C.secondary, 0.9),
        align: .center
    )
    _ = d.text(
        "⌘K",
        x: rect.maxX - 18,
        top: rect.minY + 14,
        font: mono(9),
        color: C.n(C.tertiary),
        align: .right
    )

    var tabX = rect.minX + 14
    let tabs = ["WatcherCoordinator.swift", "OCRRegion.swift", "PixelDiff.swift"]
    for (index, name) in tabs.enumerated() {
        let font = mono(10.5, index == 0 ? .semibold : .regular)
        let tabW = d.measure(name, font: font).width + 30
        let tabRect = CGRect(
            x: tabX,
            y: rect.minY + chromeHeight + 4,
            width: tabW,
            height: 22
        )
        if index == 0 {
            d.fillRound(tabRect, 6, C.n(0x131A23))
            d.fillRound(
                CGRect(x: tabRect.minX + 8, y: tabRect.minY + 2, width: tabRect.width - 16, height: 1.5),
                0.75,
                C.n(C.cyan, 0.72)
            )
        }
        _ = d.text(
            name,
            x: tabRect.midX,
            top: tabRect.minY + 5,
            font: font,
            color: index == 0 ? C.n(0xE8EFF7, 0.94) : C.n(C.tertiary),
            align: .center
        )
        tabX += tabW + 4
    }

    _ = d.text(
        "src",
        x: rect.minX + 66,
        top: bodyTop + 8,
        font: mono(9.5),
        color: C.n(C.tertiary, 0.9)
    )
    _ = d.text(
        "›",
        x: rect.minX + 86,
        top: bodyTop + 8,
        font: mono(9.5),
        color: C.n(C.tertiary, 0.6)
    )
    _ = d.text(
        "WatcherCoordinator.swift",
        x: rect.minX + 100,
        top: bodyTop + 8,
        font: mono(9.5),
        color: C.n(C.secondary, 0.9)
    )

    let lineHeight: CGFloat = 23
    let codeTop = bodyTop + 34
    let gutterRight = rect.minX + 50
    let codeX = rect.minX + 68

    d.fill(
        CGRect(x: rect.minX + 58, y: bodyTop + 28, width: 1, height: bodyBottom - bodyTop - 40),
        C.n(C.hairline, 0.05)
    )

    let highlightIndex = 8
    let highlightY = codeTop + CGFloat(highlightIndex) * lineHeight - 3
    d.fillRound(
        CGRect(x: rect.minX + 58, y: highlightY, width: rect.width - 72, height: 22),
        4,
        C.n(C.hairline, 0.035)
    )

    let codeFont = mono(13)
    for (index, line) in editorCode.enumerated() {
        let y = codeTop + CGFloat(index) * lineHeight
        _ = d.text(
            "\(index + 1)",
            x: gutterRight,
            top: y + 1,
            font: mono(9.5),
            color: C.n(C.tertiary, 0.65),
            align: .right
        )
        var x = codeX
        for token in line {
            x = d.text(
                token.text,
                x: x,
                top: y,
                font: codeFont,
                color: C.n(token.color)
            ) + x
        }
    }

    let caretX = rect.minX + 68 + 4
    d.fillRound(
        CGRect(x: caretX, y: highlightY + 4, width: 1.5, height: 15),
        0.75,
        C.n(C.cyan, 0.85)
    )

    d.fill(CGRect(x: rect.minX, y: bodyBottom, width: rect.width, height: statusHeight), C.n(0x0A0E14))
    d.fill(CGRect(x: rect.minX, y: bodyBottom, width: rect.width, height: 1), C.n(C.hairline, 0.06))
    _ = d.text("main*", x: rect.minX + 16, top: bodyBottom + 7, font: mono(9.5, .medium), color: C.n(C.indigo, 0.95))
    _ = d.text("Swift", x: rect.minX + 58, top: bodyBottom + 7, font: mono(9.5), color: C.n(C.tertiary))
    _ = d.text("UTF-8", x: rect.minX + 126, top: bodyBottom + 7, font: mono(9.5), color: C.n(C.tertiary))
    d.fillCircle(CGPoint(x: rect.maxX - 122, y: bodyBottom + 12), 3, C.n(C.green, 0.9))
    _ = d.text(
        "SightHook · watching",
        x: rect.maxX - 16,
        top: bodyBottom + 7,
        font: mono(9.5, .medium),
        color: C.n(C.green, 0.9),
        align: .right
    )

    _ = time
    windowBorder(d, rect: rect, radius: radius)
}

// MARK: - Overlay chrome

func drawHUDPill(_ d: Drawer, centerX: CGFloat, top: CGFloat, alpha: CGFloat) {
    d.withAlpha(alpha) {
        let parts: [(String, NSColor, NSFont)] = [
            ("Window-Locked", C.n(0xEDF4FA, 0.96), sf(12.5, .semibold)),
            (" · ", C.n(C.tertiary, 0.9), sf(12.5)),
            ("Drag to select region", C.n(C.secondary, 0.95), sf(12.5)),
            (" · ", C.n(C.tertiary, 0.9), sf(12.5)),
            ("Tab to switch", C.n(C.secondary, 0.95), sf(12.5)),
            (" · ", C.n(C.tertiary, 0.9), sf(12.5)),
            ("Esc to cancel", C.n(C.secondary, 0.95), sf(12.5))
        ]
        let contentWidth = parts.reduce(CGFloat(0)) { partial, part in
            partial + d.measure(part.0, font: part.2).width
        }
        let width = contentWidth + 50
        let rect = CGRect(x: centerX - width / 2, y: top, width: width, height: 36)
        d.shadow(
            blur: 24,
            dy: 10,
            shadowColor: NSColor.black.withAlphaComponent(0.5)
        ) {
            d.fillRound(rect, 18, C.n(0x0A0F15, 0.95))
        }
        d.strokeRound(rect, 18, C.n(C.cyan, 0.24), 1)
        d.radialGlow(center: CGPoint(x: rect.minX + 18, y: rect.midY), radius: 14, color: C.n(C.cyan), opacity: 0.35)
        d.fillCircle(CGPoint(x: rect.minX + 18, y: rect.midY), 3.4, C.n(C.cyan))
        var x = rect.minX + 32
        for part in parts {
            x = d.text(part.0, x: x, top: rect.midY - 8.2, font: part.2, color: part.1) + x
        }
    }
}

func drawKeycaps(_ d: Drawer, center: CGPoint, scale: CGFloat, alpha: CGFloat) {
    let caps = ["⇧", "⌘", "O"]
    let capSize: CGFloat = 38
    let gap: CGFloat = 7
    let totalWidth = CGFloat(caps.count) * capSize + CGFloat(caps.count - 1) * gap + 16
    let container = CGRect(
        x: center.x - totalWidth / 2,
        y: center.y - 26,
        width: totalWidth,
        height: 52
    )

    let userCenter = d.userPoint(center)
    d.ctx.saveGState()
    d.ctx.translateBy(x: userCenter.x, y: userCenter.y)
    d.ctx.scaleBy(x: scale, y: scale)
    d.ctx.translateBy(x: -userCenter.x, y: -userCenter.y)

    d.withAlpha(alpha) {
        d.shadow(
            blur: 24,
            dy: 12,
            shadowColor: NSColor.black.withAlphaComponent(0.5)
        ) {
            d.fillRound(container, 14, C.n(0x0A0F15, 0.94))
        }
        d.strokeRound(container, 14, C.n(C.hairline, 0.09), 1)
        var x = container.minX + 8
        for (index, cap) in caps.enumerated() {
            let rect = CGRect(x: x, y: container.minY + 7, width: capSize, height: capSize)
            d.fillRound(rect.offsetBy(dx: 0, dy: 2), 9, C.n(0x05070A, 0.9))
            d.fillRound(rect, 9, C.n(0x1B2430))
            d.fillRoundGradient(
                rect,
                radius: 9,
                colors: [C.n(C.hairline, 0.07), C.n(C.hairline, 0)],
                start: CGPoint(x: rect.minX, y: rect.minY),
                end: CGPoint(x: rect.minX, y: rect.maxY)
            )
            d.strokeRound(rect, 9, C.n(C.hairline, 0.14), 1)
            let font = index == 2 ? sf(16, .semibold) : sf(17, .medium)
            _ = d.textIn(cap, rect: rect, font: font, color: C.n(0xF6FAFF, 0.95), align: .center)
            x += capSize + gap
        }
    }
    d.ctx.restoreGState()
}

func drawReticle(
    _ d: Drawer,
    rect: CGRect,
    progress: CGFloat,
    label: String,
    pulse: CGFloat
) {
    guard progress > 0.001 else { return }
    let inset = (1 - progress) * 12
    let outline = rect.insetBy(dx: -inset, dy: -inset)
    let arm: CGFloat = 22

    d.withAlpha(min(1, progress * 1.2)) {
        let corners: [[CGPoint]] = [
            [
                CGPoint(x: outline.minX, y: outline.minY + arm),
                CGPoint(x: outline.minX, y: outline.minY),
                CGPoint(x: outline.minX + arm, y: outline.minY)
            ],
            [
                CGPoint(x: outline.maxX - arm, y: outline.minY),
                CGPoint(x: outline.maxX, y: outline.minY),
                CGPoint(x: outline.maxX, y: outline.minY + arm)
            ],
            [
                CGPoint(x: outline.maxX, y: outline.maxY - arm),
                CGPoint(x: outline.maxX, y: outline.maxY),
                CGPoint(x: outline.maxX - arm, y: outline.maxY)
            ],
            [
                CGPoint(x: outline.minX + arm, y: outline.maxY),
                CGPoint(x: outline.minX, y: outline.maxY),
                CGPoint(x: outline.minX, y: outline.maxY - arm)
            ]
        ]
        for corner in corners {
            d.polyline(corner, C.n(C.cyan, 0.08), 12)
            d.polyline(corner, C.n(C.cyan, 0.18), 5)
            d.polyline(corner, C.n(C.cyan, 0.92), 2.2)
        }
    }

    guard progress > 0.55 else { return }
    let labelFont = mono(10, .medium)
    let labelWidth = d.measure(label, font: labelFont).width + 40
    let badge = CGRect(x: outline.minX, y: outline.minY - 32, width: labelWidth, height: 24)
    d.withAlpha(min(1, (progress - 0.55) / 0.45)) {
        d.shadow(
            blur: 16,
            dy: 7,
            shadowColor: NSColor.black.withAlphaComponent(0.5)
        ) {
            d.fillRound(badge, 8, C.n(0x0A0F15, 0.96))
        }
        d.strokeRound(badge, 8, C.n(C.cyan, 0.28), 1)
        d.radialGlow(center: CGPoint(x: badge.minX + 13, y: badge.midY), radius: 10, color: C.n(C.cyan), opacity: 0.4)
        d.fillCircle(CGPoint(x: badge.minX + 13, y: badge.midY), 3, C.n(C.cyan, 0.95))
        _ = d.text(
            label,
            x: badge.minX + 24,
            top: badge.midY - 6.4,
            font: labelFont,
            color: C.n(0xE6F0F7, 0.9)
        )
    }
    _ = pulse
}

func drawSelectionBorder(_ d: Drawer, rect: CGRect, alpha: CGFloat) {
    guard rect.width > 4, rect.height > 4, alpha > 0.001 else { return }
    d.withAlpha(alpha) {
        d.strokeRound(rect, 4, C.n(0x000000, 0.35), 3)
        d.strokeRound(rect, 4, C.n(C.cyan, 0.95), 1.5)
        let handles: [CGPoint] = [
            CGPoint(x: rect.minX, y: rect.minY),
            CGPoint(x: rect.midX, y: rect.minY),
            CGPoint(x: rect.maxX, y: rect.minY),
            CGPoint(x: rect.maxX, y: rect.midY),
            CGPoint(x: rect.maxX, y: rect.maxY),
            CGPoint(x: rect.midX, y: rect.maxY),
            CGPoint(x: rect.minX, y: rect.maxY),
            CGPoint(x: rect.minX, y: rect.midY)
        ]
        for handle in handles {
            let box = CGRect(x: handle.x - 2.5, y: handle.y - 2.5, width: 5, height: 5)
            d.fillRound(box, 1.4, C.n(0xF7FBFF, 0.96))
            d.strokeRound(box, 1.4, C.n(0x000000, 0.35), 0.8)
        }
    }
}

func drawDimensionPill(_ d: Drawer, label: String, right: CGFloat, top: CGFloat, alpha: CGFloat) {
    let font = mono(11, .medium)
    let width = d.measure(label, font: font).width + 30
    let rect = CGRect(x: right - width, y: top, width: width, height: 24)
    d.withAlpha(alpha) {
        d.shadow(
            blur: 14,
            dy: 6,
            shadowColor: NSColor.black.withAlphaComponent(0.45)
        ) {
            d.fillRound(rect, 7, C.n(0x0A0F15, 0.96))
        }
        d.strokeRound(rect, 7, C.n(C.cyan, 0.3), 1)
        d.fillRound(CGRect(x: rect.minX + 9, y: rect.minY + 9, width: 6, height: 6), 3, C.n(C.cyan))
        _ = d.textIn(
            label,
            rect: CGRect(x: rect.minX + 21, y: rect.minY, width: width - 27, height: 24),
            font: font,
            color: C.n(0xEAF3F8, 0.94)
        )
    }
}

func drawLoupe(
    _ d: Drawer,
    snapshot: CGImage,
    center: CGPoint,
    radius: CGFloat,
    focus: CGPoint,
    zoom: CGFloat,
    alpha: CGFloat
) {
    guard alpha > 0.001 else { return }
    d.withAlpha(alpha) {
        d.shadow(
            blur: 28,
            dy: 14,
            shadowColor: NSColor.black.withAlphaComponent(0.55)
        ) {
            d.fillCircle(center, radius, C.n(0x070A0E))
        }

        let userCenter = d.userPoint(center)
        let userFocus = d.userPoint(focus)
        let clipRect = CGRect(
            x: userCenter.x - radius,
            y: userCenter.y - radius,
            width: radius * 2,
            height: radius * 2
        )

        d.ctx.saveGState()
        d.ctx.addEllipse(in: clipRect)
        d.ctx.clip()
        d.ctx.translateBy(x: userCenter.x, y: userCenter.y)
        d.ctx.scaleBy(x: zoom, y: zoom)
        d.ctx.translateBy(x: -userFocus.x, y: -userFocus.y)
        d.ctx.draw(snapshot, in: CGRect(x: 0, y: 0, width: d.width, height: d.height))
        d.ctx.restoreGState()

        d.ring(center, radius - 1, C.n(C.hairline, 0.16), 1)
        d.ring(center, radius, C.n(C.cyan, 0.9), 2.6)
        d.ring(center, radius + 4, C.n(C.cyan, 0.12), 7)

        let gap: CGFloat = 6
        let reach = radius * 0.62
        d.line(
            CGPoint(x: center.x - reach, y: center.y),
            CGPoint(x: center.x - gap, y: center.y),
            C.n(C.hairline, 0.75),
            1
        )
        d.line(
            CGPoint(x: center.x + gap, y: center.y),
            CGPoint(x: center.x + reach, y: center.y),
            C.n(C.hairline, 0.75),
            1
        )
        d.line(
            CGPoint(x: center.x, y: center.y - reach),
            CGPoint(x: center.x, y: center.y - gap),
            C.n(C.hairline, 0.75),
            1
        )
        d.line(
            CGPoint(x: center.x, y: center.y + gap),
            CGPoint(x: center.x, y: center.y + reach),
            C.n(C.hairline, 0.75),
            1
        )
        d.fillCircle(center, 2.4, C.n(C.cyan))
        d.ring(center, 4.5, C.n(C.hairline, 0.5), 1)

        let chipFont = mono(10, .semibold)
        let chipWidth = d.measure("4×", font: chipFont).width + 18
        let chip = CGRect(
            x: center.x + radius * 0.25,
            y: center.y + radius - 9,
            width: chipWidth,
            height: 20
        )
        d.fillRound(chip, 6, C.n(0x0A0F15, 0.96))
        d.strokeRound(chip, 6, C.n(C.cyan, 0.3), 1)
        _ = d.textIn(
            "4×",
            rect: chip,
            font: chipFont,
            color: C.n(C.cyan, 0.95),
            align: .center
        )
    }
}

func drawCrosshairCursor(_ d: Drawer, at point: CGPoint, color: NSColor = C.n(0xFFFFFF, 0.95)) {
    let reach: CGFloat = 17
    let gap: CGFloat = 4
    let segments: [(CGPoint, CGPoint)] = [
        (CGPoint(x: point.x - reach, y: point.y), CGPoint(x: point.x - gap, y: point.y)),
        (CGPoint(x: point.x + gap, y: point.y), CGPoint(x: point.x + reach, y: point.y)),
        (CGPoint(x: point.x, y: point.y - reach), CGPoint(x: point.x, y: point.y - gap)),
        (CGPoint(x: point.x, y: point.y + gap), CGPoint(x: point.x, y: point.y + reach))
    ]
    for (start, end) in segments {
        d.line(start, end, C.n(0x000000, 0.55), 3.4)
    }
    for (start, end) in segments {
        d.line(start, end, color, 1.4)
    }
    d.fillCircle(point, 4.2, C.n(0x000000, 0.35))
    d.ring(point, 3.4, color, 1.3)
    d.fillCircle(point, 1.5, C.n(C.cyan))
}

func drawWatcherCallout(
    _ d: Drawer,
    centerX: CGFloat,
    top: CGFloat,
    time: Double,
    alpha: CGFloat
) {
    let message = "Terminal covered behind editor — ScreenCaptureKit keeps watching in background"
    let badge = "Pixel-Diff · Idle CPU ~0%"
    let messageFont = sf(12.5, .medium)
    let badgeFont = mono(10, .medium)
    let messageWidth = d.measure(message, font: messageFont).width
    let badgeWidth = d.measure(badge, font: badgeFont).width + 30
    let width = messageWidth + badgeWidth + 66
    let rect = CGRect(x: centerX - width / 2, y: top, width: width, height: 40)
    let pulse = CGFloat(0.5 + 0.5 * sin(time * 3.1))

    d.withAlpha(alpha) {
        d.shadow(
            blur: 26,
            dy: 12,
            shadowColor: NSColor.black.withAlphaComponent(0.5)
        ) {
            d.fillRound(rect, 12, C.n(0x0A0F15, 0.95))
        }
        d.strokeRound(rect, 12, C.n(C.cyan, 0.18), 1)
        d.radialGlow(
            center: CGPoint(x: rect.minX + 19, y: rect.midY),
            radius: 15,
            color: C.n(C.cyan),
            opacity: 0.22 + 0.24 * pulse
        )
        d.fillCircle(CGPoint(x: rect.minX + 19, y: rect.midY), 3.2, C.n(C.cyan, 0.85))
        _ = d.text(
            message,
            x: rect.minX + 32,
            top: rect.midY - 8.4,
            font: messageFont,
            color: C.n(0xDFE9F2, 0.9)
        )
        let badgeRect = CGRect(
            x: rect.maxX - 14 - badgeWidth,
            y: rect.minY + 8,
            width: badgeWidth,
            height: 24
        )
        d.fillRound(badgeRect, 7, C.n(C.cyan, 0.1))
        d.strokeRound(badgeRect, 7, C.n(C.cyan, 0.24), 1)
        d.fillCircle(
            CGPoint(x: badgeRect.minX + 10, y: badgeRect.midY),
            2.4,
            C.n(C.cyan, 0.7 + 0.3 * pulse)
        )
        _ = d.textIn(
            badge,
            rect: CGRect(x: badgeRect.minX + 17, y: badgeRect.minY, width: badgeWidth - 22, height: badgeRect.height),
            font: badgeFont,
            color: C.n(C.cyan, 0.95)
        )
    }
}

// MARK: - Notification and actions

func drawNotification(_ d: Drawer, rect: CGRect) {
    let radius: CGFloat = 18
    d.shadow(
        blur: 34,
        dy: 16,
        shadowColor: NSColor.black.withAlphaComponent(0.55)
    ) {
        d.fillRound(rect, radius, C.n(0x1B232D, 0.97))
    }
    d.fillRoundGradient(
        rect,
        radius: radius,
        colors: [C.n(C.hairline, 0.05), C.n(C.hairline, 0)],
        start: CGPoint(x: rect.minX, y: rect.minY),
        end: CGPoint(x: rect.minX, y: rect.maxY)
    )

    let iconRect = CGRect(x: rect.minX + 16, y: rect.minY + 16, width: 40, height: 40)
    d.drawImage(logoImage, in: iconRect, cornerRadius: 10)

    _ = d.text(
        "SightHook",
        x: rect.minX + 66,
        top: rect.minY + 16,
        font: sf(12.5, .semibold),
        color: C.n(0xF1F7FB, 0.96)
    )
    _ = d.text(
        "now",
        x: rect.maxX - 16,
        top: rect.minY + 17,
        font: sf(10.5),
        color: C.n(C.tertiary)
    )
    _ = d.text(
        "Terminal Build",
        x: rect.minX + 66,
        top: rect.minY + 35,
        font: sf(13.5, .semibold),
        color: C.n(0xF1F7FB, 0.96),
        maxWidth: rect.width - 90
    )

    var x = d.text(
        "BUILD SUCCEEDED",
        x: rect.minX + 66,
        top: rect.minY + 56,
        font: mono(11.5, .semibold),
        color: C.n(C.green)
    ) + rect.minX + 66
    x = d.text(
        " in 12.4s",
        x: x,
        top: rect.minY + 56,
        font: mono(11.5),
        color: C.n(C.secondary)
    )
    _ = x

    let buttonRect = CGRect(x: rect.maxX - 16 - 104, y: rect.maxY - 16 - 26, width: 104, height: 26)
    d.fillRound(buttonRect, 8, C.n(C.hairline, 0.06))
    d.strokeRound(buttonRect, 8, C.n(C.hairline, 0.12), 1)
    _ = d.textIn(
        "Snooze 15m",
        rect: buttonRect,
        font: sf(10.5, .medium),
        color: C.n(0xE6EEF6, 0.9),
        align: .center
    )
    d.strokeRound(rect.insetBy(dx: 0.5, dy: 0.5), radius - 0.5, C.n(C.hairline, 0.12), 1)
}

func drawActionResultCard(_ d: Drawer, rect: CGRect) {
    let radius: CGFloat = 14
    drawCardBackground(d, rect: rect, radius: radius, fill: C.n(C.card, 0.97), border: C.n(C.hairline, 0.09), shadowBlur: 30)

    _ = d.text(
        "Action Result",
        x: rect.minX + 16,
        top: rect.minY + 13,
        font: sf(12.5, .semibold),
        color: C.n(0xEDF4FA, 0.94)
    )
    let pillW = drawPill(
        d,
        text: "3/3 delivered",
        x: rect.maxX - 16 - 88,
        y: rect.minY + 11,
        height: 20,
        font: mono(9, .medium),
        textColor: C.n(C.green, 0.95),
        fill: C.n(C.green, 0.12),
        border: C.n(C.green, 0.25)
    )
    _ = pillW
    d.fill(CGRect(x: rect.minX + 14, y: rect.minY + 39, width: rect.width - 28, height: 1), C.n(C.hairline, 0.06))

    let rows: [(String, String, UInt32)] = [
        ("macOS Notification", "Delivered", C.green),
        ("Shell Hook", "exit 0  ·  say \"Build done\"", C.green),
        ("Discord Webhook", "HTTP 204 OK", C.green)
    ]
    let rowFont = sf(11.5, .medium)
    let valueFont = mono(10.5, .medium)
    for (index, row) in rows.enumerated() {
        let y = rect.minY + 52 + CGFloat(index) * 29
        drawCheck(d, center: CGPoint(x: rect.minX + 25, y: y + 7), radius: 7, color: C.n(row.2))
        _ = d.text(
            row.0,
            x: rect.minX + 40,
            top: y - 1.5,
            font: rowFont,
            color: C.n(0xDCE7F1, 0.9)
        )
        let labelWidth = d.measure(row.0, font: rowFont).width
        _ = d.text(
            "·",
            x: rect.minX + 50 + labelWidth,
            top: y - 1.5,
            font: sf(11.5),
            color: C.n(C.tertiary, 0.8)
        )
        _ = d.text(
            row.1,
            x: rect.minX + 62 + labelWidth,
            top: y - 0.5,
            font: valueFont,
            color: C.n(row.2, 0.95),
            maxWidth: rect.width - (74 + labelWidth)
        )
    }

    d.fill(CGRect(x: rect.minX + 14, y: rect.maxY - 28, width: rect.width - 28, height: 1), C.n(C.hairline, 0.06))
    _ = d.text(
        "09:41:08  ·  completed in 1.2s",
        x: rect.minX + 16,
        top: rect.maxY - 20,
        font: mono(9),
        color: C.n(C.tertiary)
    )
    _ = d.text(
        "Run again",
        x: rect.maxX - 16,
        top: rect.maxY - 20,
        font: sf(9.5, .medium),
        color: C.n(C.cyan, 0.9),
        align: .right
    )
}

// MARK: - Menu bar popover

enum MiniPreviewStyle {
    case terminalOK
    case queue
    case snoozed
}

func drawMiniPreview(_ d: Drawer, rect: CGRect, style: MiniPreviewStyle) {
    d.fillRound(rect, 7, C.n(0x070A0E))
    d.strokeRound(rect, 7, C.n(C.hairline, 0.08), 1)
    d.clipRound(rect, radius: 7) {
        for index in 0..<3 {
            d.fillCircle(
                CGPoint(x: rect.minX + 7 + CGFloat(index) * 5, y: rect.minY + 7),
                1.3,
                C.n(C.hairline, 0.18)
            )
        }
        switch style {
        case .terminalOK:
            _ = d.text("$ make build", x: rect.minX + 7, top: rect.minY + 15, font: mono(5.5), color: C.n(0x7F8C9C), maxWidth: rect.width - 12)
            _ = d.text("BUILD SUCCEEDED", x: rect.minX + 7, top: rect.minY + 26, font: mono(5.5, .semibold), color: C.n(C.green), maxWidth: rect.width - 12)
            _ = d.text("12.4s", x: rect.minX + 7, top: rect.minY + 37, font: mono(5.5), color: C.n(C.tertiary))
        case .queue:
            _ = d.text("deploy --status", x: rect.minX + 7, top: rect.minY + 15, font: mono(5.5), color: C.n(0x7F8C9C), maxWidth: rect.width - 12)
            _ = d.text("Queue position: 4", x: rect.minX + 7, top: rect.minY + 26, font: mono(5.5, .semibold), color: C.n(C.cyan), maxWidth: rect.width - 12)
            _ = d.text("running", x: rect.minX + 7, top: rect.minY + 37, font: mono(5.5), color: C.n(C.tertiary))
        case .snoozed:
            d.fill(rect, C.n(0x000000, 0.42))
            _ = d.text("PAUSED", x: rect.midX, top: rect.minY + 18, font: mono(6, .semibold), color: C.n(C.amber, 0.9), align: .center)
            _ = d.text("14m left", x: rect.midX, top: rect.minY + 29, font: mono(5.5), color: C.n(C.tertiary), align: .center)
        }
    }
}

func drawPopoverRow(
    _ d: Drawer,
    rect: CGRect,
    name: String,
    status: String,
    statusColor: UInt32,
    snippet: String,
    snippetColor: UInt32,
    preview: MiniPreviewStyle
) {
    d.fillRound(rect, 10, C.n(C.hairline, 0.035))
    d.strokeRound(rect, 10, C.n(C.hairline, 0.05), 1)

    let dotCenter = CGPoint(x: rect.minX + 16, y: rect.minY + 18)
    d.radialGlow(center: dotCenter, radius: 13, color: C.n(statusColor), opacity: 0.35)
    d.fillCircle(dotCenter, 3.4, C.n(statusColor))

    let nameFont = sf(11.5, .semibold)
    _ = d.text(
        name,
        x: rect.minX + 28,
        top: rect.minY + 10,
        font: nameFont,
        color: C.n(0xEDF4FA, 0.94),
        maxWidth: rect.width - 150
    )

    let statusFont = mono(8.5, .medium)
    let statusWidth = d.measure(status, font: statusFont).width + 16
    let statusRect = CGRect(
        x: rect.maxX - 12 - statusWidth,
        y: rect.minY + 9,
        width: statusWidth,
        height: 17
    )
    d.fillRound(statusRect, 5, C.n(statusColor, 0.12))
    d.strokeRound(statusRect, 5, C.n(statusColor, 0.24), 1)
    _ = d.textIn(
        status,
        rect: statusRect,
        font: statusFont,
        color: C.n(statusColor, 0.95),
        align: .center
    )

    _ = d.text(
        snippet,
        x: rect.minX + 28,
        top: rect.minY + 34,
        font: mono(9),
        color: C.n(snippetColor, 0.9),
        maxWidth: rect.width - 130
    )

    let previewRect = CGRect(
        x: rect.maxX - 12 - 88,
        y: rect.minY + 24,
        width: 88,
        height: 50
    )
    drawMiniPreview(d, rect: previewRect, style: preview)
}

func drawMenuBarPopover(_ d: Drawer, rect: CGRect, pointerX: CGFloat) {
    let radius: CGFloat = 14
    d.shadow(
        blur: 40,
        dy: 18,
        shadowColor: NSColor.black.withAlphaComponent(0.6)
    ) {
        d.fillRound(rect, radius, C.n(C.panel2, 0.98))
    }
    d.fillRoundGradient(
        rect,
        radius: radius,
        colors: [C.n(C.hairline, 0.04), C.n(C.hairline, 0)],
        start: CGPoint(x: rect.minX, y: rect.minY),
        end: CGPoint(x: rect.minX, y: rect.minY + 90)
    )
    d.fillPolygon(
        [
            CGPoint(x: pointerX - 8, y: rect.minY + 1),
            CGPoint(x: pointerX + 8, y: rect.minY + 1),
            CGPoint(x: pointerX, y: rect.minY - 8)
        ],
        C.n(C.panel2, 0.99)
    )

    d.drawImage(
        logoImage,
        in: CGRect(x: rect.minX + 16, y: rect.minY + 14, width: 26, height: 26),
        cornerRadius: 7
    )
    _ = d.text(
        "SightHook",
        x: rect.minX + 50,
        top: rect.minY + 14,
        font: sf(14, .semibold),
        color: C.n(0xF2F8FC, 0.96)
    )
    _ = d.text(
        "3 watchers · on-device OCR",
        x: rect.minX + 50,
        top: rect.minY + 33,
        font: sf(9.5),
        color: C.n(C.tertiary)
    )
    d.fillCircle(CGPoint(x: rect.maxX - 54, y: rect.minY + 24), 3, C.n(C.green, 0.9))
    _ = d.text(
        "Live",
        x: rect.maxX - 16,
        top: rect.minY + 18,
        font: mono(9, .medium),
        color: C.n(C.green, 0.9),
        align: .right
    )
    d.fill(
        CGRect(x: rect.minX + 14, y: rect.minY + 54, width: rect.width - 28, height: 1),
        C.n(C.hairline, 0.07)
    )

    let rows: [(String, String, UInt32, String, UInt32, MiniPreviewStyle)] = [
        ("Terminal Build", "Watching", C.green, "BUILD SUCCEEDED", C.green, .terminalOK),
        ("Deploy Queue", "Watching", C.cyan, "Queue position: 4", C.cyan, .queue),
        ("Staging Logs", "14m left", C.amber, "Snoozed · no pixel diff", C.tertiary, .snoozed)
    ]
    var y = rect.minY + 66
    for row in rows {
        let rowRect = CGRect(x: rect.minX + 12, y: y, width: rect.width - 24, height: 86)
        drawPopoverRow(
            d,
            rect: rowRect,
            name: row.0,
            status: row.1,
            statusColor: row.2,
            snippet: row.3,
            snippetColor: row.4,
            preview: row.5
        )
        y += 94
    }

    let footerTop = rect.maxY - 44
    d.fill(
        CGRect(x: rect.minX + 14, y: footerTop, width: rect.width - 28, height: 1),
        C.n(C.hairline, 0.07)
    )
    let buttons: [(String, NSColor, NSFont)] = [
        ("+ New", C.n(C.cyan, 0.95), sf(10, .semibold)),
        ("Pause All", C.n(C.secondary, 0.9), sf(10, .medium)),
        ("Inspector", C.n(C.secondary, 0.9), sf(10, .medium)),
        ("Quit", C.n(C.red, 0.9), sf(10, .medium))
    ]
    let slot = (rect.width - 24) / 4
    for (index, button) in buttons.enumerated() {
        let centerX = rect.minX + 12 + slot * (CGFloat(index) + 0.5)
        _ = d.text(
            button.0,
            x: centerX,
            top: footerTop + 14,
            font: button.2,
            color: button.1,
            align: .center
        )
    }

    d.strokeRound(rect.insetBy(dx: 0.5, dy: 0.5), radius - 0.5, C.n(C.hairline, 0.1), 1)
}

// MARK: - Inspector

func drawTogglePill(_ d: Drawer, label: String, x: CGFloat, y: CGFloat, on: Bool) -> CGFloat {
    let height: CGFloat = 22
    let font = sf(9.5, .medium)
    let width = d.measure(label, font: font).width + (on ? 36 : 22)
    let rect = CGRect(x: x, y: y, width: width, height: height)
    d.fillRound(rect, 6, on ? C.n(C.cyan, 0.14) : C.n(C.hairline, 0.04))
    d.strokeRound(rect, 6, on ? C.n(C.cyan, 0.35) : C.n(C.hairline, 0.08), 1)
    if on {
        d.fillCircle(CGPoint(x: rect.minX + 11, y: rect.midY), 3, C.n(C.cyan))
        _ = d.text(
            label,
            x: rect.minX + 20,
            top: rect.midY - 5.4,
            font: font,
            color: C.n(C.cyan, 0.95)
        )
    } else {
        _ = d.textIn(label, rect: rect, font: font, color: C.n(C.secondary), align: .center)
    }
    return width
}

func drawOCRBox(_ d: Drawer, rect: CGRect, label: String) {
    d.fillRound(rect, 2, C.n(C.cyan, 0.09))
    d.strokeRound(rect, 2, C.n(C.cyan, 0.65), 1)
    let tick: CGFloat = 4
    let corners: [CGPoint] = [
        CGPoint(x: rect.minX, y: rect.minY),
        CGPoint(x: rect.maxX, y: rect.minY),
        CGPoint(x: rect.maxX, y: rect.maxY),
        CGPoint(x: rect.minX, y: rect.maxY)
    ]
    for corner in corners {
        let dx: CGFloat = corner.x == rect.minX ? tick : -tick
        let dy: CGFloat = corner.y == rect.minY ? tick : -tick
        d.line(corner, CGPoint(x: corner.x + dx, y: corner.y), C.n(C.cyan, 0.95), 1.1)
        d.line(corner, CGPoint(x: corner.x, y: corner.y + dy), C.n(C.cyan, 0.95), 1.1)
    }
    if !label.isEmpty {
        let font = mono(7, .medium)
        let width = d.measure(label, font: font).width + 12
        let chip = CGRect(x: rect.minX, y: rect.maxY + 3, width: width, height: 11)
        d.fillRound(chip, 3, C.n(C.cyan, 0.14))
        _ = d.textIn(label, rect: chip, font: font, color: C.n(C.cyan, 0.95), align: .center)
    }
}

func drawCaptureMap(_ d: Drawer, rect: CGRect) {
    d.fillRound(rect, 8, C.n(C.hairline, 0.025))
    d.strokeRound(rect, 8, C.n(C.hairline, 0.05), 1)
    _ = d.text("WINDOW LOCK", x: rect.minX + 10, top: rect.minY + 8, font: mono(7, .medium), color: C.n(C.tertiary), tracking: 1.1)
    _ = d.text("Terminal", x: rect.maxX - 10, top: rect.minY + 8, font: mono(6.5), color: C.n(C.tertiary, 0.85), align: .right)

    let windowRect = CGRect(x: rect.minX + 10, y: rect.minY + 24, width: rect.width - 20, height: rect.height - 34)
    d.fillRound(windowRect, 5, C.n(0x0B1016))
    d.strokeRound(windowRect, 5, C.n(C.hairline, 0.08), 1)
    d.clipRound(windowRect, radius: 5) {
        d.fill(CGRect(x: windowRect.minX, y: windowRect.minY, width: windowRect.width, height: 13), C.n(0x141B24))
        for index in 0..<3 {
            d.fillCircle(
                CGPoint(x: windowRect.minX + 8 + CGFloat(index) * 5, y: windowRect.minY + 6.5),
                1.2,
                C.n(C.hairline, 0.22)
            )
        }
        d.fillRound(CGRect(x: windowRect.minX + 12, y: windowRect.minY + 19, width: windowRect.width * 0.46, height: 1.6), 0.8, C.n(C.hairline, 0.1))
        d.fillRound(CGRect(x: windowRect.minX + 12, y: windowRect.minY + 24, width: windowRect.width * 0.32, height: 1.6), 0.8, C.n(C.hairline, 0.07))

        let crop = CGRect(
            x: windowRect.minX + 18,
            y: windowRect.minY + 32,
            width: windowRect.width - 36,
            height: 24
        )
        d.radialGlow(center: CGPoint(x: crop.midX, y: crop.midY), radius: 26, color: C.n(C.cyan), opacity: 0.18)
        d.fillRound(crop, 3, C.n(C.cyan, 0.13))
        d.strokeRound(crop, 3, C.n(C.cyan, 0.85), 1)
        d.fillRound(
            CGRect(x: crop.minX + 5, y: crop.midY - 1, width: crop.width * 0.6, height: 1.6),
            0.8,
            C.n(C.hairline, 0.2)
        )
    }
    d.strokeRound(windowRect, 5, C.n(C.hairline, 0.08), 1)
}

func drawCaptureStats(_ d: Drawer, rect: CGRect) {
    d.fillRound(rect, 8, C.n(C.hairline, 0.025))
    d.strokeRound(rect, 8, C.n(C.hairline, 0.05), 1)
    _ = d.text("CAPTURE", x: rect.minX + 10, top: rect.minY + 8, font: mono(7, .medium), color: C.n(C.tertiary), tracking: 1.1)
    let rows: [(String, String, UInt32)] = [
        ("Region", "384 × 56 pt", C.secondary),
        ("Interval", "2.0s", C.secondary),
        ("OCR", "12 ms · Vision", C.green)
    ]
    for (index, row) in rows.enumerated() {
        let y = rect.minY + 27 + CGFloat(index) * 25
        _ = d.text(row.0, x: rect.minX + 10, top: y, font: mono(7), color: C.n(C.tertiary))
        _ = d.text(row.1, x: rect.maxX - 10, top: y - 0.5, font: mono(7.5, .medium), color: C.n(row.2, 0.9), align: .right)
        if index < rows.count - 1 {
            d.fill(CGRect(x: rect.minX + 10, y: y + 17, width: rect.width - 20, height: 1), C.n(C.hairline, 0.04))
        }
    }
}

func drawInspectorPreview(_ d: Drawer, rect: CGRect) {
    d.fillRound(rect, 10, C.n(0x080C11))
    d.strokeRound(rect, 10, C.n(C.hairline, 0.06), 1)
    d.clipRound(rect, radius: 10) {
        d.fill(CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: 28), C.n(0x121820))
        drawTrafficLights(d, origin: CGPoint(x: rect.minX + 16, y: rect.minY + 14), radius: 3.5)
        _ = d.text("Terminal — build — zsh", x: rect.minX + 48, top: rect.minY + 9, font: mono(7.5, .medium), color: C.n(C.tertiary))

        let chipFont = mono(7.5, .medium)
        let chipWidth = d.measure("4× crop", font: chipFont).width + 14
        let chip = CGRect(x: rect.maxX - 12 - chipWidth, y: rect.minY + 7, width: chipWidth, height: 15)
        d.fillRound(chip, 4, C.n(C.cyan, 0.1))
        d.strokeRound(chip, 4, C.n(C.cyan, 0.24), 1)
        _ = d.textIn("4× crop", rect: chip, font: chipFont, color: C.n(C.cyan, 0.9), align: .center)

        let x = rect.minX + 26
        let promptY = rect.minY + 64
        let promptFont = mono(11.5)
        _ = d.text("❯", x: x, top: promptY, font: mono(11.5, .semibold), color: C.n(C.cyan, 0.9))
        _ = d.text("./Scripts/build.sh", x: x + 17, top: promptY, font: promptFont, color: C.n(0xD8E4F0))

        _ = d.text("→", x: x, top: promptY + 26, font: mono(9.5, .medium), color: C.n(C.indigo, 0.9))
        _ = d.text("Resolving 42 packages", x: x + 16, top: promptY + 26, font: mono(9.5), color: C.n(C.tertiary))

        let compileY = promptY + 50
        let compileText = "Compiling SightHookCore [88/88]..."
        let compileFont = mono(15)
        _ = d.text(compileText, x: x, top: compileY, font: compileFont, color: C.n(0xD8E4F0, 0.92))
        let compileWidth = d.measure(compileText, font: compileFont).width

        let barY = compileY + 30
        let barWidth: CGFloat = 340
        d.fillRound(CGRect(x: x, y: barY, width: barWidth, height: 6), 3, C.n(C.hairline, 0.07))
        d.fillRoundGradient(
            CGRect(x: x, y: barY, width: barWidth, height: 6),
            radius: 3,
            colors: [C.n(C.cyan), C.n(C.indigo)],
            start: CGPoint(x: x, y: barY),
            end: CGPoint(x: x + barWidth, y: barY)
        )
        _ = d.text("100%", x: x + barWidth + 11, top: barY - 4.5, font: mono(8), color: C.n(C.tertiary))

        let successY = barY + 34
        let successText = "** BUILD SUCCEEDED **"
        let successFont = mono(19, .semibold)
        _ = d.text(successText, x: x, top: successY, font: successFont, color: C.n(C.green))
        let successWidth = d.measure(successText, font: successFont).width
        _ = d.text("in 12.4s", x: x + successWidth + 10, top: successY + 6, font: mono(10), color: C.n(C.tertiary))

        _ = d.text("✓ linked", x: x, top: successY + 43, font: mono(9), color: C.n(C.green, 0.75))
        _ = d.text("✓ ocr complete", x: x + 78, top: successY + 43, font: mono(9), color: C.n(C.green, 0.75))
        _ = d.text("→ idle", x: x + 202, top: successY + 43, font: mono(9), color: C.n(C.tertiary))

        drawOCRBox(
            d,
            rect: CGRect(x: x - 7, y: compileY - 5, width: compileWidth + 14, height: 25),
            label: ""
        )
        drawOCRBox(
            d,
            rect: CGRect(x: x - 7, y: successY - 6, width: successWidth + 14, height: 33),
            label: ""
        )

        let bandY = rect.maxY - 150
        let mapRect = CGRect(x: rect.minX + 24, y: bandY, width: 224, height: 112)
        drawCaptureMap(d, rect: mapRect)
        let statsX = mapRect.maxX + 14
        let statsRect = CGRect(
            x: statsX,
            y: bandY,
            width: rect.maxX - 24 - statsX,
            height: 112
        )
        drawCaptureStats(d, rect: statsRect)

        d.fill(CGRect(x: rect.minX, y: rect.maxY - 1, width: rect.width, height: 1), C.n(C.hairline, 0.05))
        d.fillRound(CGRect(x: rect.minX + 10, y: rect.maxY - 26, width: rect.width - 20, height: 18), 5, C.n(C.hairline, 0.03))
        _ = d.text(
            "384 × 56 pt  ·  2,601 chars  ·  on-device Vision",
            x: rect.minX + 18,
            top: rect.maxY - 22,
            font: mono(7),
            color: C.n(C.tertiary)
        )
    }
}

func drawOCRTextCard(_ d: Drawer, rect: CGRect) {
    drawCardBackground(d, rect: rect, radius: 12, fill: C.n(C.card), border: C.n(C.hairline, 0.06))
    _ = d.text("OCR Text", x: rect.minX + 16, top: rect.minY + 13, font: sf(11.5, .semibold), color: C.n(0xEDF4FA, 0.94))
    _ = d.text("Diff", x: rect.maxX - 16, top: rect.minY + 14, font: mono(8.5), color: C.n(C.tertiary), align: .right)
    d.fill(CGRect(x: rect.minX + 14, y: rect.minY + 38, width: rect.width - 28, height: 1), C.n(C.hairline, 0.06))

    _ = d.text("DETECTED", x: rect.minX + 16, top: rect.minY + 48, font: mono(7.5, .medium), color: C.n(C.tertiary), tracking: 1.2)
    drawCheck(d, center: CGPoint(x: rect.minX + 23, y: rect.minY + 73), radius: 7, color: C.n(C.green))
    _ = d.text("BUILD SUCCEEDED", x: rect.minX + 38, top: rect.minY + 64, font: sf(15, .semibold), color: C.n(C.green))

    let minus = "− Compiling SightHookCore [88/88]"
    _ = d.text(minus, x: rect.minX + 16, top: rect.minY + 96, font: mono(9), color: C.n(C.red, 0.6))
    let plusRect = CGRect(x: rect.minX + 12, y: rect.minY + 112, width: rect.width - 24, height: 22)
    d.fillRound(plusRect, 5, C.n(C.green, 0.09))
    _ = d.text("+ BUILD SUCCEEDED", x: rect.minX + 16, top: rect.minY + 116, font: mono(9.5, .medium), color: C.n(C.green))

    _ = d.text(
        "98.7% confidence  ·  12 ms on-device",
        x: rect.minX + 16,
        top: rect.maxY - 28,
        font: mono(7.5),
        color: C.n(C.tertiary)
    )
}

func drawRuleBuilderCard(_ d: Drawer, rect: CGRect) {
    drawCardBackground(d, rect: rect, radius: 12, fill: C.n(C.card), border: C.n(C.hairline, 0.06))
    _ = d.text("Rule Builder", x: rect.minX + 16, top: rect.minY + 13, font: sf(11.5, .semibold), color: C.n(0xEDF4FA, 0.94))
    let pillW = drawPill(
        d,
        text: "Matches",
        x: rect.maxX - 16 - 66,
        y: rect.minY + 10,
        height: 18,
        font: mono(8.5, .semibold),
        textColor: C.n(C.green),
        fill: C.n(C.green, 0.12),
        border: C.n(C.green, 0.25)
    )
    _ = pillW
    d.fill(CGRect(x: rect.minX + 14, y: rect.minY + 38, width: rect.width - 28, height: 1), C.n(C.hairline, 0.06))

    _ = d.text("CONDITION", x: rect.minX + 16, top: rect.minY + 50, font: mono(7.5, .medium), color: C.n(C.tertiary), tracking: 1.2)
    let conditionRect = CGRect(x: rect.minX + 16, y: rect.minY + 64, width: rect.width - 32, height: 28)
    d.fillRound(conditionRect, 6, C.n(C.hairline, 0.035))
    d.strokeRound(conditionRect, 6, C.n(C.hairline, 0.05), 1)
    var conditionX = d.text("text contains ", x: conditionRect.minX + 10, top: conditionRect.minY + 8, font: mono(9), color: C.n(C.syntaxText)) + conditionRect.minX + 10
    conditionX = d.text("\"BUILD SUCCEEDED\"", x: conditionX, top: conditionRect.minY + 8, font: mono(9), color: C.n(C.green)) + conditionX
    _ = conditionX

    _ = d.text("WATCHER", x: rect.minX + 16, top: rect.minY + 108, font: mono(7.5, .medium), color: C.n(C.tertiary), tracking: 1.2)
    _ = d.text(
        "Terminal — Build Finished / Error",
        x: rect.minX + 16,
        top: rect.minY + 122,
        font: sf(11, .medium),
        color: C.n(0xDCE7F1, 0.9)
    )
    _ = d.text(
        "window-locked · 2s interval",
        x: rect.minX + 16,
        top: rect.minY + 140,
        font: mono(7.5),
        color: C.n(C.tertiary)
    )

    _ = d.text("ACTIONS", x: rect.minX + 16, top: rect.minY + 172, font: mono(7.5, .medium), color: C.n(C.tertiary), tracking: 1.2)
    let actions: [(String, UInt32)] = [("Notification", C.green), ("Shell Hook", C.cyan), ("Discord", C.indigo)]
    var chipX = rect.minX + 16
    for action in actions {
        let width = drawPill(
            d,
            text: action.0,
            x: chipX,
            y: rect.minY + 186,
            height: 22,
            font: sf(9, .medium),
            textColor: C.n(action.1, 0.95),
            fill: C.n(action.1, 0.1),
            border: C.n(action.1, 0.22),
            padding: 9
        )
        chipX += width + 6
    }

    d.fill(CGRect(x: rect.minX + 14, y: rect.maxY - 48, width: rect.width - 28, height: 1), C.n(C.hairline, 0.06))
    _ = d.text(
        "Last run 09:41:08",
        x: rect.minX + 16,
        top: rect.maxY - 34,
        font: mono(8),
        color: C.n(C.tertiary)
    )
    let testRect = CGRect(x: rect.maxX - 16 - 96, y: rect.maxY - 40, width: 96, height: 28)
    d.fillRound(testRect, 7, C.n(C.cyan, 0.14))
    d.strokeRound(testRect, 7, C.n(C.cyan, 0.38), 1)
    _ = d.textIn("Test Actions", rect: testRect, font: sf(9.5, .semibold), color: C.n(C.cyan, 0.98), align: .center)
}

func drawInspectorWindow(_ d: Drawer, rect: CGRect) {
    let radius: CGFloat = 16
    let titleHeight: CGFloat = 44
    let statusHeight: CGFloat = 26
    let sidebarWidth: CGFloat = 260

    windowBase(d, rect: rect, radius: radius, fill: C.n(C.panel), shadowBlur: 54)

    d.clipRound(rect, radius: radius) {
        d.fill(CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: titleHeight), C.n(C.panel2))
        d.fill(CGRect(x: rect.minX, y: rect.minY + titleHeight, width: sidebarWidth, height: rect.height - titleHeight - statusHeight), C.n(0x0A0E14))
        d.fill(CGRect(x: rect.minX + sidebarWidth, y: rect.minY + titleHeight, width: 1, height: rect.height - titleHeight - statusHeight), C.n(C.hairline, 0.06))
        d.fill(CGRect(x: rect.minX, y: rect.minY + titleHeight - 0.5, width: rect.width, height: 1), C.n(C.hairline, 0.06))
    }

    drawTrafficLights(d, origin: CGPoint(x: rect.minX + 20, y: rect.minY + 22))
    _ = d.text(
        "SightHook Inspector",
        x: rect.midX,
        top: rect.minY + 14,
        font: sf(12, .semibold),
        color: C.n(0xEAF2F8, 0.9),
        align: .center
    )
    d.fillCircle(CGPoint(x: rect.maxX - 72, y: rect.minY + 22), 3, C.n(C.green, 0.9))
    _ = d.text("Live", x: rect.maxX - 62, top: rect.minY + 17, font: mono(9, .medium), color: C.n(C.green, 0.9))
    _ = d.text("⌘F", x: rect.maxX - 18, top: rect.minY + 17, font: mono(9), color: C.n(C.tertiary), align: .right)

    _ = d.text(
        "WATCHERS",
        x: rect.minX + 18,
        top: rect.minY + titleHeight + 14,
        font: mono(7.5, .medium),
        color: C.n(C.tertiary),
        tracking: 1.4
    )
    _ = d.text(
        "3",
        x: rect.minX + sidebarWidth - 18,
        top: rect.minY + titleHeight + 14,
        font: mono(8, .medium),
        color: C.n(C.tertiary),
        align: .right
    )

    let rowHeight: CGFloat = 54
    var rowY = rect.minY + titleHeight + 34
    let rows: [(String, String, UInt32, String, String?)] = [
        ("Terminal Build", "BUILD SUCCEEDED", C.green, "watching", nil),
        ("Deploy Queue", "Queue position: 4", C.cyan, "watching", nil),
        ("Staging Logs", "Snoozed · no pixel diff", C.amber, "snoozed", "14m")
    ]
    for (index, row) in rows.enumerated() {
        let rowRect = CGRect(x: rect.minX + 10, y: rowY, width: sidebarWidth - 20, height: rowHeight)
        if index == 0 {
            d.fillRound(rowRect, 8, C.n(C.cyan, 0.1))
            d.fillRound(
                CGRect(x: rowRect.minX + 1, y: rowRect.minY + 14, width: 2, height: 26),
                1,
                C.n(C.cyan, 0.9)
            )
        }
        let dot = CGPoint(x: rowRect.minX + 15, y: rowRect.minY + 19)
        d.radialGlow(center: dot, radius: 10, color: C.n(row.2), opacity: index == 2 ? 0.2 : 0.32)
        d.fillCircle(dot, 3, C.n(row.2, index == 2 ? 0.65 : 0.95))
        _ = d.text(
            row.0,
            x: rowRect.minX + 27,
            top: rowRect.minY + 10,
            font: sf(11.5, .semibold),
            color: C.n(0xEDF4FA, index == 2 ? 0.72 : 0.94),
            maxWidth: rowRect.width - 70
        )
        _ = d.text(
            row.1,
            x: rowRect.minX + 27,
            top: rowRect.minY + 28,
            font: mono(8.5),
            color: C.n(row.2, index == 2 ? 0.6 : 0.85),
            maxWidth: rowRect.width - 50
        )
        if let badge = row.4 {
            _ = drawPill(
                d,
                text: badge,
                x: rowRect.maxX - 12 - 32,
                y: rowRect.minY + 9,
                height: 15,
                font: mono(7.5, .medium),
                textColor: C.n(C.amber, 0.9),
                fill: C.n(C.amber, 0.1),
                border: C.n(C.amber, 0.22),
                padding: 6
            )
        }
        rowY += rowHeight + 6
    }

    let newWatcherRect = CGRect(
        x: rect.minX + 12,
        y: rect.maxY - statusHeight - 34,
        width: sidebarWidth - 24,
        height: 26
    )
    d.fillRound(newWatcherRect, 7, C.n(C.hairline, 0.035))
    d.strokeRound(newWatcherRect, 7, C.n(C.hairline, 0.07), 1)
    _ = d.textIn("+  New Watcher", rect: newWatcherRect, font: sf(9.5, .medium), color: C.n(C.cyan, 0.9), align: .center)

    let contentX = rect.minX + sidebarWidth + 24
    let contentTop = rect.minY + titleHeight + 18
    let contentWidth = rect.width - sidebarWidth - 48
    let contentBottom = rect.maxY - statusHeight - 16

    _ = d.text(
        "Terminal Build",
        x: contentX,
        top: contentTop - 2,
        font: sf(20, .semibold),
        color: C.n(0xF2F8FC, 0.96),
        maxWidth: contentWidth - 230
    )
    _ = d.text(
        "Window-locked · Terminal — build — zsh",
        x: contentX,
        top: contentTop + 28,
        font: sf(10.5),
        color: C.n(C.secondary)
    )

    let toggleFont = sf(9.5, .medium)
    let ocrText = "OCR Boxes"
    let cropText = "Adjust Crop"
    let ocrWidth = d.measure(ocrText, font: toggleFont).width + 36
    let cropWidth = d.measure(cropText, font: toggleFont).width + 22
    let togglesRight = contentX + contentWidth
    _ = drawTogglePill(
        d,
        label: cropText,
        x: togglesRight - cropWidth,
        y: contentTop + 3,
        on: false
    )
    _ = drawTogglePill(
        d,
        label: ocrText,
        x: togglesRight - cropWidth - ocrWidth - 8,
        y: contentTop + 3,
        on: true
    )

    let cardsTop = contentTop + 56
    let cardsHeight = contentBottom - cardsTop
    let gap: CGFloat = 16
    let previewWidth = (contentWidth - gap) * 0.56
    let previewCard = CGRect(x: contentX, y: cardsTop, width: previewWidth, height: cardsHeight)
    let rightX = contentX + previewWidth + gap
    let rightWidth = contentWidth - previewWidth - gap
    let ocrCard = CGRect(x: rightX, y: cardsTop, width: rightWidth, height: 200)
    let ruleCard = CGRect(x: rightX, y: ocrCard.maxY + gap, width: rightWidth, height: cardsHeight - ocrCard.height - gap)

    drawCardBackground(d, rect: previewCard, radius: 12, fill: C.n(C.card), border: C.n(C.hairline, 0.06))
    _ = d.text("Live Preview", x: previewCard.minX + 16, top: previewCard.minY + 13, font: sf(11.5, .semibold), color: C.n(0xEDF4FA, 0.94))
    _ = d.text("0.4s ago", x: previewCard.maxX - 16, top: previewCard.minY + 14, font: mono(8.5), color: C.n(C.tertiary), align: .right)
    d.fill(CGRect(x: previewCard.minX + 14, y: previewCard.minY + 38, width: previewCard.width - 28, height: 1), C.n(C.hairline, 0.06))
    let previewRect = CGRect(
        x: previewCard.minX + 14,
        y: previewCard.minY + 48,
        width: previewCard.width - 28,
        height: previewCard.height - 92
    )
    drawInspectorPreview(d, rect: previewRect)

    drawOCRTextCard(d, rect: ocrCard)
    drawRuleBuilderCard(d, rect: ruleCard)

    d.fill(CGRect(x: rect.minX, y: rect.maxY - statusHeight, width: rect.width, height: statusHeight), C.n(0x0A0E14))
    d.fill(CGRect(x: rect.minX, y: rect.maxY - statusHeight, width: rect.width, height: 1), C.n(C.hairline, 0.06))
    _ = d.text(
        "ScreenCaptureKit  ·  Pixel-Diff",
        x: rect.minX + 18,
        top: rect.maxY - statusHeight + 7,
        font: mono(8.5),
        color: C.n(C.tertiary)
    )
    d.fillCircle(CGPoint(x: rect.maxX - 198, y: rect.maxY - statusHeight + 12), 3, C.n(C.green, 0.9))
    _ = d.text(
        "Idle CPU 0.0%  ·  OCR on-device",
        x: rect.maxX - 18,
        top: rect.maxY - statusHeight + 7,
        font: mono(8.5),
        color: C.n(C.green, 0.9),
        align: .right
    )

    windowBorder(d, rect: rect, radius: radius)
}

// MARK: - Event log

func drawEventLogPanel(_ d: Drawer, rect: CGRect) {
    let radius: CGFloat = 14
    d.shadow(
        blur: 36,
        dy: 16,
        shadowColor: NSColor.black.withAlphaComponent(0.55)
    ) {
        d.fillRound(rect, radius, C.n(0x0F151D, 0.975))
    }
    d.fillRoundGradient(
        rect,
        radius: radius,
        colors: [C.n(C.hairline, 0.035), C.n(C.hairline, 0)],
        start: CGPoint(x: rect.minX, y: rect.minY),
        end: CGPoint(x: rect.minX, y: rect.minY + 80)
    )

    d.radialGlow(center: CGPoint(x: rect.minX + 20, y: rect.minY + 21), radius: 12, color: C.n(C.green), opacity: 0.35)
    d.fillCircle(CGPoint(x: rect.minX + 20, y: rect.minY + 21), 3.2, C.n(C.green))
    _ = d.text("Event Log", x: rect.minX + 32, top: rect.minY + 13, font: sf(13, .semibold), color: C.n(0xF1F7FB, 0.95))
    _ = d.text(
        "Watcher · Terminal Build",
        x: rect.minX + 32,
        top: rect.minY + 31,
        font: sf(9.5),
        color: C.n(C.tertiary)
    )
    _ = d.text(
        "09:41:08",
        x: rect.maxX - 16,
        top: rect.minY + 15,
        font: mono(9),
        color: C.n(C.tertiary),
        align: .right
    )
    d.fill(CGRect(x: rect.minX + 14, y: rect.minY + 48, width: rect.width - 28, height: 1), C.n(C.hairline, 0.06))

    let rowX = rect.minX + 14
    let rowWidth = rect.width - 28
    let rowFont = sf(11.5, .semibold)
    let pillFont = mono(8.5, .medium)

    func rowBackground(_ row: CGRect) {
        d.fillRound(row, 8, C.n(C.hairline, 0.025))
        d.strokeRound(row, 8, C.n(C.hairline, 0.04), 1)
    }

    let row1 = CGRect(x: rowX, y: rect.minY + 58, width: rowWidth, height: 58)
    rowBackground(row1)
    drawCheck(d, center: CGPoint(x: row1.minX + 18, y: row1.minY + 24), radius: 7, color: C.n(C.green))
    _ = d.text("Notification", x: row1.minX + 32, top: row1.minY + 13, font: rowFont, color: C.n(0xE7EFF7, 0.92))
    let deliveredWidth = d.measure("Delivered", font: pillFont).width + 16
    let delivered = CGRect(x: row1.maxX - 10 - deliveredWidth, y: row1.minY + 10, width: deliveredWidth, height: 18)
    d.fillRound(delivered, 5, C.n(C.green, 0.12))
    d.strokeRound(delivered, 5, C.n(C.green, 0.25), 1)
    _ = d.textIn("Delivered", rect: delivered, font: pillFont, color: C.n(C.green), align: .center)
    _ = d.text("macOS banner  ·  0.3s", x: row1.minX + 32, top: row1.minY + 32, font: mono(8), color: C.n(C.tertiary))

    let row2 = CGRect(x: rowX, y: row1.maxY + 6, width: rowWidth, height: 96)
    rowBackground(row2)
    drawCheck(d, center: CGPoint(x: row2.minX + 18, y: row2.minY + 24), radius: 7, color: C.n(C.green))
    _ = d.text("Shell Hook", x: row2.minX + 32, top: row2.minY + 13, font: rowFont, color: C.n(0xE7EFF7, 0.92))
    let exitWidth = d.measure("exit 0", font: pillFont).width + 16
    let exitRect = CGRect(x: row2.maxX - 10 - exitWidth, y: row2.minY + 10, width: exitWidth, height: 18)
    d.fillRound(exitRect, 5, C.n(C.green, 0.12))
    d.strokeRound(exitRect, 5, C.n(C.green, 0.25), 1)
    _ = d.textIn("exit 0", rect: exitRect, font: pillFont, color: C.n(C.green), align: .center)

    let codeRect = CGRect(x: row2.minX + 32, y: row2.minY + 34, width: row2.width - 44, height: 46)
    d.fillRound(codeRect, 6, C.n(0x070A0E))
    d.strokeRound(codeRect, 6, C.n(C.hairline, 0.05), 1)
    _ = d.text("$", x: codeRect.minX + 9, top: codeRect.minY + 8, font: mono(8.5, .semibold), color: C.n(C.cyan, 0.9))
    _ = d.text("say \"Build done\"", x: codeRect.minX + 19, top: codeRect.minY + 8, font: mono(8.5), color: C.n(0xAEBCCB))
    _ = d.text("Build done", x: codeRect.minX + 19, top: codeRect.minY + 25, font: mono(8.5), color: C.n(0xE6EEF6, 0.9))
    _ = d.text("stdout", x: codeRect.maxX - 8, top: codeRect.minY + 8, font: mono(7), color: C.n(C.tertiary), align: .right)

    let row3 = CGRect(x: rowX, y: row2.maxY + 6, width: rowWidth, height: 58)
    rowBackground(row3)
    drawCheck(d, center: CGPoint(x: row3.minX + 18, y: row3.minY + 24), radius: 7, color: C.n(C.green))
    _ = d.text("Discord Webhook", x: row3.minX + 32, top: row3.minY + 13, font: rowFont, color: C.n(0xE7EFF7, 0.92))
    let httpWidth = d.measure("HTTP 204", font: pillFont).width + 16
    let httpRect = CGRect(x: row3.maxX - 10 - httpWidth, y: row3.minY + 10, width: httpWidth, height: 18)
    d.fillRound(httpRect, 5, C.n(C.green, 0.12))
    d.strokeRound(httpRect, 5, C.n(C.green, 0.25), 1)
    _ = d.textIn("HTTP 204", rect: httpRect, font: pillFont, color: C.n(C.green), align: .center)
    _ = d.text("application/json  ·  84 ms", x: row3.minX + 32, top: row3.minY + 32, font: mono(8), color: C.n(C.tertiary))

    d.fill(CGRect(x: rect.minX + 14, y: rect.maxY - 34, width: rect.width - 28, height: 1), C.n(C.hairline, 0.06))
    drawCheck(d, center: CGPoint(x: rect.minX + 22, y: rect.maxY - 20), radius: 5.5, color: C.n(C.green))
    _ = d.text(
        "All 3 actions completed",
        x: rect.minX + 33,
        top: rect.maxY - 25,
        font: sf(9.5, .medium),
        color: C.n(C.green, 0.9)
    )
    _ = d.text(
        "Replay",
        x: rect.maxX - 16,
        top: rect.maxY - 25,
        font: sf(9.5, .medium),
        color: C.n(C.cyan, 0.9),
        align: .right
    )

    d.strokeRound(rect.insetBy(dx: 0.5, dy: 0.5), radius - 0.5, C.n(C.hairline, 0.09), 1)
}

// MARK: - Scenes

struct VideoLayout {
    static let terminal = CGRect(x: 230, y: 232, width: 980, height: 486)
    static let editor = CGRect(x: 180, y: 146, width: 1120, height: 646)
    static let crop = CGRect(x: 252, y: 316, width: 384, height: 56)
    static let keycapCenter = CGPoint(x: 800, y: 792)
    static let calloutTop: CGFloat = 824
    static let actionCard = CGRect(x: 1600 - 28 - 440, y: 604, width: 440, height: 168)
}

func buildProgress(at time: Double) -> Double {
    pow(ramp(time, 0.35, 7.95), 0.92)
}

func iconState(at time: Double) -> SightHookIconState {
    if time < 4.7 { return .idle }
    if time < 8.05 { return .watching }
    if time < 9.35 { return .triggered }
    return .watching
}

func iconPulse(at time: Double, state: SightHookIconState) -> CGFloat {
    switch state {
    case .idle:
        return 0
    case .watching:
        return 0.42 + 0.16 * CGFloat(sin(time * 3.4))
    case .triggered:
        return 0.88 + 0.12 * CGFloat(sin(time * 19))
    }
}

func drawIntro(_ d: Drawer) {
    d.gradient(
        d.fullRect,
        colors: [C.n(0x0E141C), C.n(0x070A0F), C.n(0x040608)],
        locations: [0, 0.55, 1],
        start: CGPoint(x: 0, y: 0),
        end: CGPoint(x: 0, y: d.height)
    )
    d.radialGlow(center: CGPoint(x: 800, y: 340), radius: 560, color: C.n(C.cyan), opacity: 0.15)
    d.radialGlow(center: CGPoint(x: 380, y: 780), radius: 440, color: C.n(C.indigo), opacity: 0.12)
    d.radialGlow(center: CGPoint(x: 1240, y: 140), radius: 380, color: C.n(C.indigo), opacity: 0.10)
    d.ring(CGPoint(x: 800, y: 350), 190, C.n(C.hairline, 0.045), 1)
    d.ring(CGPoint(x: 800, y: 350), 252, C.n(C.cyan, 0.055), 1)
    d.radialGlow(center: CGPoint(x: 800, y: 350), radius: 250, color: C.n(C.cyan), opacity: 0.2)
    d.drawImage(
        logoImage,
        in: CGRect(x: 800 - 82, y: 350 - 82, width: 164, height: 164)
    )
    _ = d.text(
        "SightHook",
        x: 800,
        top: 452,
        font: sf(74, .semibold),
        color: C.n(0xF4F9FC),
        align: .center,
        tracking: -1.6
    )
    _ = d.text(
        "Watch any window. React to any text.",
        x: 800,
        top: 552,
        font: sf(23),
        color: C.n(C.secondary, 0.95),
        align: .center
    )
    d.fillRoundGradient(
        CGRect(x: 800 - 30, y: 621, width: 60, height: 2),
        radius: 1,
        colors: [C.n(C.cyan), C.n(C.indigo)],
        start: CGPoint(x: 770, y: 621),
        end: CGPoint(x: 830, y: 621)
    )
    _ = d.text(
        "NATIVE macOS · MENU BAR UTILITY",
        x: 800,
        top: 645,
        font: mono(10.5, .medium),
        color: C.n(C.tertiary, 0.9),
        align: .center,
        tracking: 2.2
    )
}

func drawOutro(_ d: Drawer) {
    d.gradient(
        d.fullRect,
        colors: [C.n(0x0E141C), C.n(0x070A0F), C.n(0x040608)],
        locations: [0, 0.55, 1],
        start: CGPoint(x: 0, y: 0),
        end: CGPoint(x: 0, y: d.height)
    )
    d.radialGlow(center: CGPoint(x: 800, y: 310), radius: 500, color: C.n(C.cyan), opacity: 0.14)
    d.radialGlow(center: CGPoint(x: 400, y: 760), radius: 400, color: C.n(C.indigo), opacity: 0.1)
    d.radialGlow(center: CGPoint(x: 1220, y: 160), radius: 360, color: C.n(C.indigo), opacity: 0.1)
    d.radialGlow(center: CGPoint(x: 800, y: 300), radius: 220, color: C.n(C.cyan), opacity: 0.2)
    d.drawImage(
        logoImage,
        in: CGRect(x: 800 - 64, y: 236, width: 128, height: 128)
    )
    _ = d.text(
        "SightHook",
        x: 800,
        top: 396,
        font: sf(62, .semibold),
        color: C.n(0xF4F9FC),
        align: .center,
        tracking: -1.2
    )
    _ = d.text(
        "100% Native · On-Device Vision OCR · Zero Idle CPU",
        x: 800,
        top: 478,
        font: sf(19),
        color: C.n(C.secondary, 0.95),
        align: .center
    )

    let command = "brew install --cask sighthook"
    let commandFont = mono(14.5, .medium)
    let pillWidth = d.measure(command, font: commandFont).width + 58
    let pill = CGRect(x: 800 - pillWidth / 2, y: 540, width: pillWidth, height: 44)
    d.fillRound(pill, 12, C.n(C.hairline, 0.055))
    d.strokeRound(pill, 12, C.n(C.cyan, 0.28), 1)
    d.radialGlow(center: CGPoint(x: pill.minX + 21, y: pill.midY), radius: 14, color: C.n(C.cyan), opacity: 0.3)
    d.fillCircle(CGPoint(x: pill.minX + 21, y: pill.midY), 3, C.n(C.cyan))
    _ = d.text(
        command,
        x: pill.minX + 34,
        top: pill.midY - 8,
        font: commandFont,
        color: C.n(0xE8F2F9, 0.94)
    )
    _ = d.text(
        "macOS 14+  ·  Apple silicon & Intel",
        x: 800,
        top: 614,
        font: mono(9.5),
        color: C.n(C.tertiary, 0.9),
        align: .center
    )
}

func drawVideoScene(_ d: Drawer, time: Double, intro: CGImage, outro: CGImage) {
    drawWallpaper(d)

    let progress = buildProgress(at: time)
    drawTerminalWindow(d, rect: VideoLayout.terminal, progress: progress, time: time)

    let editorProgress = easeInOut(ramp(time, 5.0, 6.05))
    if editorProgress > 0 {
        let offset = (1 - CGFloat(editorProgress)) * 720
        drawEditorWindow(
            d,
            rect: VideoLayout.editor.offsetBy(dx: 0, dy: offset),
            time: time
        )
    }

    let state = iconState(at: time)
    _ = drawMenuBar(d, state: state, pulse: iconPulse(at: time, state: state))

    let dim = 0.38 * ramp(time, 2.1, 2.5) * (1 - ramp(time, 4.75, 5.2))
    let hudAlpha = CGFloat(ramp(time, 2.25, 2.7) * (1 - ramp(time, 4.7, 5.0)))
    let reticleProgress = CGFloat(easeOutBack(ramp(time, 2.3, 2.95)))
    let cropProgress = easeInOut(ramp(time, 3.05, 3.95))
    let crop = CGRect(
        x: VideoLayout.crop.minX,
        y: VideoLayout.crop.minY,
        width: max(8, VideoLayout.crop.width * CGFloat(cropProgress)),
        height: max(6, VideoLayout.crop.height * CGFloat(cropProgress))
    )

    let keycapAlpha = CGFloat(ramp(time, 1.9, 2.15) * (1 - ramp(time, 2.45, 2.7)))
    let keycapScale = CGFloat(0.82 + 0.18 * easeOutBack(ramp(time, 1.88, 2.2)))
    if keycapAlpha > 0.001 {
        drawKeycaps(d, center: VideoLayout.keycapCenter, scale: keycapScale, alpha: keycapAlpha)
    }

    var snapshot: CGImage?
    if dim > 0.001 {
        snapshot = d.snapshotForLoupe()
    }

    if let snapshot {
        if dim > 0.001 {
            d.fill(d.fullRect, C.n(0x000000, CGFloat(dim)))
        }
        if cropProgress > 0.02 {
            d.clipRound(crop, radius: 4) {
                d.ctx.saveGState()
                d.ctx.draw(snapshot, in: CGRect(x: 0, y: 0, width: d.width, height: d.height))
                d.ctx.restoreGState()
            }
            drawSelectionBorder(d, rect: crop, alpha: CGFloat(ramp(time, 3.3, 3.6)) * CGFloat(1 - ramp(time, 4.8, 5.1)))
        }
    }

    let overlayFade = CGFloat(1 - ramp(time, 4.75, 5.15))
    if overlayFade > 0.001 {
        d.withAlpha(overlayFade) {
            drawReticle(
                d,
                rect: VideoLayout.terminal,
                progress: reticleProgress,
                label: "Terminal — build — zsh",
                pulse: iconPulse(at: time, state: state)
            )
        }
    }
    drawHUDPill(d, centerX: 800, top: 44, alpha: hudAlpha)

    let pinAlpha = CGFloat(ramp(time, 3.85, 4.1) * (1 - ramp(time, 4.78, 4.98)))
    if pinAlpha > 0.001 {
        drawDimensionPill(
            d,
            label: "384 × 56 pt",
            right: crop.maxX,
            top: crop.maxY + 10,
            alpha: pinAlpha
        )
    }

    let cursorGlide = CGFloat(easeInOut(ramp(time, 2.55, 3.02)))
    var cursor = lerp(
        CGPoint(x: 890, y: 560),
        CGPoint(x: VideoLayout.crop.minX + 4, y: VideoLayout.crop.minY + 4),
        cursorGlide
    )
    if time >= 3.02 {
        cursor = CGPoint(x: crop.maxX + 4, y: crop.maxY + 4)
    }

    let loupeAlpha = CGFloat(ramp(time, 3.2, 3.5) * (1 - ramp(time, 4.48, 4.72)))
    if loupeAlpha > 0.001, let snapshot {
        let center = CGPoint(x: cursor.x + 168, y: cursor.y - 122)
        drawLoupe(
            d,
            snapshot: snapshot,
            center: center,
            radius: 78,
            focus: CGPoint(x: VideoLayout.terminal.minX + 155, y: VideoLayout.terminal.minY + 97),
            zoom: 4,
            alpha: loupeAlpha
        )
    }
    if hudAlpha > 0.001 {
        drawCrosshairCursor(d, at: cursor)
    }

    let calloutAlpha = CGFloat(ramp(time, 5.7, 6.1) * (1 - ramp(time, 9.85, 10.25)))
    if calloutAlpha > 0.001 {
        drawWatcherCallout(d, centerX: 800, top: VideoLayout.calloutTop, time: time, alpha: calloutAlpha)
    }

    let notificationProgress = easeOutCubic(ramp(time, 8.2, 8.85))
    let notificationFade = CGFloat(1 - ramp(time, 9.95, 10.35))
    if notificationProgress > 0.001, notificationFade > 0.001 {
        let notificationRect = CGRect(
            x: 1600 - 28 - 400,
            y: 42 - (1 - CGFloat(notificationProgress)) * 168,
            width: 400,
            height: 116
        )
        d.withAlpha(notificationFade) {
            drawNotification(d, rect: notificationRect)
        }
    }

    let actionAlpha = CGFloat(ramp(time, 9.0, 9.5) * (1 - ramp(time, 9.95, 10.35)))
    if actionAlpha > 0.001 {
        d.withAlpha(actionAlpha) {
            drawActionResultCard(
                d,
                rect: VideoLayout.actionCard.offsetBy(dx: 0, dy: (1 - actionAlpha) * 16)
            )
        }
    }

    let introAlpha = CGFloat(1 - ramp(time, 1.35, 1.8))
    if introAlpha > 0.001 {
        d.drawImage(intro, in: d.fullRect, alpha: introAlpha)
    }
    let outroAlpha = CGFloat(ramp(time, 10.6, 11.2))
    if outroAlpha > 0.001 {
        d.drawImage(outro, in: d.fullRect, alpha: outroAlpha)
    }
}

// MARK: - Stills

func drawOverlayScreenshot(_ d: Drawer) {
    drawWallpaper(d)
    let terminal = CGRect(x: 300, y: 250, width: 1000, height: 540)
    drawTerminalWindow(d, rect: terminal, progress: 0.48, time: 3.6)
    _ = drawMenuBar(d, state: .watching, pulse: 0.55)

    let crop = CGRect(x: 322, y: 334, width: 384, height: 56)
    let snapshot = d.snapshotForLoupe()
    d.fill(d.fullRect, C.n(0x000000, 0.38))
    if let snapshot {
        d.clipRound(crop, radius: 4) {
            d.ctx.saveGState()
            d.ctx.draw(snapshot, in: CGRect(x: 0, y: 0, width: d.width, height: d.height))
            d.ctx.restoreGState()
        }
    }
    drawSelectionBorder(d, rect: crop, alpha: 1)
    drawReticle(d, rect: terminal, progress: 1, label: "Terminal — build — zsh", pulse: 0.55)
    drawHUDPill(d, centerX: 800, top: 44, alpha: 1)
    drawDimensionPill(d, label: "384 × 56 pt", right: crop.maxX, top: crop.maxY + 12, alpha: 1)

    let cursor = CGPoint(x: crop.maxX + 4, y: crop.maxY + 4)
    if let snapshot {
        drawLoupe(
            d,
            snapshot: snapshot,
            center: CGPoint(x: 900, y: 260),
            radius: 92,
            focus: CGPoint(x: terminal.minX + 155, y: terminal.minY + 97),
            zoom: 4,
            alpha: 1
        )
    }
    drawCrosshairCursor(d, at: cursor)
}

func drawMenuBarScreenshot(_ d: Drawer) {
    drawWallpaper(d)
    let terminal = CGRect(x: 200, y: 310, width: 980, height: 500)
    drawTerminalWindow(d, rect: terminal, progress: 1, time: 9.4)
    let icon = drawMenuBar(d, state: .watching, pulse: 0.6)
    let popover = CGRect(x: d.width - 24 - 360, y: 38, width: 360, height: 400)
    drawMenuBarPopover(d, rect: popover, pointerX: icon.x)
}

func drawInspectorScreenshot(_ d: Drawer) {
    drawWallpaper(d)
    _ = drawMenuBar(d, state: .watching, pulse: 0.55)
    drawInspectorWindow(d, rect: CGRect(x: 120, y: 110, width: 1360, height: 780))
}

func drawNotificationScreenshot(_ d: Drawer) {
    drawWallpaper(d)
    drawTerminalWindow(d, rect: CGRect(x: 260, y: 300, width: 900, height: 480), progress: 1, time: 9.2)
    drawEditorWindow(d, rect: CGRect(x: 180, y: 220, width: 1200, height: 640), time: 9.2)
    _ = drawMenuBar(d, state: .triggered, pulse: 0.95)
    drawNotification(d, rect: CGRect(x: 1600 - 28 - 400, y: 42, width: 400, height: 116))
    drawEventLogPanel(d, rect: CGRect(x: 1000, y: 560, width: 540, height: 380))
}

// MARK: - Drawer snapshot helper

extension Drawer {
    func snapshotForLoupe() -> CGImage? {
        ctx.makeImage()
    }
}

// MARK: - Tooling

func executable(_ name: String) -> String? {
    let environment = ProcessInfo.processInfo.environment["PATH"] ?? ""
    for directory in environment.split(separator: ":") {
        let candidate = "\(directory)/\(name)"
        if fileManager.isExecutableFile(atPath: candidate) {
            return candidate
        }
    }
    return nil
}

@discardableResult
func runTool(
    _ executablePath: String,
    _ arguments: [String],
    stdinWrite: ((FileHandle) throws -> Void)? = nil
) throws -> String {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: executablePath)
    process.arguments = arguments
    process.standardOutput = FileHandle.nullDevice

    let errorPipe = Pipe()
    let usesStdin = stdinWrite != nil
    let inputPipe = Pipe()
    if usesStdin {
        process.standardInput = inputPipe
        process.standardError = FileHandle.nullDevice
    } else {
        process.standardError = errorPipe
    }

    try process.run()

    if let stdinWrite {
        do {
            try stdinWrite(inputPipe.fileHandleForWriting)
        } catch {
            inputPipe.fileHandleForWriting.closeFile()
            process.waitUntilExit()
            throw error
        }
        inputPipe.fileHandleForWriting.closeFile()
    }

    let errorData: Data
    if usesStdin {
        errorData = Data()
    } else {
        errorData = errorPipe.fileHandleForReading.readDataToEndOfFile()
    }
    process.waitUntilExit()

    guard process.terminationStatus == 0 else {
        let detail = String(decoding: errorData, as: UTF8.self)
        throw MediaError.tool("\(executablePath) exited \(process.terminationStatus): \(detail)")
    }
    return String(decoding: errorData, as: UTF8.self)
}

func runCapture(_ executablePath: String, _ arguments: [String]) throws -> String {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: executablePath)
    process.arguments = arguments
    let outputPipe = Pipe()
    process.standardOutput = outputPipe
    process.standardError = FileHandle.nullDevice
    try process.run()
    let data = outputPipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    guard process.terminationStatus == 0 else {
        throw MediaError.tool("\(executablePath) exited \(process.terminationStatus)")
    }
    return String(decoding: data, as: UTF8.self)
}

func writePNG(_ image: CGImage, to url: URL) throws {
    try fileManager.createDirectory(
        at: url.deletingLastPathComponent(),
        withIntermediateDirectories: true
    )
    guard let destination = CGImageDestinationCreateWithURL(
        url as CFURL,
        UTType.png.identifier as CFString,
        1,
        nil
    ) else {
        throw MediaError.render("PNG destination \(url.lastPathComponent)")
    }
    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination) else {
        throw MediaError.render("PNG finalize \(url.lastPathComponent)")
    }
}

func fileSize(_ url: URL) -> Int64 {
    let attributes = try? fileManager.attributesOfItem(atPath: url.path)
    return (attributes?[.size] as? NSNumber)?.int64Value ?? 0
}

func humanSize(_ bytes: Int64) -> String {
    let megabytes = Double(bytes) / 1_048_576
    if megabytes >= 1 {
        return String(format: "%.2f MB", megabytes)
    }
    return String(format: "%.0f KB", Double(bytes) / 1024)
}

func imagePixelSize(_ url: URL) -> (Int, Int)? {
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
    guard let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] else {
        return nil
    }
    guard
        let width = properties[kCGImagePropertyPixelWidth] as? Int,
        let height = properties[kCGImagePropertyPixelHeight] as? Int
    else {
        return nil
    }
    return (width, height)
}

// MARK: - Rendering

func makeIntroImage() throws -> CGImage {
    guard let drawer = Drawer(width: 1600, height: 900, scale: 0.8) else {
        throw MediaError.render("intro context")
    }
    drawIntro(drawer)
    guard let image = drawer.image else {
        throw MediaError.render("intro image")
    }
    return image
}

func makeOutroImage() throws -> CGImage {
    guard let drawer = Drawer(width: 1600, height: 900, scale: 0.8) else {
        throw MediaError.render("outro context")
    }
    drawOutro(drawer)
    guard let image = drawer.image else {
        throw MediaError.render("outro image")
    }
    return image
}

func encodeVideo(intro: CGImage, outro: CGImage) throws {
    guard let ffmpeg = executable("ffmpeg") else {
        throw MediaError.missing("ffmpeg (brew install ffmpeg)")
    }
    let output = assetsDir.appendingPathComponent("demo.mp4")
    let arguments = [
        "-y", "-hide_banner", "-loglevel", "error",
        "-f", "rawvideo",
        "-pix_fmt", "rgba",
        "-s", "1280x720",
        "-r", "30",
        "-i", "pipe:0",
        "-an",
        "-c:v", "libx264",
        "-preset", "slow",
        "-crf", "18",
        "-pix_fmt", "yuv420p",
        "-movflags", "+faststart",
        output.path
    ]

    let frameCount = 360
    let width = 1280
    let height = 720
    let bytesPerRow = width * 4
    let byteCount = bytesPerRow * height

    print("Rendering \(frameCount) frames at 1280×720…")
    try runTool(ffmpeg, arguments) { handle in
        let buffer = UnsafeMutableRawPointer.allocate(byteCount: byteCount, alignment: 64)
        defer { buffer.deallocate() }

        for frame in 0..<frameCount {
            try autoreleasepool {
                guard let drawer = Drawer(
                    width: 1600,
                    height: 900,
                    scale: 0.8,
                    buffer: buffer
                ) else {
                    throw MediaError.render("video frame context")
                }
                drawVideoScene(
                    drawer,
                    time: Double(frame) / 30.0,
                    intro: intro,
                    outro: outro
                )
                let data = Data(bytes: buffer, count: byteCount)
                try handle.write(contentsOf: data)
            }
            if frame % 30 == 0 {
                print("  frame \(frame)/\(frameCount)")
            }
        }
    }

    guard fileSize(output) > 0 else {
        throw MediaError.render("demo.mp4 is empty")
    }
    print("  demo.mp4: \(humanSize(fileSize(output)))")
}

var gifEncoding = (fps: 12, width: 960, bayer: 5)

func encodeGIF() throws {
    guard let ffmpeg = executable("ffmpeg") else {
        throw MediaError.missing("ffmpeg (brew install ffmpeg)")
    }
    let input = assetsDir.appendingPathComponent("demo.mp4")
    let output = assetsDir.appendingPathComponent("demo.gif")

    let variants: [(fps: Int, width: Int, bayer: Int)] = [
        (15, 1080, 5),
        (12, 960, 5),
        (10, 1000, 5),
        (10, 900, 5)
    ]

    for variant in variants {
        let filter = "[0:v]fps=\(variant.fps),scale=\(variant.width):-2:flags=lanczos,format=rgb24,split[frames][paletteSource];[paletteSource]palettegen=max_colors=256:stats_mode=diff[palette];[frames][palette]paletteuse=dither=bayer:bayer_scale=\(variant.bayer):diff_mode=rectangle[out]"
        let arguments = [
            "-y", "-hide_banner", "-loglevel", "error",
            "-i", input.path,
            "-filter_complex", filter,
            "-map", "[out]",
            "-loop", "0",
            "-an",
            output.path
        ]
        _ = try runTool(ffmpeg, arguments)
        let size = fileSize(output)
        print("  demo.gif (\(variant.width)px, \(variant.fps)fps): \(humanSize(size))")
        if size > 0, size < 4_900_000 {
            gifEncoding = variant
            break
        }
    }

    let finalSize = fileSize(output)
    guard finalSize > 0 else {
        throw MediaError.render("demo.gif is empty")
    }
    guard finalSize < 5_000_000 else {
        throw MediaError.render("demo.gif is \(humanSize(finalSize)), expected under 5 MB")
    }
}

func renderStill(_ name: String, draw: (Drawer) -> Void) throws {
    guard let highResolution = Drawer(width: 1600, height: 1000, scale: 2.0) else {
        throw MediaError.render("\(name) high-resolution context")
    }
    draw(highResolution)
    guard let highImage = highResolution.image else {
        throw MediaError.render("\(name) high-resolution image")
    }

    guard let final = Drawer(width: 1600, height: 1000, scale: 1.0) else {
        throw MediaError.render("\(name) output context")
    }
    final.ctx.interpolationQuality = .high
    final.ctx.draw(highImage, in: CGRect(x: 0, y: 0, width: 1600, height: 1000))
    guard let image = final.image else {
        throw MediaError.render("\(name) output image")
    }
    try writePNG(image, to: assetsDir.appendingPathComponent(name))
}

func renderStills() throws {
    print("Rendering showcase PNGs at 1600×1000 (2× supersampled)…")
    try renderStill("screenshot-overlay.png") { drawOverlayScreenshot($0) }
    try renderStill("screenshot-menubar.png") { drawMenuBarScreenshot($0) }
    try renderStill("screenshot-inspector.png") { drawInspectorScreenshot($0) }
    try renderStill("screenshot-notification.png") { drawNotificationScreenshot($0) }
}

func verifyVideo() throws {
    guard let ffprobe = executable("ffprobe") else {
        print("  ffprobe not found; skipping stream probe")
        return
    }
    let url = assetsDir.appendingPathComponent("demo.mp4")
    let output = try runCapture(ffprobe, [
        "-v", "error",
        "-select_streams", "v:0",
        "-show_entries", "stream=codec_name,pix_fmt,width,height,nb_frames,r_frame_rate",
        "-of", "default=noprint_wrappers=1",
        url.path
    ])
    guard output.contains("codec_name=h264"), output.contains("pix_fmt=yuv420p") else {
        throw MediaError.render("demo.mp4 is not H.264/yuv420p:\n\(output)")
    }
    let compact = output
        .split(separator: "\n")
        .map { $0.trimmingCharacters(in: .whitespaces) }
        .joined(separator: "  ")
    print("  ffprobe: \(compact)")
}

func cleanupObsoleteAssets() throws {
    let obsolete = [
        "demo-placeholder.png",
        "demo-placeholder.svg",
        "screenshot-overlay.svg",
        "screenshot-menubar.svg",
        "screenshot-inspector.svg",
        "screenshot-notification.svg"
    ]
    for name in obsolete {
        let url = assetsDir.appendingPathComponent(name)
        if fileManager.fileExists(atPath: url.path) {
            try fileManager.removeItem(at: url)
            print("  removed \(name)")
        }
    }
}

func verifyOutputs() throws {
    let required = [
        "demo.mp4",
        "demo.gif",
        "screenshot-overlay.png",
        "screenshot-menubar.png",
        "screenshot-inspector.png",
        "screenshot-notification.png"
    ]

    for name in required {
        let url = assetsDir.appendingPathComponent(name)
        guard fileManager.fileExists(atPath: url.path), fileSize(url) > 0 else {
            throw MediaError.render("\(name) is missing or empty")
        }
    }

    let gif = assetsDir.appendingPathComponent("demo.gif")
    guard fileSize(gif) < 5_000_000 else {
        throw MediaError.render("demo.gif exceeds 5 MB")
    }

    for name in required where name.hasPrefix("screenshot-") {
        let url = assetsDir.appendingPathComponent(name)
        guard fileSize(url) < 1_500_000 else {
            throw MediaError.render("\(name) exceeds 1.5 MB (\(humanSize(fileSize(url))))")
        }
    }
}

func printSummary() throws {
    print("")
    print("Generated promo media in docs/assets")

    let mp4 = assetsDir.appendingPathComponent("demo.mp4")
    let gif = assetsDir.appendingPathComponent("demo.gif")
    let gifSize = imagePixelSize(gif).map { "\($0.0)×\($0.1)" } ?? "\(gifEncoding.width) px"
    print("  demo.mp4                    1280×720   30 fps   \(humanSize(fileSize(mp4)))")
    print("  demo.gif                    \(gifSize)   \(gifEncoding.fps) fps   \(humanSize(fileSize(gif)))")

    for name in [
        "screenshot-overlay.png",
        "screenshot-menubar.png",
        "screenshot-inspector.png",
        "screenshot-notification.png"
    ] {
        let url = assetsDir.appendingPathComponent(name)
        let size = imagePixelSize(url).map { "\($0.0)×\($0.1)" } ?? "unknown"
        print("  \(name.padding(toLength: 27, withPad: " ", startingAt: 0))\(size)            \(humanSize(fileSize(url)))")
    }
}

// MARK: - Main

do {
    try fileManager.createDirectory(at: assetsDir, withIntermediateDirectories: true)

    guard let loadedLogo = loadLogo() else {
        throw MediaError.missing("docs/assets/logo.png")
    }
    logoImage = loadedLogo

    let intro = try makeIntroImage()
    let outro = try makeOutroImage()
    try encodeVideo(intro: intro, outro: outro)
    try encodeGIF()
    try renderStills()
    try verifyVideo()
    try verifyOutputs()
    try cleanupObsoleteAssets()
    try printSummary()
} catch {
    FileHandle.standardError.write(Data("Promo media generation failed: \(error)\n".utf8))
    exit(1)
}
