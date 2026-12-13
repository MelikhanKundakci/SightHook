#!/usr/bin/env swift

import AppKit
import CoreGraphics
import CoreText
import Darwin
import Foundation
import ImageIO
import UniformTypeIdentifiers

// MARK: - Paths

let repoRoot = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent()
    .deletingLastPathComponent()
let assetCatalogURL = repoRoot.appendingPathComponent("Resources/Assets.xcassets")
let appIconSetURL = assetCatalogURL.appendingPathComponent("AppIcon.appiconset")
let docsAssetsURL = repoRoot.appendingPathComponent("docs/assets")
let fileManager = FileManager.default

enum AssetGenerationError: Error, CustomStringConvertible {
    case bitmapContext
    case imageEncoding(URL)
    case textEncoding(URL)

    var description: String {
        switch self {
        case .bitmapContext:
            return "Could not create a CoreGraphics bitmap context."
        case .imageEncoding(let url):
            return "Could not encode PNG at \(url.path)."
        case .textEncoding(let url):
            return "Could not encode UTF-8 text at \(url.path)."
        }
    }
}

// MARK: - Palette and geometry

enum Palette {
    static let baseTop: UInt32 = 0x353B46
    static let baseMid: UInt32 = 0x1A1D24
    static let baseBottom: UInt32 = 0x090A0D
    static let accentCyan: UInt32 = 0x5CE7F2
    static let accentBlue: UInt32 = 0x7C8CFF
    static let accentIndigo: UInt32 = 0x8D9BFF
    static let ink: UInt32 = 0xF2F7FA
    static let secondaryText: UInt32 = 0x9AA6B5
    static let tertiaryText: UInt32 = 0x74808F
    static let snippetText: UInt32 = 0x8894A4
    static let green: UInt32 = 0x6EE7A8
    static let amber: UInt32 = 0xF6C177
    static let card: UInt32 = 0x141A22
    static let backgroundTop: UInt32 = 0x080B0F
    static let backgroundMid: UInt32 = 0x10151C
    static let backgroundBottom: UInt32 = 0x0A0E13
    static let terminalBackground: UInt32 = 0x1E2630
    static let dockerBackground: UInt32 = 0x192434
    static let browserBackground: UInt32 = 0x241F36
    static let dockerGlyph: UInt32 = 0x7EA9FF
    static let browserGlyph: UInt32 = 0xC4A7FF

    static func cg(_ hex: UInt32, alpha: CGFloat = 1) -> CGColor {
        let red = CGFloat((hex >> 16) & 0xFF) / 255
        let green = CGFloat((hex >> 8) & 0xFF) / 255
        let blue = CGFloat(hex & 0xFF) / 255
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
        return CGColor(colorSpace: colorSpace, components: [red, green, blue, alpha])!
    }

    static func ns(_ hex: UInt32, alpha: CGFloat = 1) -> NSColor {
        let red = CGFloat((hex >> 16) & 0xFF) / 255
        let green = CGFloat((hex >> 8) & 0xFF) / 255
        let blue = CGFloat(hex & 0xFF) / 255
        return NSColor(srgbRed: red, green: green, blue: blue, alpha: alpha)
    }

    static func css(_ hex: UInt32) -> String {
        String(format: "#%06X", hex)
    }
}

enum IconDesign {
    static let canvas: CGFloat = 1024
    static let squircleRect = CGRect(x: 92, y: 92, width: 840, height: 840)
    static let squircleExponent: CGFloat = 4.2
    static let squircleSegmentCount = 360
    static let bracketInset: CGFloat = 282
    static let bracketArm: CGFloat = 150
    static let bracketLineWidth: CGFloat = 38
    static let bracketGlowWidth: CGFloat = 76
    static let center = CGPoint(x: 512, y: 512)
    static let ringRadius: CGFloat = 92
    static let ringLineWidth: CGFloat = 18
    static let dotRadius: CGFloat = 30
    static let coreGlowRadius: CGFloat = 232
}

enum SocialDesign {
    static let width: CGFloat = 1280
    static let height: CGFloat = 640
    static let logoRect = CGRect(x: 96, y: 82, width: 152, height: 152)
    static let titleBaseline: CGFloat = 344
    static let taglineBaseline: CGFloat = 398
    static let chipsTop: CGFloat = 432
    static let chipHeight: CGFloat = 46
    static let chipsStartX: CGFloat = 96
    static let chipGap: CGFloat = 12
    static let footerBaseline: CGFloat = 576
    static let cardRect = CGRect(x: 836, y: 96, width: 368, height: 448)
    static let cardContentLeft: CGFloat = 864
    static let cardContentRight: CGFloat = 1176
    static let cardHeaderLogoRect = CGRect(x: 864, y: 114, width: 26, height: 26)
    static let cardHeaderBaseline: CGFloat = 136
    static let cardDividerY: CGFloat = 160
    static let cardRowsTop: CGFloat = 178
    static let cardRowHeight: CGFloat = 86
    static let cardButtonRect = CGRect(x: 864, y: 470, width: 170, height: 38)
    static let logoScale = logoRect.width / IconDesign.canvas

    static var bodyFontFamily: String {
        "-apple-system, BlinkMacSystemFont, 'SF Pro Display', 'Helvetica Neue', Arial, sans-serif"
    }

    static let monoFontFamily = "ui-monospace, SFMono-Regular, Menlo, Consolas, monospace"
}

struct SocialChipLayout {
    let label: String
    let accent: UInt32
    let frame: CGRect
}

struct WatcherRowDesign {
    let glyph: String
    let glyphColor: UInt32
    let iconBackground: UInt32
    let name: String
    let snippet: String
    let statusColor: UInt32
}

let socialChips: [SocialChipLayout] = {
    let font = NSFont.systemFont(ofSize: 18, weight: .medium)
    let items: [(String, UInt32)] = [
        ("Window-locked", Palette.accentCyan),
        ("100% on-device", Palette.green),
        ("Zero idle CPU", Palette.accentIndigo)
    ]

    var x = SocialDesign.chipsStartX
    var layouts: [SocialChipLayout] = []

    for (label, accent) in items {
        let textWidth = measureTextWidth(label, font: font)
        let width = max(156, ceil(textWidth + 52))
        let frame = CGRect(x: x, y: SocialDesign.chipsTop, width: width, height: SocialDesign.chipHeight)
        layouts.append(SocialChipLayout(label: label, accent: accent, frame: frame))
        x += width + SocialDesign.chipGap
    }

    return layouts
}()

let watcherRows: [WatcherRowDesign] = [
    WatcherRowDesign(
        glyph: ">_",
        glyphColor: Palette.accentCyan,
        iconBackground: Palette.terminalBackground,
        name: "Terminal",
        snippet: "Build finished in 42s",
        statusColor: Palette.green
    ),
    WatcherRowDesign(
        glyph: "D",
        glyphColor: Palette.dockerGlyph,
        iconBackground: Palette.dockerBackground,
        name: "Docker",
        snippet: "Pulling layer 8/12…",
        statusColor: Palette.accentCyan
    ),
    WatcherRowDesign(
        glyph: "S",
        glyphColor: Palette.browserGlyph,
        iconBackground: Palette.browserBackground,
        name: "Safari",
        snippet: "Queue position: 3",
        statusColor: Palette.amber
    )
]

// MARK: - Geometry helpers

func squirclePoints(in rect: CGRect, exponent: CGFloat, count: Int) -> [CGPoint] {
    let centerX = rect.midX
    let centerY = rect.midY
    let radiusX = rect.width / 2
    let radiusY = rect.height / 2
    let power = 2 / exponent

    return (0..<count).map { index in
        let angle = CGFloat(index) / CGFloat(count) * 2 * .pi
        let cosine = cos(angle)
        let sine = sin(angle)
        let x = centerX + radiusX * pow(abs(cosine), power) * (cosine >= 0 ? 1 : -1)
        let y = centerY + radiusY * pow(abs(sine), power) * (sine >= 0 ? 1 : -1)
        return CGPoint(x: x, y: y)
    }
}

func path(from points: [CGPoint]) -> CGPath {
    let path = CGMutablePath()
    guard let first = points.first else {
        return path
    }

    path.move(to: first)
    for point in points.dropFirst() {
        path.addLine(to: point)
    }
    path.closeSubpath()
    return path
}

func svgPathData(from points: [CGPoint]) -> String {
    guard let first = points.first else {
        return ""
    }

    var commands = ["M \(svgNumber(first.x)) \(svgNumber(first.y))"]
    for point in points.dropFirst() {
        commands.append("L \(svgNumber(point.x)) \(svgNumber(point.y))")
    }
    commands.append("Z")
    return commands.joined(separator: " ")
}

func svgPathData(from sequences: [[CGPoint]]) -> String {
    sequences.map { points in
        guard let first = points.first else {
            return ""
        }
        var commands = ["M \(svgNumber(first.x)) \(svgNumber(first.y))"]
        for point in points.dropFirst() {
            commands.append("L \(svgNumber(point.x)) \(svgNumber(point.y))")
        }
        return commands.joined(separator: " ")
    }
    .filter { !$0.isEmpty }
    .joined(separator: " ")
}

func iconBracketSequences() -> [[CGPoint]] {
    let canvas = IconDesign.canvas
    let inset = IconDesign.bracketInset
    let arm = IconDesign.bracketArm
    let far = canvas - inset

    return [
        [CGPoint(x: inset + arm, y: inset), CGPoint(x: inset, y: inset), CGPoint(x: inset, y: inset + arm)],
        [CGPoint(x: far - arm, y: inset), CGPoint(x: far, y: inset), CGPoint(x: far, y: inset + arm)],
        [CGPoint(x: inset + arm, y: far), CGPoint(x: inset, y: far), CGPoint(x: inset, y: far - arm)],
        [CGPoint(x: far - arm, y: far), CGPoint(x: far, y: far), CGPoint(x: far, y: far - arm)]
    ]
}

func iconBracketPath() -> CGPath {
    let path = CGMutablePath()
    for sequence in iconBracketSequences() {
        guard let first = sequence.first else {
            continue
        }
        path.move(to: first)
        for point in sequence.dropFirst() {
            path.addLine(to: point)
        }
    }
    return path
}

func cornerBracketSequences(
    width: CGFloat,
    height: CGFloat,
    inset: CGFloat,
    arm: CGFloat
) -> [[CGPoint]] {
    [
        [CGPoint(x: inset + arm, y: inset), CGPoint(x: inset, y: inset), CGPoint(x: inset, y: inset + arm)],
        [CGPoint(x: width - inset - arm, y: inset), CGPoint(x: width - inset, y: inset), CGPoint(x: width - inset, y: inset + arm)],
        [CGPoint(x: inset + arm, y: height - inset), CGPoint(x: inset, y: height - inset), CGPoint(x: inset, y: height - inset - arm)],
        [CGPoint(x: width - inset - arm, y: height - inset), CGPoint(x: width - inset, y: height - inset), CGPoint(x: width - inset, y: height - inset - arm)]
    ]
}

func svgNumber(_ value: CGFloat) -> String {
    if abs(value.rounded() - value) < 0.0001 {
        return String(format: "%.0f", value)
    }
    return String(format: "%.3f", value)
}

func withAlpha(_ color: CGColor, _ alpha: CGFloat) -> CGColor {
    color.copy(alpha: alpha) ?? color
}

func xmlEscape(_ text: String) -> String {
    text
        .replacingOccurrences(of: "&", with: "&amp;")
        .replacingOccurrences(of: "<", with: "&lt;")
        .replacingOccurrences(of: ">", with: "&gt;")
        .replacingOccurrences(of: "\"", with: "&quot;")
}

func cgPoint(_ point: CGPoint, canvasHeight: CGFloat) -> CGPoint {
    CGPoint(x: point.x, y: canvasHeight - point.y)
}

func cgRect(_ rect: CGRect, canvasHeight: CGFloat) -> CGRect {
    CGRect(x: rect.minX, y: canvasHeight - rect.maxY, width: rect.width, height: rect.height)
}

// MARK: - Bitmap and file helpers

func makeBitmapContext(width: Int, height: Int) -> CGContext? {
    guard width > 0, height > 0 else {
        return nil
    }

    let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
    let bitmapInfo = CGBitmapInfo.byteOrder32Big.rawValue
        | CGImageAlphaInfo.premultipliedLast.rawValue

    guard let context = CGContext(
        data: nil,
        width: width,
        height: height,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: colorSpace,
        bitmapInfo: bitmapInfo
    ) else {
        return nil
    }

    context.clear(CGRect(x: 0, y: 0, width: width, height: height))
    context.setAllowsAntialiasing(true)
    context.setShouldAntialias(true)
    context.interpolationQuality = .high
    return context
}

func makeGradient(colors: [CGColor], locations: [CGFloat]) -> CGGradient {
    let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
    return CGGradient(
        colorsSpace: colorSpace,
        colors: colors as CFArray,
        locations: locations
    )!
}

func fillRoundedRect(
    _ context: CGContext,
    rect: CGRect,
    radius: CGFloat,
    fill: CGColor,
    canvasHeight: CGFloat
) {
    let converted = cgRect(rect, canvasHeight: canvasHeight)
    let corner = min(radius, min(converted.width, converted.height) / 2)
    let path = CGPath(
        roundedRect: converted,
        cornerWidth: corner,
        cornerHeight: corner,
        transform: nil
    )
    context.addPath(path)
    context.setFillColor(fill)
    context.fillPath()
}

func strokeRoundedRect(
    _ context: CGContext,
    rect: CGRect,
    radius: CGFloat,
    stroke: CGColor,
    lineWidth: CGFloat,
    canvasHeight: CGFloat
) {
    let converted = cgRect(rect, canvasHeight: canvasHeight)
    let corner = min(radius, min(converted.width, converted.height) / 2)
    let path = CGPath(
        roundedRect: converted,
        cornerWidth: corner,
        cornerHeight: corner,
        transform: nil
    )
    context.addPath(path)
    context.setStrokeColor(stroke)
    context.setLineWidth(lineWidth)
    context.strokePath()
}

func fillCircle(
    _ context: CGContext,
    center: CGPoint,
    radius: CGFloat,
    fill: CGColor,
    canvasHeight: CGFloat
) {
    let converted = cgPoint(center, canvasHeight: canvasHeight)
    context.addEllipse(in: CGRect(
        x: converted.x - radius,
        y: converted.y - radius,
        width: radius * 2,
        height: radius * 2
    ))
    context.setFillColor(fill)
    context.fillPath()
}

func strokeCircle(
    _ context: CGContext,
    center: CGPoint,
    radius: CGFloat,
    stroke: CGColor,
    lineWidth: CGFloat,
    canvasHeight: CGFloat
) {
    let converted = cgPoint(center, canvasHeight: canvasHeight)
    context.addEllipse(in: CGRect(
        x: converted.x - radius,
        y: converted.y - radius,
        width: radius * 2,
        height: radius * 2
    ))
    context.setStrokeColor(stroke)
    context.setLineWidth(lineWidth)
    context.strokePath()
}

func strokePolyline(
    _ context: CGContext,
    points: [CGPoint],
    color: CGColor,
    lineWidth: CGFloat,
    canvasHeight: CGFloat
) {
    guard let first = points.first else {
        return
    }

    context.saveGState()
    context.setStrokeColor(color)
    context.setLineWidth(lineWidth)
    context.setLineCap(.round)
    context.setLineJoin(.round)
    context.move(to: cgPoint(first, canvasHeight: canvasHeight))
    for point in points.dropFirst() {
        context.addLine(to: cgPoint(point, canvasHeight: canvasHeight))
    }
    context.strokePath()
    context.restoreGState()
}

func drawRadialGlow(
    _ context: CGContext,
    center: CGPoint,
    radius: CGFloat,
    color: CGColor,
    opacity: CGFloat,
    canvasHeight: CGFloat
) {
    let clear = withAlpha(color, 0)
    let gradient = makeGradient(
        colors: [withAlpha(color, opacity), clear],
        locations: [0, 1]
    )
    let converted = cgPoint(center, canvasHeight: canvasHeight)
    context.drawRadialGradient(
        gradient,
        startCenter: converted,
        startRadius: 0,
        endCenter: converted,
        endRadius: radius,
        options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
    )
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
        throw AssetGenerationError.imageEncoding(url)
    }

    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination) else {
        throw AssetGenerationError.imageEncoding(url)
    }
}

func writeText(_ text: String, to url: URL) throws {
    try fileManager.createDirectory(
        at: url.deletingLastPathComponent(),
        withIntermediateDirectories: true
    )
    guard let data = text.data(using: .utf8) else {
        throw AssetGenerationError.textEncoding(url)
    }
    try data.write(to: url, options: .atomic)
}

func writeJSON(_ object: Any, to url: URL) throws {
    let data = try JSONSerialization.data(
        withJSONObject: object,
        options: [.prettyPrinted, .sortedKeys]
    )
    let text = String(decoding: data, as: UTF8.self) + "\n"
    try writeText(text, to: url)
}

// MARK: - Text helpers

enum TextAlignment {
    case left
    case center
    case right
}

struct PreparedText {
    let line: CTLine
    let width: CGFloat
    let ascent: CGFloat
    let descent: CGFloat
}

func prepareText(
    _ text: String,
    font: NSFont,
    color: NSColor,
    tracking: CGFloat = 0
) -> PreparedText {
    var attributes: [NSAttributedString.Key: Any] = [
        NSAttributedString.Key(kCTFontAttributeName as String): font as CTFont,
        NSAttributedString.Key(kCTForegroundColorAttributeName as String): color.cgColor
    ]

    if tracking != 0 {
        attributes[NSAttributedString.Key(kCTKernAttributeName as String)] = NSNumber(value: Double(tracking))
    }

    let attributed = NSAttributedString(string: text, attributes: attributes)
    let line = CTLineCreateWithAttributedString(attributed)
    var ascent: CGFloat = 0
    var descent: CGFloat = 0
    var leading: CGFloat = 0
    let width = CGFloat(CTLineGetTypographicBounds(line, &ascent, &descent, &leading))

    return PreparedText(line: line, width: width, ascent: ascent, descent: descent)
}

func measureTextWidth(
    _ text: String,
    font: NSFont,
    tracking: CGFloat = 0
) -> CGFloat {
    prepareText(text, font: font, color: .white, tracking: tracking).width
}

func draw(
    _ text: PreparedText,
    in context: CGContext,
    x: CGFloat,
    baselineTop: CGFloat,
    canvasHeight: CGFloat,
    alignment: TextAlignment = .left
) {
    let drawX: CGFloat
    switch alignment {
    case .left:
        drawX = x
    case .center:
        drawX = x - text.width / 2
    case .right:
        drawX = x - text.width
    }

    context.saveGState()
    context.textMatrix = .identity
    context.textPosition = CGPoint(x: drawX, y: canvasHeight - baselineTop)
    CTLineDraw(text.line, context)
    context.restoreGState()
}

func centeredBaseline(for text: PreparedText, in rect: CGRect) -> CGFloat {
    rect.midY + (text.ascent - text.descent) / 2
}

// MARK: - App icon rendering

func drawAppIcon(in context: CGContext) {
    let squircle = path(from: squirclePoints(
        in: IconDesign.squircleRect,
        exponent: IconDesign.squircleExponent,
        count: IconDesign.squircleSegmentCount
    ))

    context.saveGState()
    context.addPath(squircle)
    context.clip()

    let baseGradient = makeGradient(
        colors: [
            Palette.cg(Palette.baseTop),
            Palette.cg(Palette.baseMid),
            Palette.cg(Palette.baseBottom)
        ],
        locations: [0, 0.55, 1]
    )
    context.drawLinearGradient(
        baseGradient,
        start: CGPoint(x: 512, y: IconDesign.squircleRect.minY),
        end: CGPoint(x: 512, y: IconDesign.squircleRect.maxY),
        options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
    )

    let ambient = makeGradient(
        colors: [
            withAlpha(Palette.cg(Palette.accentCyan), 0.19),
            withAlpha(Palette.cg(Palette.accentCyan), 0)
        ],
        locations: [0, 1]
    )
    context.drawRadialGradient(
        ambient,
        startCenter: CGPoint(x: 512, y: 430),
        startRadius: 0,
        endCenter: CGPoint(x: 512, y: 430),
        endRadius: 400,
        options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
    )

    let specular = makeGradient(
        colors: [
            withAlpha(Palette.cg(0xFFFFFF), 0.16),
            withAlpha(Palette.cg(0xFFFFFF), 0)
        ],
        locations: [0, 1]
    )
    context.drawLinearGradient(
        specular,
        start: CGPoint(x: 512, y: 94),
        end: CGPoint(x: 512, y: 590),
        options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
    )

    let lowerShade = makeGradient(
        colors: [
            withAlpha(Palette.cg(0x000000), 0.28),
            withAlpha(Palette.cg(0x000000), 0)
        ],
        locations: [0, 1]
    )
    context.drawLinearGradient(
        lowerShade,
        start: CGPoint(x: 512, y: 932),
        end: CGPoint(x: 512, y: 640),
        options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
    )

    context.restoreGState()

    context.addPath(squircle)
    context.setStrokeColor(withAlpha(Palette.cg(0xFFFFFF), 0.10))
    context.setLineWidth(2.5)
    context.strokePath()

    let coreGlow = makeGradient(
        colors: [
            withAlpha(Palette.cg(Palette.accentCyan), 0.34),
            withAlpha(Palette.cg(Palette.accentCyan), 0)
        ],
        locations: [0, 1]
    )
    context.drawRadialGradient(
        coreGlow,
        startCenter: IconDesign.center,
        startRadius: 0,
        endCenter: IconDesign.center,
        endRadius: IconDesign.coreGlowRadius,
        options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
    )

    let brackets = iconBracketPath()

    context.saveGState()
    context.addPath(brackets)
    context.setLineWidth(IconDesign.bracketGlowWidth)
    context.setLineCap(.round)
    context.setLineJoin(.round)
    context.setStrokeColor(withAlpha(Palette.cg(Palette.accentCyan), 0.20))
    context.strokePath()
    context.restoreGState()

    context.saveGState()
    context.addPath(brackets)
    context.setLineWidth(IconDesign.bracketLineWidth)
    context.setLineCap(.round)
    context.setLineJoin(.round)
    context.replacePathWithStrokedPath()
    context.clip()

    let accentGradient = makeGradient(
        colors: [
            Palette.cg(Palette.accentCyan),
            Palette.cg(Palette.accentBlue),
            Palette.cg(Palette.accentIndigo)
        ],
        locations: [0, 0.62, 1]
    )
    context.drawLinearGradient(
        accentGradient,
        start: CGPoint(x: IconDesign.bracketInset, y: IconDesign.bracketInset),
        end: CGPoint(
            x: IconDesign.canvas - IconDesign.bracketInset,
            y: IconDesign.canvas - IconDesign.bracketInset
        ),
        options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
    )
    context.restoreGState()

    context.addEllipse(in: CGRect(
        x: IconDesign.center.x - IconDesign.ringRadius,
        y: IconDesign.center.y - IconDesign.ringRadius,
        width: IconDesign.ringRadius * 2,
        height: IconDesign.ringRadius * 2
    ))
    context.setStrokeColor(withAlpha(Palette.cg(Palette.accentCyan), 0.78))
    context.setLineWidth(IconDesign.ringLineWidth)
    context.strokePath()

    context.addEllipse(in: CGRect(
        x: IconDesign.center.x - IconDesign.dotRadius,
        y: IconDesign.center.y - IconDesign.dotRadius,
        width: IconDesign.dotRadius * 2,
        height: IconDesign.dotRadius * 2
    ))
    context.setFillColor(Palette.cg(Palette.ink))
    context.fillPath()
}

func renderAppIcon(pixelSize: Int) -> CGImage? {
    guard let context = makeBitmapContext(width: pixelSize, height: pixelSize) else {
        return nil
    }

    let scale = CGFloat(pixelSize) / IconDesign.canvas
    context.saveGState()
    context.scaleBy(x: scale, y: scale)
    context.translateBy(x: 0, y: IconDesign.canvas)
    context.scaleBy(x: 1, y: -1)
    drawAppIcon(in: context)
    context.restoreGState()

    return context.makeImage()
}

// MARK: - App icon SVG

func iconSVGDefinitions(prefix: String) -> String {
    let squircleData = svgPathData(from: squirclePoints(
        in: IconDesign.squircleRect,
        exponent: IconDesign.squircleExponent,
        count: IconDesign.squircleSegmentCount
    ))

    return """
    <defs>
      <linearGradient id="\(prefix)-base" x1="512" y1="92" x2="512" y2="932" gradientUnits="userSpaceOnUse">
        <stop offset="0" stop-color="\(Palette.css(Palette.baseTop))"/>
        <stop offset="0.55" stop-color="\(Palette.css(Palette.baseMid))"/>
        <stop offset="1" stop-color="\(Palette.css(Palette.baseBottom))"/>
      </linearGradient>
      <radialGradient id="\(prefix)-ambient" cx="512" cy="430" r="400" gradientUnits="userSpaceOnUse">
        <stop offset="0" stop-color="\(Palette.css(Palette.accentCyan))" stop-opacity="0.19"/>
        <stop offset="1" stop-color="\(Palette.css(Palette.accentCyan))" stop-opacity="0"/>
      </radialGradient>
      <linearGradient id="\(prefix)-specular" x1="512" y1="94" x2="512" y2="590" gradientUnits="userSpaceOnUse">
        <stop offset="0" stop-color="#FFFFFF" stop-opacity="0.16"/>
        <stop offset="1" stop-color="#FFFFFF" stop-opacity="0"/>
      </linearGradient>
      <linearGradient id="\(prefix)-accent" x1="282" y1="282" x2="742" y2="742" gradientUnits="userSpaceOnUse">
        <stop offset="0" stop-color="\(Palette.css(Palette.accentCyan))"/>
        <stop offset="0.62" stop-color="\(Palette.css(Palette.accentBlue))"/>
        <stop offset="1" stop-color="\(Palette.css(Palette.accentIndigo))"/>
      </linearGradient>
      <radialGradient id="\(prefix)-core" cx="512" cy="512" r="232" gradientUnits="userSpaceOnUse">
        <stop offset="0" stop-color="\(Palette.css(Palette.accentCyan))" stop-opacity="0.34"/>
        <stop offset="1" stop-color="\(Palette.css(Palette.accentCyan))" stop-opacity="0"/>
      </radialGradient>
      <filter id="\(prefix)-glow" x="-35%" y="-35%" width="170%" height="170%">
        <feGaussianBlur stdDeviation="16"/>
      </filter>
      <path id="\(prefix)-squircle" d="\(squircleData)"/>
    </defs>
    """
}

func iconSVGArt(prefix: String) -> String {
    let bracketData = svgPathData(from: iconBracketSequences())

    return """
    <g>
      <use href="#\(prefix)-squircle" fill="url(#\(prefix)-base)"/>
      <use href="#\(prefix)-squircle" fill="url(#\(prefix)-ambient)"/>
      <use href="#\(prefix)-squircle" fill="url(#\(prefix)-specular)"/>
      <use href="#\(prefix)-squircle" fill="none" stroke="#FFFFFF" stroke-opacity="0.10" stroke-width="2.5"/>
      <circle cx="512" cy="512" r="232" fill="url(#\(prefix)-core)"/>
      <path d="\(bracketData)" fill="none" stroke="\(Palette.css(Palette.accentCyan))" stroke-opacity="0.20" stroke-width="76" stroke-linecap="round" stroke-linejoin="round" filter="url(#\(prefix)-glow)"/>
      <path d="\(bracketData)" fill="none" stroke="url(#\(prefix)-accent)" stroke-width="38" stroke-linecap="round" stroke-linejoin="round"/>
      <circle cx="512" cy="512" r="92" fill="none" stroke="\(Palette.css(Palette.accentCyan))" stroke-opacity="0.78" stroke-width="18"/>
      <circle cx="512" cy="512" r="30" fill="\(Palette.css(Palette.ink))"/>
    </g>
    """
}

func standaloneLogoSVG() -> String {
    """
    <?xml version="1.0" encoding="UTF-8"?>
    <svg xmlns="http://www.w3.org/2000/svg" width="256" height="256" viewBox="0 0 1024 1024" role="img" aria-label="SightHook app icon">
    \(iconSVGDefinitions(prefix: "logo"))
    \(iconSVGArt(prefix: "logo"))
    </svg>
    """
}

// MARK: - Menu bar icons

enum MenuBarIconState: String, CaseIterable {
    case idle
    case watching
    case triggered
    case warning

    var displayName: String {
        switch self {
        case .idle:
            return "Idle"
        case .watching:
            return "Watching"
        case .triggered:
            return "Triggered"
        case .warning:
            return "Warning"
        }
    }
}

func drawMenuBarIcon(state: MenuBarIconState, in context: CGContext) {
    let ink = Palette.cg(0x000000)
    let canvas: CGFloat = 18
    let inset: CGFloat = 2.35
    let arm: CGFloat = 3.2
    let center = CGPoint(x: canvas / 2, y: canvas / 2)

    context.setStrokeColor(ink)
    context.setFillColor(ink)
    context.setLineCap(.round)
    context.setLineJoin(.round)

    if state == .warning {
        let triangle = CGMutablePath()
        triangle.move(to: CGPoint(x: 9, y: 2.1))
        triangle.addLine(to: CGPoint(x: 15.8, y: 15.0))
        triangle.addLine(to: CGPoint(x: 2.2, y: 15.0))
        triangle.closeSubpath()
        context.addPath(triangle)
        context.setLineWidth(1.25)
        context.strokePath()

        context.setLineWidth(1.45)
        context.move(to: CGPoint(x: 9, y: 6.6))
        context.addLine(to: CGPoint(x: 9, y: 10.3))
        context.strokePath()

        context.addEllipse(in: CGRect(x: 8.15, y: 12.0, width: 1.7, height: 1.7))
        context.fillPath()
        return
    }

    let bracketPath = CGMutablePath()
    let far = canvas - inset
    let sequences = [
        [CGPoint(x: inset + arm, y: inset), CGPoint(x: inset, y: inset), CGPoint(x: inset, y: inset + arm)],
        [CGPoint(x: far - arm, y: inset), CGPoint(x: far, y: inset), CGPoint(x: far, y: inset + arm)],
        [CGPoint(x: inset + arm, y: far), CGPoint(x: inset, y: far), CGPoint(x: inset, y: far - arm)],
        [CGPoint(x: far - arm, y: far), CGPoint(x: far, y: far), CGPoint(x: far, y: far - arm)]
    ]

    for sequence in sequences {
        guard let first = sequence.first else {
            continue
        }
        bracketPath.move(to: first)
        for point in sequence.dropFirst() {
            bracketPath.addLine(to: point)
        }
    }

    context.addPath(bracketPath)
    context.setLineWidth(1.35)
    context.strokePath()

    switch state {
    case .idle:
        context.addEllipse(in: CGRect(x: center.x - 2.25, y: center.y - 2.25, width: 4.5, height: 4.5))
        context.setLineWidth(1.25)
        context.strokePath()
    case .watching:
        context.addEllipse(in: CGRect(x: center.x - 2.5, y: center.y - 2.5, width: 5, height: 5))
        context.fillPath()
    case .triggered:
        context.setLineWidth(1.55)
        context.move(to: CGPoint(x: 9, y: 5.4))
        context.addLine(to: CGPoint(x: 9, y: 9.5))
        context.strokePath()
        context.addEllipse(in: CGRect(x: 8.2, y: 11.1, width: 1.6, height: 1.6))
        context.fillPath()
    case .warning:
        break
    }
}

func renderMenuBarIcon(state: MenuBarIconState, pixelSize: Int) -> CGImage? {
    guard let context = makeBitmapContext(width: pixelSize, height: pixelSize) else {
        return nil
    }

    let scale = CGFloat(pixelSize) / 18
    context.saveGState()
    context.scaleBy(x: scale, y: scale)
    context.translateBy(x: 0, y: 18)
    context.scaleBy(x: 1, y: -1)
    drawMenuBarIcon(state: state, in: context)
    context.restoreGState()

    return context.makeImage()
}

// MARK: - Social preview rendering

let socialTaglineFont = NSFont.systemFont(ofSize: 30, weight: .regular)
let socialChipFont = NSFont.systemFont(ofSize: 18, weight: .medium)
let socialCardTitleFont = NSFont.systemFont(ofSize: 18, weight: .semibold)
let socialCardMetaFont = NSFont.systemFont(ofSize: 13, weight: .medium)
let socialRowNameFont = NSFont.systemFont(ofSize: 16, weight: .semibold)
let socialRowSnippetFont = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
let socialRowGlyphFont = NSFont.monospacedSystemFont(ofSize: 13, weight: .semibold)
let socialButtonFont = NSFont.systemFont(ofSize: 13.5, weight: .semibold)
let socialButtonMetaFont = NSFont.systemFont(ofSize: 11.5, weight: .regular)

func renderSocialPreview(logo: CGImage) -> CGImage? {
    let width = Int(SocialDesign.width)
    let height = Int(SocialDesign.height)
    guard let context = makeBitmapContext(width: width, height: height) else {
        return nil
    }

    let canvasHeight = SocialDesign.height

    let backgroundGradient = makeGradient(
        colors: [
            Palette.cg(Palette.backgroundTop),
            Palette.cg(Palette.backgroundMid),
            Palette.cg(Palette.backgroundBottom)
        ],
        locations: [0, 0.56, 1]
    )
    context.drawLinearGradient(
        backgroundGradient,
        start: cgPoint(CGPoint(x: 0, y: 0), canvasHeight: canvasHeight),
        end: cgPoint(CGPoint(x: SocialDesign.width, y: SocialDesign.height), canvasHeight: canvasHeight),
        options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
    )

    drawRadialGlow(
        context,
        center: CGPoint(x: 1040, y: 150),
        radius: 640,
        color: Palette.cg(Palette.accentCyan),
        opacity: 0.12,
        canvasHeight: canvasHeight
    )
    drawRadialGlow(
        context,
        center: CGPoint(x: 110, y: 620),
        radius: 560,
        color: Palette.cg(Palette.accentIndigo),
        opacity: 0.10,
        canvasHeight: canvasHeight
    )
    drawRadialGlow(
        context,
        center: CGPoint(x: 172, y: 158),
        radius: 200,
        color: Palette.cg(Palette.accentCyan),
        opacity: 0.16,
        canvasHeight: canvasHeight
    )

    context.saveGState()
    context.setStrokeColor(withAlpha(Palette.cg(0xFFFFFF), 0.018))
    context.setLineWidth(1)
    var x: CGFloat = 0
    while x <= SocialDesign.width {
        context.move(to: CGPoint(x: x, y: 0))
        context.addLine(to: CGPoint(x: x, y: canvasHeight))
        x += 64
    }
    var y: CGFloat = 0
    while y <= SocialDesign.height {
        context.move(to: CGPoint(x: 0, y: y))
        context.addLine(to: CGPoint(x: SocialDesign.width, y: y))
        y += 64
    }
    context.strokePath()
    context.restoreGState()

    for sequence in cornerBracketSequences(
        width: SocialDesign.width,
        height: SocialDesign.height,
        inset: 44,
        arm: 64
    ) {
        strokePolyline(
            context,
            points: sequence,
            color: withAlpha(Palette.cg(0xFFFFFF), 0.055),
            lineWidth: 2.5,
            canvasHeight: canvasHeight
        )
    }

    context.draw(logo, in: cgRect(SocialDesign.logoRect, canvasHeight: canvasHeight))

    let titleFont = NSFont.systemFont(ofSize: 96, weight: .semibold)
    let title = prepareText("SightHook", font: titleFont, color: Palette.ns(Palette.ink), tracking: -2.5)
    draw(title, in: context, x: 96, baselineTop: SocialDesign.titleBaseline, canvasHeight: canvasHeight)

    let taglineBase = prepareText(
        "Watch any window. React to ",
        font: socialTaglineFont,
        color: Palette.ns(Palette.secondaryText)
    )
    let taglineAccent = prepareText(
        "any text.",
        font: socialTaglineFont,
        color: Palette.ns(Palette.accentCyan)
    )
    draw(taglineBase, in: context, x: 96, baselineTop: SocialDesign.taglineBaseline, canvasHeight: canvasHeight)
    draw(
        taglineAccent,
        in: context,
        x: 96 + taglineBase.width,
        baselineTop: SocialDesign.taglineBaseline,
        canvasHeight: canvasHeight
    )

    for chip in socialChips {
        fillRoundedRect(
            context,
            rect: chip.frame,
            radius: SocialDesign.chipHeight / 2,
            fill: withAlpha(Palette.cg(0xFFFFFF), 0.055),
            canvasHeight: canvasHeight
        )
        strokeRoundedRect(
            context,
            rect: chip.frame,
            radius: SocialDesign.chipHeight / 2,
            stroke: withAlpha(Palette.cg(0xFFFFFF), 0.10),
            lineWidth: 1,
            canvasHeight: canvasHeight
        )
        fillCircle(
            context,
            center: CGPoint(x: chip.frame.minX + 16, y: chip.frame.midY),
            radius: 3.5,
            fill: Palette.cg(chip.accent),
            canvasHeight: canvasHeight
        )

        let label = prepareText(
            chip.label,
            font: socialChipFont,
            color: Palette.ns(Palette.ink, alpha: 0.92)
        )
        draw(
            label,
            in: context,
            x: chip.frame.minX + 30,
            baselineTop: centeredBaseline(for: label, in: chip.frame),
            canvasHeight: canvasHeight
        )
    }

    let footer = prepareText(
        "macOS 14+   ·   Menu bar native   ·   MPL-2.0",
        font: NSFont.systemFont(ofSize: 16, weight: .medium),
        color: Palette.ns(Palette.tertiaryText)
    )
    draw(footer, in: context, x: 96, baselineTop: SocialDesign.footerBaseline, canvasHeight: canvasHeight)

    let cardRect = SocialDesign.cardRect

    context.saveGState()
    context.setShadow(
        offset: CGSize(width: 0, height: -18),
        blur: 38,
        color: withAlpha(Palette.cg(0x000000), 0.52)
    )
    fillRoundedRect(
        context,
        rect: cardRect,
        radius: 26,
        fill: Palette.cg(Palette.card, alpha: 0.97),
        canvasHeight: canvasHeight
    )
    context.restoreGState()

    strokeRoundedRect(
        context,
        rect: cardRect,
        radius: 26,
        stroke: withAlpha(Palette.cg(0xFFFFFF), 0.09),
        lineWidth: 1,
        canvasHeight: canvasHeight
    )

    context.draw(
        logo,
        in: cgRect(SocialDesign.cardHeaderLogoRect, canvasHeight: canvasHeight)
    )

    let cardTitle = prepareText(
        "SightHook",
        font: socialCardTitleFont,
        color: Palette.ns(Palette.ink)
    )
    draw(
        cardTitle,
        in: context,
        x: 900,
        baselineTop: SocialDesign.cardHeaderBaseline,
        canvasHeight: canvasHeight
    )

    let watcherCount = prepareText(
        "3 watchers",
        font: socialCardMetaFont,
        color: Palette.ns(Palette.tertiaryText)
    )
    draw(
        watcherCount,
        in: context,
        x: SocialDesign.cardContentRight,
        baselineTop: SocialDesign.cardHeaderBaseline,
        canvasHeight: canvasHeight,
        alignment: .right
    )

    context.saveGState()
    context.setStrokeColor(withAlpha(Palette.cg(0xFFFFFF), 0.07))
    context.setLineWidth(1)
    context.move(to: cgPoint(CGPoint(x: 864, y: SocialDesign.cardDividerY), canvasHeight: canvasHeight))
    context.addLine(to: cgPoint(CGPoint(x: 1176, y: SocialDesign.cardDividerY), canvasHeight: canvasHeight))
    context.strokePath()
    context.restoreGState()

    for (index, row) in watcherRows.enumerated() {
        let rowTop = SocialDesign.cardRowsTop + CGFloat(index) * SocialDesign.cardRowHeight
        let iconRect = CGRect(x: 864, y: rowTop + 8, width: 38, height: 38)

        fillRoundedRect(
            context,
            rect: iconRect,
            radius: 11,
            fill: Palette.cg(row.iconBackground),
            canvasHeight: canvasHeight
        )
        strokeRoundedRect(
            context,
            rect: iconRect,
            radius: 11,
            stroke: withAlpha(Palette.cg(0xFFFFFF), 0.06),
            lineWidth: 1,
            canvasHeight: canvasHeight
        )

        let glyph = prepareText(
            row.glyph,
            font: socialRowGlyphFont,
            color: Palette.ns(row.glyphColor)
        )
        draw(
            glyph,
            in: context,
            x: iconRect.midX,
            baselineTop: centeredBaseline(for: glyph, in: iconRect),
            canvasHeight: canvasHeight,
            alignment: .center
        )

        let name = prepareText(
            row.name,
            font: socialRowNameFont,
            color: Palette.ns(Palette.ink)
        )
        draw(
            name,
            in: context,
            x: 914,
            baselineTop: rowTop + 26,
            canvasHeight: canvasHeight
        )

        let snippet = prepareText(
            row.snippet,
            font: socialRowSnippetFont,
            color: Palette.ns(Palette.snippetText)
        )
        draw(
            snippet,
            in: context,
            x: 914,
            baselineTop: rowTop + 48,
            canvasHeight: canvasHeight
        )

        fillCircle(
            context,
            center: CGPoint(x: 1167, y: rowTop + 25),
            radius: 8,
            fill: withAlpha(Palette.cg(row.statusColor), 0.16),
            canvasHeight: canvasHeight
        )
        fillCircle(
            context,
            center: CGPoint(x: 1167, y: rowTop + 25),
            radius: 4.5,
            fill: Palette.cg(row.statusColor),
            canvasHeight: canvasHeight
        )

        if index < watcherRows.count - 1 {
            context.saveGState()
            context.setStrokeColor(withAlpha(Palette.cg(0xFFFFFF), 0.045))
            context.setLineWidth(1)
            context.move(to: cgPoint(CGPoint(x: 914, y: rowTop + 76), canvasHeight: canvasHeight))
            context.addLine(to: cgPoint(CGPoint(x: 1176, y: rowTop + 76), canvasHeight: canvasHeight))
            context.strokePath()
            context.restoreGState()
        }
    }

    let buttonRect = SocialDesign.cardButtonRect
    fillRoundedRect(
        context,
        rect: buttonRect,
        radius: 12,
        fill: withAlpha(Palette.cg(Palette.accentCyan), 0.10),
        canvasHeight: canvasHeight
    )
    strokeRoundedRect(
        context,
        rect: buttonRect,
        radius: 12,
        stroke: withAlpha(Palette.cg(Palette.accentCyan), 0.24),
        lineWidth: 1,
        canvasHeight: canvasHeight
    )

    let buttonText = prepareText(
        "+  New Watcher",
        font: socialButtonFont,
        color: Palette.ns(Palette.accentCyan)
    )
    draw(
        buttonText,
        in: context,
        x: buttonRect.minX + 16,
        baselineTop: buttonRect.midY + (buttonText.ascent - buttonText.descent) / 2,
        canvasHeight: canvasHeight
    )

    let buttonMeta = prepareText(
        "on-device",
        font: socialButtonMetaFont,
        color: Palette.ns(Palette.tertiaryText)
    )
    draw(
        buttonMeta,
        in: context,
        x: SocialDesign.cardContentRight,
        baselineTop: buttonRect.midY + (buttonMeta.ascent - buttonMeta.descent) / 2,
        canvasHeight: canvasHeight,
        alignment: .right
    )

    return context.makeImage()
}

func svgText(
    _ text: String,
    x: CGFloat,
    baseline: CGFloat,
    size: CGFloat,
    weight: Int = 400,
    fill: UInt32,
    tracking: CGFloat? = nil,
    anchor: String = "start",
    family: String = SocialDesign.bodyFontFamily
) -> String {
    var attributes = [
        "x=\"\(svgNumber(x))\"",
        "y=\"\(svgNumber(baseline))\"",
        "font-family=\"\(family)\"",
        "font-size=\"\(svgNumber(size))\"",
        "font-weight=\"\(weight)\"",
        "fill=\"\(Palette.css(fill))\""
    ]

    if let tracking {
        attributes.append("letter-spacing=\"\(svgNumber(tracking))\"")
    }
    if anchor != "start" {
        attributes.append("text-anchor=\"\(anchor)\"")
    }

    return "<text \(attributes.joined(separator: " "))>\(xmlEscape(text))</text>"
}

func socialPreviewSVG() -> String {
    let width = SocialDesign.width
    let height = SocialDesign.height
    let bracketData = svgPathData(from: cornerBracketSequences(
        width: width,
        height: height,
        inset: 44,
        arm: 64
    ))

    var gridCommands: [String] = []
    var gridX: CGFloat = 0
    while gridX <= width {
        gridCommands.append("M \(svgNumber(gridX)) 0 V \(svgNumber(height))")
        gridX += 64
    }
    var gridY: CGFloat = 0
    while gridY <= height {
        gridCommands.append("M 0 \(svgNumber(gridY)) H \(svgNumber(width))")
        gridY += 64
    }

    let header: [String] = [
        "<rect width=\"\(svgNumber(width))\" height=\"\(svgNumber(height))\" fill=\"url(#social-bg)\"/>",
        "<rect width=\"\(svgNumber(width))\" height=\"\(svgNumber(height))\" fill=\"url(#social-glow-cyan)\"/>",
        "<rect width=\"\(svgNumber(width))\" height=\"\(svgNumber(height))\" fill=\"url(#social-glow-indigo)\"/>",
        "<circle cx=\"172\" cy=\"158\" r=\"200\" fill=\"url(#social-logo-glow)\"/>",
        "<path d=\"\(gridCommands.joined(separator: " "))\" stroke=\"#FFFFFF\" stroke-opacity=\"0.018\" stroke-width=\"1\"/>",
        "<path d=\"\(bracketData)\" fill=\"none\" stroke=\"#FFFFFF\" stroke-opacity=\"0.055\" stroke-width=\"2.5\" stroke-linecap=\"round\" stroke-linejoin=\"round\"/>",
        "<g transform=\"translate(96,82) scale(\(svgNumber(SocialDesign.logoScale)))\">\(iconSVGArt(prefix: "brand"))</g>",
        svgText("SightHook", x: 96, baseline: SocialDesign.titleBaseline, size: 96, weight: 600, fill: Palette.ink, tracking: -2.5),
        "<text x=\"96\" y=\"\(svgNumber(SocialDesign.taglineBaseline))\" font-family=\"\(SocialDesign.bodyFontFamily)\" font-size=\"30\" font-weight=\"400\" fill=\"\(Palette.css(Palette.secondaryText))\"><tspan>Watch any window. React to </tspan><tspan fill=\"\(Palette.css(Palette.accentCyan))\">any text.</tspan></text>"
    ]

    var chipsMarkup: [String] = []
    for chip in socialChips {
        let baseline = centeredBaseline(
            for: prepareText(chip.label, font: socialChipFont, color: .white),
            in: chip.frame
        )
        chipsMarkup.append("<rect x=\"\(svgNumber(chip.frame.minX))\" y=\"\(svgNumber(chip.frame.minY))\" width=\"\(svgNumber(chip.frame.width))\" height=\"\(svgNumber(chip.frame.height))\" rx=\"\(svgNumber(chip.frame.height / 2))\" fill=\"#FFFFFF\" fill-opacity=\"0.055\" stroke=\"#FFFFFF\" stroke-opacity=\"0.10\"/>")
        chipsMarkup.append("<circle cx=\"\(svgNumber(chip.frame.minX + 16))\" cy=\"\(svgNumber(chip.frame.midY))\" r=\"3.5\" fill=\"\(Palette.css(chip.accent))\"/>")
        chipsMarkup.append(svgText(chip.label, x: chip.frame.minX + 30, baseline: baseline, size: 18, weight: 500, fill: Palette.ink))
    }

    var cardMarkup: [String] = []
    let card = SocialDesign.cardRect
    cardMarkup.append("<rect x=\"\(svgNumber(card.minX))\" y=\"\(svgNumber(card.minY))\" width=\"\(svgNumber(card.width))\" height=\"\(svgNumber(card.height))\" rx=\"26\" fill=\"\(Palette.css(Palette.card))\" fill-opacity=\"0.97\" filter=\"url(#social-card-shadow)\"/>")
    cardMarkup.append("<rect x=\"\(svgNumber(card.minX))\" y=\"\(svgNumber(card.minY))\" width=\"\(svgNumber(card.width))\" height=\"\(svgNumber(card.height))\" rx=\"26\" fill=\"none\" stroke=\"#FFFFFF\" stroke-opacity=\"0.09\"/>")
    cardMarkup.append("<g transform=\"translate(864,114) scale(\(svgNumber(26 / IconDesign.canvas)))\">\(iconSVGArt(prefix: "brand"))</g>")
    cardMarkup.append(svgText("SightHook", x: 900, baseline: SocialDesign.cardHeaderBaseline, size: 18, weight: 600, fill: Palette.ink))
    cardMarkup.append(svgText("3 watchers", x: 1176, baseline: SocialDesign.cardHeaderBaseline, size: 13, weight: 500, fill: Palette.tertiaryText, anchor: "end"))
    cardMarkup.append("<path d=\"M 864 \(svgNumber(SocialDesign.cardDividerY)) H 1176\" stroke=\"#FFFFFF\" stroke-opacity=\"0.07\" stroke-width=\"1\"/>")

    for (index, row) in watcherRows.enumerated() {
        let rowTop = SocialDesign.cardRowsTop + CGFloat(index) * SocialDesign.cardRowHeight
        let iconRect = CGRect(x: 864, y: rowTop + 8, width: 38, height: 38)
        let glyph = prepareText(row.glyph, font: socialRowGlyphFont, color: .white)

        cardMarkup.append("<rect x=\"\(svgNumber(iconRect.minX))\" y=\"\(svgNumber(iconRect.minY))\" width=\"38\" height=\"38\" rx=\"11\" fill=\"\(Palette.css(row.iconBackground))\" stroke=\"#FFFFFF\" stroke-opacity=\"0.06\"/>")
        cardMarkup.append(svgText(
            row.glyph,
            x: iconRect.midX,
            baseline: centeredBaseline(for: glyph, in: iconRect),
            size: 13,
            weight: 600,
            fill: row.glyphColor,
            anchor: "middle",
            family: SocialDesign.monoFontFamily
        ))
        cardMarkup.append(svgText(row.name, x: 914, baseline: rowTop + 26, size: 16, weight: 600, fill: Palette.ink))
        cardMarkup.append(svgText(row.snippet, x: 914, baseline: rowTop + 48, size: 12, weight: 400, fill: Palette.snippetText, family: SocialDesign.monoFontFamily))
        cardMarkup.append("<circle cx=\"1167\" cy=\"\(svgNumber(rowTop + 25))\" r=\"8\" fill=\"\(Palette.css(row.statusColor))\" fill-opacity=\"0.16\"/>")
        cardMarkup.append("<circle cx=\"1167\" cy=\"\(svgNumber(rowTop + 25))\" r=\"4.5\" fill=\"\(Palette.css(row.statusColor))\"/>")

        if index < watcherRows.count - 1 {
            cardMarkup.append("<path d=\"M 914 \(svgNumber(rowTop + 76)) H 1176\" stroke=\"#FFFFFF\" stroke-opacity=\"0.045\" stroke-width=\"1\"/>")
        }
    }

    let button = SocialDesign.cardButtonRect
    let buttonText = prepareText("+  New Watcher", font: socialButtonFont, color: .white)
    let buttonMeta = prepareText("on-device", font: socialButtonMetaFont, color: .white)
    cardMarkup.append("<rect x=\"\(svgNumber(button.minX))\" y=\"\(svgNumber(button.minY))\" width=\"\(svgNumber(button.width))\" height=\"\(svgNumber(button.height))\" rx=\"12\" fill=\"\(Palette.css(Palette.accentCyan))\" fill-opacity=\"0.10\" stroke=\"\(Palette.css(Palette.accentCyan))\" stroke-opacity=\"0.24\"/>")
    cardMarkup.append(svgText(
        "+  New Watcher",
        x: button.minX + 16,
        baseline: centeredBaseline(for: buttonText, in: button),
        size: 13.5,
        weight: 600,
        fill: Palette.accentCyan
    ))
    cardMarkup.append(svgText(
        "on-device",
        x: SocialDesign.cardContentRight,
        baseline: centeredBaseline(for: buttonMeta, in: button),
        size: 11.5,
        weight: 400,
        fill: Palette.tertiaryText,
        anchor: "end"
    ))

    let footer = svgText(
        "macOS 14+   ·   Menu bar native   ·   MPL-2.0",
        x: 96,
        baseline: SocialDesign.footerBaseline,
        size: 16,
        weight: 500,
        fill: Palette.tertiaryText
    )

    return """
    <?xml version="1.0" encoding="UTF-8"?>
    <svg xmlns="http://www.w3.org/2000/svg" width="\(svgNumber(width))" height="\(svgNumber(height))" viewBox="0 0 \(svgNumber(width)) \(svgNumber(height))" role="img" aria-label="SightHook — watch any window, react to any text">
    <defs>
      <linearGradient id="social-bg" x1="0" y1="0" x2="\(svgNumber(width))" y2="\(svgNumber(height))" gradientUnits="userSpaceOnUse">
        <stop offset="0" stop-color="\(Palette.css(Palette.backgroundTop))"/>
        <stop offset="0.56" stop-color="\(Palette.css(Palette.backgroundMid))"/>
        <stop offset="1" stop-color="\(Palette.css(Palette.backgroundBottom))"/>
      </linearGradient>
      <radialGradient id="social-glow-cyan" cx="1040" cy="150" r="640" gradientUnits="userSpaceOnUse">
        <stop offset="0" stop-color="\(Palette.css(Palette.accentCyan))" stop-opacity="0.12"/>
        <stop offset="1" stop-color="\(Palette.css(Palette.accentCyan))" stop-opacity="0"/>
      </radialGradient>
      <radialGradient id="social-glow-indigo" cx="110" cy="620" r="560" gradientUnits="userSpaceOnUse">
        <stop offset="0" stop-color="\(Palette.css(Palette.accentIndigo))" stop-opacity="0.10"/>
        <stop offset="1" stop-color="\(Palette.css(Palette.accentIndigo))" stop-opacity="0"/>
      </radialGradient>
      <radialGradient id="social-logo-glow" cx="172" cy="158" r="200" gradientUnits="userSpaceOnUse">
        <stop offset="0" stop-color="\(Palette.css(Palette.accentCyan))" stop-opacity="0.16"/>
        <stop offset="1" stop-color="\(Palette.css(Palette.accentCyan))" stop-opacity="0"/>
      </radialGradient>
      <filter id="social-card-shadow" x="-30%" y="-30%" width="160%" height="160%">
        <feDropShadow dx="0" dy="18" stdDeviation="24" flood-color="#000000" flood-opacity="0.52"/>
      </filter>
      \(iconSVGDefinitions(prefix: "brand"))
    </defs>
    \(header.joined(separator: "\n"))
    \(chipsMarkup.joined(separator: "\n"))
    \(footer)
    \(cardMarkup.joined(separator: "\n"))
    </svg>
    """
}

// MARK: - Media placeholders

struct MediaPlaceholderSpec {
    let filename: String
    let badge: String
    let title: String
    let subtitle: String
    let canvas: CGSize
}

let mediaPlaceholderSpecs: [MediaPlaceholderSpec] = [
    MediaPlaceholderSpec(
        filename: "screenshot-overlay",
        badge: "SCREENSHOT",
        title: "Window-Locked Region Selection",
        subtitle: "Hover any window, drag the crop, and the watcher follows it across displays.",
        canvas: CGSize(width: 1600, height: 1000)
    ),
    MediaPlaceholderSpec(
        filename: "screenshot-menubar",
        badge: "SCREENSHOT",
        title: "Live Menu Bar Popover",
        subtitle: "Cropped thumbnails, the latest OCR snippet, force checks, and pause controls.",
        canvas: CGSize(width: 1600, height: 1000)
    ),
    MediaPlaceholderSpec(
        filename: "screenshot-inspector",
        badge: "SCREENSHOT",
        title: "Watcher Inspector & Rule Builder",
        subtitle: "Live OCR text, inline diffs, condition testing, presets, and the action log.",
        canvas: CGSize(width: 1600, height: 1000)
    ),
    MediaPlaceholderSpec(
        filename: "screenshot-notification",
        badge: "SCREENSHOT",
        title: "Background Trigger Notification",
        subtitle: "A native alert and the matching shell hook output after a window was occluded.",
        canvas: CGSize(width: 1600, height: 1000)
    ),
    MediaPlaceholderSpec(
        filename: "demo-placeholder",
        badge: "VIDEO",
        title: "12-Second Demo Recording",
        subtitle: "Terminal region → cover the window → background build finishes → trigger fires.",
        canvas: CGSize(width: 1600, height: 900)
    )
]

struct PlaceholderLayout {
    let innerRect: CGRect
    let logoRect: CGRect
    let badgeRect: CGRect
    let badgeText: String
    let titleBaseline: CGFloat
    let subtitleBaseline: CGFloat
    let noteBaseline: CGFloat
}

func makePlaceholderLayout(for spec: MediaPlaceholderSpec) -> PlaceholderLayout {
    let width = spec.canvas.width
    let height = spec.canvas.height
    let innerRect = CGRect(x: 56, y: 56, width: width - 112, height: height - 112)
    let logoSize = min(176, height * 0.17)
    let logoRect = CGRect(
        x: (width - logoSize) / 2,
        y: height * 0.20,
        width: logoSize,
        height: logoSize
    )

    let badgeText = "\(spec.badge) PLACEHOLDER"
    let badgeFont = NSFont.monospacedSystemFont(ofSize: 12, weight: .semibold)
    let badgeTextWidth = measureTextWidth(badgeText, font: badgeFont, tracking: 2)
    let badgeWidth = ceil(badgeTextWidth + 38)
    let badgeRect = CGRect(
        x: (width - badgeWidth) / 2,
        y: logoRect.maxY + 44,
        width: badgeWidth,
        height: 32
    )

    return PlaceholderLayout(
        innerRect: innerRect,
        logoRect: logoRect,
        badgeRect: badgeRect,
        badgeText: badgeText,
        titleBaseline: badgeRect.maxY + 82,
        subtitleBaseline: badgeRect.maxY + 130,
        noteBaseline: height - 92
    )
}

let placeholderTitleFont = NSFont.systemFont(ofSize: 54, weight: .semibold)
let placeholderSubtitleFont = NSFont.systemFont(ofSize: 23, weight: .regular)
let placeholderBadgeFont = NSFont.monospacedSystemFont(ofSize: 12, weight: .semibold)
let placeholderNoteFont = NSFont.monospacedSystemFont(ofSize: 15, weight: .medium)
let placeholderWordmarkFont = NSFont.systemFont(ofSize: 16, weight: .semibold)
let placeholderPathFont = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)

func renderPlaceholder(
    spec: MediaPlaceholderSpec,
    logo: CGImage
) -> CGImage? {
    let width = Int(spec.canvas.width)
    let height = Int(spec.canvas.height)
    guard let context = makeBitmapContext(width: width, height: height) else {
        return nil
    }

    let canvasHeight = spec.canvas.height
    let layout = makePlaceholderLayout(for: spec)

    let backgroundGradient = makeGradient(
        colors: [
            Palette.cg(Palette.backgroundTop),
            Palette.cg(Palette.backgroundMid),
            Palette.cg(Palette.backgroundBottom)
        ],
        locations: [0, 0.55, 1]
    )
    context.drawLinearGradient(
        backgroundGradient,
        start: cgPoint(CGPoint(x: 0, y: 0), canvasHeight: canvasHeight),
        end: cgPoint(CGPoint(x: spec.canvas.width, y: spec.canvas.height), canvasHeight: canvasHeight),
        options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
    )

    drawRadialGlow(
        context,
        center: CGPoint(x: spec.canvas.width * 0.72, y: spec.canvas.height * 0.16),
        radius: spec.canvas.width * 0.45,
        color: Palette.cg(Palette.accentCyan),
        opacity: 0.10,
        canvasHeight: canvasHeight
    )
    drawRadialGlow(
        context,
        center: CGPoint(x: spec.canvas.width * 0.16, y: spec.canvas.height * 0.9),
        radius: spec.canvas.width * 0.4,
        color: Palette.cg(Palette.accentIndigo),
        opacity: 0.08,
        canvasHeight: canvasHeight
    )

    context.saveGState()
    context.setStrokeColor(withAlpha(Palette.cg(0xFFFFFF), 0.016))
    context.setLineWidth(1)
    var gridX: CGFloat = 0
    while gridX <= spec.canvas.width {
        context.move(to: CGPoint(x: gridX, y: 0))
        context.addLine(to: CGPoint(x: gridX, y: canvasHeight))
        gridX += 80
    }
    var gridY: CGFloat = 0
    while gridY <= spec.canvas.height {
        context.move(to: CGPoint(x: 0, y: gridY))
        context.addLine(to: CGPoint(x: spec.canvas.width, y: gridY))
        gridY += 80
    }
    context.strokePath()
    context.restoreGState()

    context.saveGState()
    context.setStrokeColor(withAlpha(Palette.cg(0xFFFFFF), 0.10))
    context.setLineWidth(1)
    context.setLineDash(phase: 0, lengths: [9, 9])
    let innerCG = cgRect(layout.innerRect, canvasHeight: canvasHeight)
    let innerPath = CGPath(
        roundedRect: innerCG,
        cornerWidth: 24,
        cornerHeight: 24,
        transform: nil
    )
    context.addPath(innerPath)
    context.strokePath()
    context.restoreGState()

    for sequence in cornerBracketSequences(
        width: spec.canvas.width,
        height: spec.canvas.height,
        inset: 84,
        arm: 52
    ) {
        strokePolyline(
            context,
            points: sequence,
            color: withAlpha(Palette.cg(Palette.accentCyan), 0.22),
            lineWidth: 2.5,
            canvasHeight: canvasHeight
        )
    }

    let wordmark = prepareText(
        "SightHook",
        font: placeholderWordmarkFont,
        color: Palette.ns(Palette.secondaryText)
    )
    draw(
        wordmark,
        in: context,
        x: layout.innerRect.minX + 46,
        baselineTop: layout.innerRect.minY + 38,
        canvasHeight: canvasHeight
    )

    let pathLabel = prepareText(
        "docs/assets/\(spec.filename).png",
        font: placeholderPathFont,
        color: Palette.ns(Palette.tertiaryText, alpha: 0.8)
    )
    draw(
        pathLabel,
        in: context,
        x: layout.innerRect.maxX - 46,
        baselineTop: layout.innerRect.minY + 38,
        canvasHeight: canvasHeight,
        alignment: .right
    )

    drawRadialGlow(
        context,
        center: CGPoint(x: layout.logoRect.midX, y: layout.logoRect.midY),
        radius: layout.logoRect.width * 1.15,
        color: Palette.cg(Palette.accentCyan),
        opacity: 0.14,
        canvasHeight: canvasHeight
    )
    context.draw(logo, in: cgRect(layout.logoRect, canvasHeight: canvasHeight))

    fillRoundedRect(
        context,
        rect: layout.badgeRect,
        radius: layout.badgeRect.height / 2,
        fill: withAlpha(Palette.cg(Palette.amber), 0.10),
        canvasHeight: canvasHeight
    )
    strokeRoundedRect(
        context,
        rect: layout.badgeRect,
        radius: layout.badgeRect.height / 2,
        stroke: withAlpha(Palette.cg(Palette.amber), 0.32),
        lineWidth: 1,
        canvasHeight: canvasHeight
    )
    let badge = prepareText(
        layout.badgeText,
        font: placeholderBadgeFont,
        color: Palette.ns(Palette.amber),
        tracking: 2
    )
    draw(
        badge,
        in: context,
        x: layout.badgeRect.midX,
        baselineTop: centeredBaseline(for: badge, in: layout.badgeRect),
        canvasHeight: canvasHeight,
        alignment: .center
    )

    let title = prepareText(
        spec.title,
        font: placeholderTitleFont,
        color: Palette.ns(Palette.ink)
    )
    draw(
        title,
        in: context,
        x: spec.canvas.width / 2,
        baselineTop: layout.titleBaseline,
        canvasHeight: canvasHeight,
        alignment: .center
    )

    let subtitle = prepareText(
        spec.subtitle,
        font: placeholderSubtitleFont,
        color: Palette.ns(Palette.secondaryText)
    )
    draw(
        subtitle,
        in: context,
        x: spec.canvas.width / 2,
        baselineTop: layout.subtitleBaseline,
        canvasHeight: canvasHeight,
        alignment: .center
    )

    let note = prepareText(
        "Replace via docs/MEDIA_GUIDE.md",
        font: placeholderNoteFont,
        color: Palette.ns(Palette.accentCyan, alpha: 0.9)
    )
    draw(
        note,
        in: context,
        x: spec.canvas.width / 2,
        baselineTop: layout.noteBaseline,
        canvasHeight: canvasHeight,
        alignment: .center
    )

    return context.makeImage()
}

func placeholderSVG(spec: MediaPlaceholderSpec) -> String {
    let layout = makePlaceholderLayout(for: spec)
    let width = spec.canvas.width
    let height = spec.canvas.height
    let bracketData = svgPathData(from: cornerBracketSequences(
        width: width,
        height: height,
        inset: 84,
        arm: 52
    ))

    var gridCommands: [String] = []
    var gridX: CGFloat = 0
    while gridX <= width {
        gridCommands.append("M \(svgNumber(gridX)) 0 V \(svgNumber(height))")
        gridX += 80
    }
    var gridY: CGFloat = 0
    while gridY <= height {
        gridCommands.append("M 0 \(svgNumber(gridY)) H \(svgNumber(width))")
        gridY += 80
    }

    let badge = prepareText(
        layout.badgeText,
        font: placeholderBadgeFont,
        color: .white,
        tracking: 2
    )
    let badgeBase = centeredBaseline(for: badge, in: layout.badgeRect)
    let wordmarkBaseline = layout.innerRect.minY + 38

    return """
    <?xml version="1.0" encoding="UTF-8"?>
    <svg xmlns="http://www.w3.org/2000/svg" width="\(svgNumber(width))" height="\(svgNumber(height))" viewBox="0 0 \(svgNumber(width)) \(svgNumber(height))" role="img" aria-label="\(xmlEscape(spec.title)) placeholder">
    <defs>
      <linearGradient id="placeholder-bg" x1="0" y1="0" x2="\(svgNumber(width))" y2="\(svgNumber(height))" gradientUnits="userSpaceOnUse">
        <stop offset="0" stop-color="\(Palette.css(Palette.backgroundTop))"/>
        <stop offset="0.55" stop-color="\(Palette.css(Palette.backgroundMid))"/>
        <stop offset="1" stop-color="\(Palette.css(Palette.backgroundBottom))"/>
      </linearGradient>
      <radialGradient id="placeholder-glow-cyan" cx="\(svgNumber(width * 0.72))" cy="\(svgNumber(height * 0.16))" r="\(svgNumber(width * 0.45))" gradientUnits="userSpaceOnUse">
        <stop offset="0" stop-color="\(Palette.css(Palette.accentCyan))" stop-opacity="0.10"/>
        <stop offset="1" stop-color="\(Palette.css(Palette.accentCyan))" stop-opacity="0"/>
      </radialGradient>
      <radialGradient id="placeholder-glow-indigo" cx="\(svgNumber(width * 0.16))" cy="\(svgNumber(height * 0.9))" r="\(svgNumber(width * 0.4))" gradientUnits="userSpaceOnUse">
        <stop offset="0" stop-color="\(Palette.css(Palette.accentIndigo))" stop-opacity="0.08"/>
        <stop offset="1" stop-color="\(Palette.css(Palette.accentIndigo))" stop-opacity="0"/>
      </radialGradient>
      <radialGradient id="placeholder-logo-glow" cx="\(svgNumber(layout.logoRect.midX))" cy="\(svgNumber(layout.logoRect.midY))" r="\(svgNumber(layout.logoRect.width * 1.15))" gradientUnits="userSpaceOnUse">
        <stop offset="0" stop-color="\(Palette.css(Palette.accentCyan))" stop-opacity="0.14"/>
        <stop offset="1" stop-color="\(Palette.css(Palette.accentCyan))" stop-opacity="0"/>
      </radialGradient>
      \(iconSVGDefinitions(prefix: "placeholder"))
    </defs>
    <rect width="\(svgNumber(width))" height="\(svgNumber(height))" fill="url(#placeholder-bg)"/>
    <rect width="\(svgNumber(width))" height="\(svgNumber(height))" fill="url(#placeholder-glow-cyan)"/>
    <rect width="\(svgNumber(width))" height="\(svgNumber(height))" fill="url(#placeholder-glow-indigo)"/>
    <path d="\(gridCommands.joined(separator: " "))" stroke="#FFFFFF" stroke-opacity="0.016" stroke-width="1"/>
    <rect x="\(svgNumber(layout.innerRect.minX))" y="\(svgNumber(layout.innerRect.minY))" width="\(svgNumber(layout.innerRect.width))" height="\(svgNumber(layout.innerRect.height))" rx="24" fill="none" stroke="#FFFFFF" stroke-opacity="0.10" stroke-dasharray="9 9"/>
    <path d="\(bracketData)" fill="none" stroke="\(Palette.css(Palette.accentCyan))" stroke-opacity="0.22" stroke-width="2.5" stroke-linecap="round" stroke-linejoin="round"/>
    \(svgText("SightHook", x: layout.innerRect.minX + 46, baseline: wordmarkBaseline, size: 16, weight: 600, fill: Palette.secondaryText))
    \(svgText("docs/assets/\(spec.filename).png", x: layout.innerRect.maxX - 46, baseline: wordmarkBaseline, size: 12, weight: 400, fill: Palette.tertiaryText, anchor: "end", family: SocialDesign.monoFontFamily))
    <circle cx="\(svgNumber(layout.logoRect.midX))" cy="\(svgNumber(layout.logoRect.midY))" r="\(svgNumber(layout.logoRect.width * 1.15))" fill="url(#placeholder-logo-glow)"/>
    <g transform="translate(\(svgNumber(layout.logoRect.minX)),\(svgNumber(layout.logoRect.minY))) scale(\(svgNumber(layout.logoRect.width / IconDesign.canvas)))">\(iconSVGArt(prefix: "placeholder"))</g>
    <rect x="\(svgNumber(layout.badgeRect.minX))" y="\(svgNumber(layout.badgeRect.minY))" width="\(svgNumber(layout.badgeRect.width))" height="\(svgNumber(layout.badgeRect.height))" rx="\(svgNumber(layout.badgeRect.height / 2))" fill="\(Palette.css(Palette.amber))" fill-opacity="0.10" stroke="\(Palette.css(Palette.amber))" stroke-opacity="0.32"/>
    \(svgText(layout.badgeText, x: layout.badgeRect.midX, baseline: badgeBase, size: 12, weight: 600, fill: Palette.amber, tracking: 2, anchor: "middle", family: SocialDesign.monoFontFamily))
    \(svgText(spec.title, x: width / 2, baseline: layout.titleBaseline, size: 54, weight: 600, fill: Palette.ink, anchor: "middle"))
    \(svgText(spec.subtitle, x: width / 2, baseline: layout.subtitleBaseline, size: 23, weight: 400, fill: Palette.secondaryText, anchor: "middle"))
    \(svgText("Replace via docs/MEDIA_GUIDE.md", x: width / 2, baseline: layout.noteBaseline, size: 15, weight: 500, fill: Palette.accentCyan, anchor: "middle", family: SocialDesign.monoFontFamily))
    </svg>
    """
}

// MARK: - Generation

func generateAssets() throws {
    try fileManager.createDirectory(at: appIconSetURL, withIntermediateDirectories: true)
    try fileManager.createDirectory(at: docsAssetsURL, withIntermediateDirectories: true)

    var iconCache: [Int: CGImage] = [:]
    func icon(for size: Int) throws -> CGImage {
        if let cached = iconCache[size] {
            return cached
        }
        guard let image = renderAppIcon(pixelSize: size) else {
            throw AssetGenerationError.bitmapContext
        }
        iconCache[size] = image
        return image
    }

    let appIconSlots: [(filename: String, size: String, scale: String, pixels: Int)] = [
        ("icon_16x16.png", "16x16", "1x", 16),
        ("icon_16x16@2x.png", "16x16", "2x", 32),
        ("icon_32x32.png", "32x32", "1x", 32),
        ("icon_32x32@2x.png", "32x32", "2x", 64),
        ("icon_128x128.png", "128x128", "1x", 128),
        ("icon_128x128@2x.png", "128x128", "2x", 256),
        ("icon_256x256.png", "256x256", "1x", 256),
        ("icon_256x256@2x.png", "256x256", "2x", 512),
        ("icon_512x512.png", "512x512", "1x", 512),
        ("icon_512x512@2x.png", "512x512", "2x", 1024)
    ]

    for slot in appIconSlots {
        try writePNG(
            try icon(for: slot.pixels),
            to: appIconSetURL.appendingPathComponent(slot.filename)
        )
    }

    try writeJSON(
        [
            "images": appIconSlots.map { slot in
                [
                    "filename": slot.filename,
                    "idiom": "mac",
                    "scale": slot.scale,
                    "size": slot.size
                ]
            },
            "info": ["author": "xcode", "version": 1]
        ],
        to: appIconSetURL.appendingPathComponent("Contents.json")
    )

    for state in MenuBarIconState.allCases {
        let imageSetName = "MenuBar\(state.displayName).imageset"
        let imageSetURL = assetCatalogURL.appendingPathComponent(imageSetName)
        try fileManager.createDirectory(at: imageSetURL, withIntermediateDirectories: true)

        let baseName = "menubar-\(state.rawValue)"
        guard let oneX = renderMenuBarIcon(state: state, pixelSize: 18),
              let twoX = renderMenuBarIcon(state: state, pixelSize: 36) else {
            throw AssetGenerationError.bitmapContext
        }

        try writePNG(oneX, to: imageSetURL.appendingPathComponent("\(baseName).png"))
        try writePNG(twoX, to: imageSetURL.appendingPathComponent("\(baseName)@2x.png"))
        try writeJSON(
            [
                "images": [
                    ["filename": "\(baseName).png", "idiom": "mac", "scale": "1x"],
                    ["filename": "\(baseName)@2x.png", "idiom": "mac", "scale": "2x"]
                ],
                "info": ["author": "xcode", "version": 1],
                "properties": ["template-rendering-intent": "template"]
            ],
            to: imageSetURL.appendingPathComponent("Contents.json")
        )
    }

    try writeJSON(
        ["info": ["author": "xcode", "version": 1]],
        to: assetCatalogURL.appendingPathComponent("Contents.json")
    )

    let masterLogo = try icon(for: 1024)
    let logo256 = try icon(for: 256)
    try writePNG(logo256, to: docsAssetsURL.appendingPathComponent("logo.png"))
    try writeText(standaloneLogoSVG(), to: docsAssetsURL.appendingPathComponent("logo.svg"))

    guard let socialPreview = renderSocialPreview(logo: masterLogo) else {
        throw AssetGenerationError.bitmapContext
    }
    try writePNG(socialPreview, to: docsAssetsURL.appendingPathComponent("social-preview.png"))
    try writeText(socialPreviewSVG(), to: docsAssetsURL.appendingPathComponent("social-preview.svg"))

    let forceMediaPlaceholders = CommandLine.arguments.contains("--force")

    for spec in mediaPlaceholderSpecs {
        let pngURL = docsAssetsURL.appendingPathComponent("\(spec.filename).png")
        let svgURL = docsAssetsURL.appendingPathComponent("\(spec.filename).svg")
        let pngExists = fileManager.fileExists(atPath: pngURL.path)
        let svgExists = fileManager.fileExists(atPath: svgURL.path)

        if !forceMediaPlaceholders, pngExists, svgExists {
            print("  Preserving existing media asset: docs/assets/\(spec.filename).png")
            continue
        }

        guard let placeholder = renderPlaceholder(spec: spec, logo: masterLogo) else {
            throw AssetGenerationError.bitmapContext
        }

        if forceMediaPlaceholders || !pngExists {
            try writePNG(placeholder, to: pngURL)
        }
        if forceMediaPlaceholders || !svgExists {
            try writeText(placeholderSVG(spec: spec), to: svgURL)
        }
    }

    let assetFiles = (
        try fileManager.contentsOfDirectory(atPath: docsAssetsURL.path)
    ).sorted()

    print("SightHook assets generated in \(repoRoot.path)")
    print("  App icon slots: \(appIconSlots.count)")
    print("  Menu bar icons: \(MenuBarIconState.allCases.count) states × 2 scales")
    print("  docs/assets: \(assetFiles.joined(separator: ", "))")
}

do {
    try generateAssets()
} catch {
    FileHandle.standardError.write(Data("Asset generation failed: \(error)\n".utf8))
    exit(1)
}
