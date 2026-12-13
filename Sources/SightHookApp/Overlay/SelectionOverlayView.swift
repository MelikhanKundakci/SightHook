@preconcurrency import Carbon
import AppKit
import SightHookCore

@MainActor
final class SelectionOverlayView: NSView {
    private weak var controller: RegionSelectionController?
    private let screen: NSScreen
    private var trackingArea: NSTrackingArea?

    init(
        frame frameRect: NSRect,
        screen: NSScreen,
        controller: RegionSelectionController
    ) {
        self.screen = screen
        self.controller = controller
        super.init(frame: frameRect)
        wantsLayer = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var acceptsFirstResponder: Bool {
        true
    }

    override var isOpaque: Bool {
        false
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()

        if let trackingArea {
            removeTrackingArea(trackingArea)
        }

        let newTrackingArea = NSTrackingArea(
            rect: .zero,
            options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(newTrackingArea)
        trackingArea = newTrackingArea
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .crosshair)
        if controller?.isActive(screen: screen) == true {
            addCursorRect(hudRect, cursor: .pointingHand)
        }
    }

    override func mouseMoved(with event: NSEvent) {
        controller?.updateHover(globalPoint: globalPoint(for: event), screen: screen)
    }

    override func mouseEntered(with event: NSEvent) {
        controller?.updateHover(globalPoint: globalPoint(for: event), screen: screen)
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeKeyAndOrderFront(nil)
        AppActivation.activate()
        let point = globalPoint(for: event)
        if handleHUDClick(globalPoint: point) {
            return
        }
        if controller?.beginDrag(globalPoint: point, screen: screen) != true {
            NSSound.beep()
        }
    }

    override func mouseDragged(with event: NSEvent) {
        controller?.updateDrag(globalPoint: globalPoint(for: event))
    }

    override func mouseUp(with event: NSEvent) {
        controller?.endDrag()
    }

    override func rightMouseDown(with event: NSEvent) {
        controller?.cancel()
    }

    func handleHUDClick(globalPoint: CGPoint) -> Bool {
        guard controller?.isActive(screen: screen) == true,
              let window else {
            return false
        }

        let windowPoint = window.convertPoint(fromScreen: globalPoint)
        let localPoint = convert(windowPoint, from: nil)

        guard hudRect.contains(localPoint) else {
            return false
        }

        if hudCancelRect.contains(localPoint) {
            controller?.cancel()
        } else {
            controller?.toggleMode()
        }
        return true
    }

    override func keyDown(with event: NSEvent) {
        switch Int(event.keyCode) {
        case kVK_Escape:
            controller?.cancel()
        case kVK_Tab:
            controller?.toggleMode()
        default:
            super.keyDown(with: event)
        }
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        switch Int(event.keyCode) {
        case kVK_Escape, kVK_Tab:
            keyDown(with: event)
            return true
        default:
            return super.performKeyEquivalent(with: event)
        }
    }

    override func cancelOperation(_ sender: Any?) {
        controller?.cancel()
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let controller else {
            return
        }

        let selectionLocal = controller.selectionRect
            .map(localRect(fromGlobal:))
            .map { $0.intersection(bounds) }
            .flatMap { $0.isNull || $0.isEmpty ? nil : $0 }

        let highlightWindow = controller.mode == .window
            ? controller.lockedWindow ?? controller.hoveredWindow
            : nil
        let highlightLocal = highlightWindow
            .flatMap { controller.appKitFrame(for: $0) }
            .map(localRect(fromGlobal:))
            .map { $0.intersection(bounds) }
            .flatMap { $0.isNull || $0.isEmpty ? nil : $0 }

        // Every pixel needs a non-zero alpha so WindowServer hit-tests the
        // whole overlay. Never erase with `.clear`: alpha 0.0 becomes a
        // click-through hole and mouse events fall to the window below.
        NSColor(white: 0, alpha: 0.005).setFill()
        bounds.fill()

        let dimmedPath = NSBezierPath(rect: bounds)
        if let highlightLocal {
            dimmedPath.append(NSBezierPath(rect: highlightLocal))
        }
        if let selectionLocal {
            dimmedPath.append(NSBezierPath(rect: selectionLocal))
        }
        dimmedPath.windingRule = .evenOdd
        NSColor.black.withAlphaComponent(0.34).setFill()
        dimmedPath.fill()

        // Even-odd cancels overlapping holes (a crop dragged inside the
        // highlighted window). Re-assert the base alpha with `.copy` so the
        // cut-outs stay crystal clear without reintroducing alpha 0.0.
        if let context = NSGraphicsContext.current?.cgContext,
           highlightLocal != nil || selectionLocal != nil {
            context.saveGState()
            context.setBlendMode(.copy)
            context.setFillColor(NSColor(white: 0, alpha: 0.005).cgColor)
            if let highlightLocal {
                context.fill(highlightLocal)
            }
            if let selectionLocal {
                context.fill(selectionLocal)
            }
            context.restoreGState()
        }

        if let highlightLocal {
            drawWindowOutline(highlightLocal, color: controller.mode.accentColor)
        }

        if let selectionLocal {
            drawSelection(selectionLocal, controller: controller)
        }

        if controller.isActive(screen: screen) {
            if !controller.isDragging,
               let highlightWindow,
               let highlightLocal {
                drawWindowBadge(
                    for: highlightWindow,
                    near: highlightLocal,
                    controller: controller
                )
            }

            drawHUD(controller: controller)
        }

        drawLoupeIfNeeded(controller: controller)
    }

    private var loupeSide: CGFloat {
        124
    }

    private var loupeOffset: CGFloat {
        26
    }

    /// The loupe trails the cursor, flipping to the opposite side whenever it
    /// would otherwise leave the screen.
    private func loupeRect(for cursor: CGPoint) -> CGRect {
        var origin = CGPoint(
            x: cursor.x + loupeOffset,
            y: cursor.y + loupeOffset
        )

        if origin.x + loupeSide > bounds.maxX - 10 {
            origin.x = cursor.x - loupeOffset - loupeSide
        }
        if origin.y + loupeSide > bounds.maxY - 10 {
            origin.y = cursor.y - loupeOffset - loupeSide
        }

        let minimumX = bounds.minX + 10
        let minimumY = bounds.minY + 10
        origin.x = min(
            max(minimumX, origin.x),
            max(minimumX, bounds.maxX - loupeSide - 10)
        )
        origin.y = min(
            max(minimumY, origin.y),
            max(minimumY, bounds.maxY - loupeSide - 10)
        )

        return CGRect(
            x: origin.x,
            y: origin.y,
            width: loupeSide,
            height: loupeSide
        )
    }

    private func drawLoupeIfNeeded(controller: RegionSelectionController) {
        guard let hovered = controller.hoveredPoint,
              screen.frame.insetBy(dx: -1, dy: -1).contains(hovered),
              let snapshot = controller.backdrop(for: screen) else {
            return
        }

        let footer: String
        if controller.isDragging,
           let selection = controller.selectionRect,
           selection.width >= 4,
           selection.height >= 4 {
            footer = controller.pointSizeDescription(for: selection)
        } else {
            footer = controller.cursorDescription(for: hovered)
        }

        let cursor = localPoint(fromGlobal: hovered)
        drawLoupe(
            snapshot: snapshot,
            cursor: cursor,
            rect: loupeRect(for: cursor),
            footer: footer,
            accent: controller.mode.accentColor
        )
    }

    private func drawLoupe(
        snapshot: SelectionBackdropSnapshot,
        cursor: CGPoint,
        rect: CGRect,
        footer: String,
        accent: NSColor
    ) {
        guard let context = NSGraphicsContext.current?.cgContext else {
            return
        }

        let image = snapshot.image
        let screenFrame = snapshot.screenFrame
        guard screenFrame.width > 0,
              screenFrame.height > 0,
              image.width > 0,
              image.height > 0 else {
            return
        }

        let scaleX = CGFloat(image.width) / screenFrame.width
        let scaleY = CGFloat(image.height) / screenFrame.height
        let localX = cursor.x - screenFrame.minX
        let localY = cursor.y - screenFrame.minY
        let imageX = localX * scaleX
        let imageY = (screenFrame.height - localY) * scaleY

        let sourceSide = rect.width / 4
        let desiredCrop = CGRect(
            x: imageX - sourceSide * scaleX / 2,
            y: imageY - sourceSide * scaleY / 2,
            width: sourceSide * scaleX,
            height: sourceSide * scaleY
        ).integral
        let imageBounds = CGRect(
            x: 0,
            y: 0,
            width: CGFloat(image.width),
            height: CGFloat(image.height)
        )
        let clampedCrop = desiredCrop.intersection(imageBounds)
        guard desiredCrop.width >= 1,
              desiredCrop.height >= 1,
              clampedCrop.width >= 1,
              clampedCrop.height >= 1,
              let cropped = image.cropping(to: clampedCrop) else {
            return
        }

        let fractionX = (clampedCrop.minX - desiredCrop.minX) / desiredCrop.width
        let fractionY = (clampedCrop.minY - desiredCrop.minY) / desiredCrop.height
        let fractionWidth = clampedCrop.width / desiredCrop.width
        let fractionHeight = clampedCrop.height / desiredCrop.height
        let imageRect = CGRect(
            x: rect.minX + fractionX * rect.width,
            y: rect.maxY - (fractionY + fractionHeight) * rect.height,
            width: fractionWidth * rect.width,
            height: fractionHeight * rect.height
        )

        // The reticle tracks the real cursor, which shifts off-center when the
        // crop is clamped at a screen edge.
        let cursorFractionX = (imageX - desiredCrop.minX) / desiredCrop.width
        let cursorFractionY = (imageY - desiredCrop.minY) / desiredCrop.height
        let reticle = CGPoint(
            x: rect.minX + min(max(cursorFractionX, 0), 1) * rect.width,
            y: rect.maxY - min(max(cursorFractionY, 0), 1) * rect.height
        )

        let radius: CGFloat = 18
        let path = NSBezierPath(
            roundedRect: rect,
            xRadius: radius,
            yRadius: radius
        )

        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.55)
        shadow.shadowBlurRadius = 16
        shadow.shadowOffset = NSSize(width: 0, height: -3)
        shadow.set()
        NSColor.black.withAlphaComponent(0.9).setFill()
        path.fill()
        NSGraphicsContext.restoreGraphicsState()

        NSGraphicsContext.saveGraphicsState()
        path.addClip()
        context.interpolationQuality = .none
        context.setFillColor(NSColor.black.cgColor)
        context.fill(rect)
        context.draw(cropped, in: imageRect)
        drawReticle(at: reticle)
        NSGraphicsContext.restoreGraphicsState()

        accent.withAlphaComponent(0.9).setStroke()
        path.lineWidth = 1.5
        path.stroke()

        drawLoupeFooter(footer, in: rect, accent: accent)
    }

    private func drawReticle(at center: CGPoint) {
        let gap: CGFloat = 3
        let arm: CGFloat = 7
        let path = NSBezierPath()
        path.move(to: CGPoint(x: center.x - gap - arm, y: center.y))
        path.line(to: CGPoint(x: center.x - gap, y: center.y))
        path.move(to: CGPoint(x: center.x + gap, y: center.y))
        path.line(to: CGPoint(x: center.x + gap + arm, y: center.y))
        path.move(to: CGPoint(x: center.x, y: center.y - gap - arm))
        path.line(to: CGPoint(x: center.x, y: center.y - gap))
        path.move(to: CGPoint(x: center.x, y: center.y + gap))
        path.line(to: CGPoint(x: center.x, y: center.y + gap + arm))
        path.lineWidth = 1

        NSGraphicsContext.saveGraphicsState()
        NSColor.black.withAlphaComponent(0.45).setStroke()
        path.stroke()
        NSColor.white.withAlphaComponent(0.8).setStroke()
        path.lineWidth = 0.5
        path.stroke()
        NSGraphicsContext.restoreGraphicsState()

        NSColor.white.withAlphaComponent(0.9).setFill()
        NSBezierPath(ovalIn: CGRect(
            x: center.x - 1,
            y: center.y - 1,
            width: 2,
            height: 2
        )).fill()
    }

    private func drawLoupeFooter(
        _ text: String,
        in rect: CGRect,
        accent: NSColor
    ) {
        let font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .semibold)
        let textWidth = (text as NSString).size(withAttributes: [.font: font]).width
        let stripWidth = min(rect.width - 16, textWidth + 20)
        let stripHeight: CGFloat = 20
        let stripRect = CGRect(
            x: rect.midX - stripWidth / 2,
            y: rect.minY + 7,
            width: stripWidth,
            height: stripHeight
        )

        drawPill(
            rect: stripRect,
            fill: NSColor.black.withAlphaComponent(0.72),
            stroke: accent.withAlphaComponent(0.4)
        )
        drawText(
            text,
            in: stripRect.insetBy(dx: 9, dy: 4),
            font: font,
            color: .white,
            alignment: .center
        )
    }

    private var hudRect: CGRect {
        let width = min(680, max(360, bounds.width - 64))
        let height: CGFloat = 44
        return CGRect(
            x: bounds.midX - width / 2,
            y: bounds.maxY - height - 48,
            width: width,
            height: height
        )
    }

    private var hudCancelRect: CGRect {
        let rect = hudRect
        return CGRect(
            x: rect.maxX - 38,
            y: rect.midY - 11,
            width: 22,
            height: 22
        )
    }

    private func drawWindowOutline(_ rect: CGRect, color: NSColor) {
        let path = NSBezierPath(
            roundedRect: rect.insetBy(dx: 1, dy: 1),
            xRadius: 9,
            yRadius: 9
        )

        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = color.withAlphaComponent(0.55)
        shadow.shadowBlurRadius = 14
        shadow.shadowOffset = .zero
        shadow.set()

        color.withAlphaComponent(0.18).setStroke()
        path.lineWidth = 7
        path.stroke()
        NSGraphicsContext.restoreGraphicsState()

        color.withAlphaComponent(0.95).setStroke()
        path.lineWidth = 2
        path.stroke()
    }

    private func drawSelection(
        _ rect: CGRect,
        controller: RegionSelectionController
    ) {
        let clipped = rect.intersection(bounds)
        guard !clipped.isNull, !clipped.isEmpty else {
            return
        }

        let accent = controller.mode.accentColor
        let path = NSBezierPath(
            roundedRect: clipped.insetBy(dx: 1, dy: 1),
            xRadius: 5,
            yRadius: 5
        )

        accent.withAlphaComponent(0.06).setFill()
        path.fill()

        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = accent.withAlphaComponent(0.65)
        shadow.shadowBlurRadius = 10
        shadow.shadowOffset = .zero
        shadow.set()

        accent.setStroke()
        path.lineWidth = 2.5
        path.stroke()
        NSGraphicsContext.restoreGraphicsState()

        drawCornerHandles(for: clipped, color: accent)
        drawDimensionPill(for: clipped, controller: controller)
    }

    /// A crisp floating pill anchored to the selection's bottom-right corner.
    /// It flips inside the selection (and clamps to the screen) when the
    /// selection sits near the bottom or right edge.
    private func drawDimensionPill(
        for rect: CGRect,
        controller: RegionSelectionController
    ) {
        guard rect.width >= 4, rect.height >= 4 else {
            return
        }

        let accent = controller.mode.accentColor
        let label = controller.pointSizeDescription(for: rect)
        let font = NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .semibold)
        let textWidth = (label as NSString).size(withAttributes: [.font: font]).width
        let pillWidth = textWidth + 24
        let pillHeight: CGFloat = 24

        var originX = rect.maxX - pillWidth
        var originY = rect.minY - pillHeight - 8
        if originY < bounds.minY + 8 {
            originY = rect.minY + 10
        }
        originX = min(
            max(bounds.minX + 8, originX),
            max(bounds.minX + 8, bounds.maxX - pillWidth - 8)
        )
        originY = min(
            max(bounds.minY + 8, originY),
            max(bounds.minY + 8, bounds.maxY - pillHeight - 8)
        )

        let pillRect = CGRect(
            x: originX,
            y: originY,
            width: pillWidth,
            height: pillHeight
        )

        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.55)
        shadow.shadowBlurRadius = 10
        shadow.shadowOffset = NSSize(width: 0, height: -2)
        shadow.set()
        drawPill(
            rect: pillRect,
            fill: NSColor.black.withAlphaComponent(0.82),
            stroke: accent.withAlphaComponent(0.45)
        )
        NSGraphicsContext.restoreGraphicsState()

        drawText(
            label,
            in: pillRect.insetBy(dx: 12, dy: 5),
            font: font,
            color: .white,
            alignment: .center
        )
    }

    private func drawCornerHandles(for rect: CGRect, color: NSColor) {
        let size: CGFloat = 7
        let handles = [
            CGPoint(x: rect.minX, y: rect.minY),
            CGPoint(x: rect.maxX, y: rect.minY),
            CGPoint(x: rect.minX, y: rect.maxY),
            CGPoint(x: rect.maxX, y: rect.maxY)
        ]

        color.setFill()
        for handle in handles {
            let handleRect = CGRect(
                x: handle.x - size / 2,
                y: handle.y - size / 2,
                width: size,
                height: size
            )
            let path = NSBezierPath(
                roundedRect: handleRect,
                xRadius: 2,
                yRadius: 2
            )
            path.fill()
        }
    }

    private func drawWindowBadge(
        for window: WindowDescriptor,
        near windowRect: CGRect,
        controller: RegionSelectionController
    ) {
        let trimmedApplicationName = window.applicationName?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let applicationName = trimmedApplicationName.isEmpty
            ? "Application"
            : trimmedApplicationName
        let title = window.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedTitle = title.isEmpty ? applicationName : title

        let titleFont = NSFont.systemFont(ofSize: 12, weight: .semibold)
        let subtitleFont = NSFont.systemFont(ofSize: 10.5, weight: .regular)
        let titleWidth = (resolvedTitle as NSString)
            .size(withAttributes: [.font: titleFont]).width
        let subtitleWidth = (applicationName as NSString)
            .size(withAttributes: [.font: subtitleFont]).width
        let badgeWidth = min(
            max(160, max(titleWidth, subtitleWidth) + 58),
            min(bounds.width - 16, 420)
        )
        let badgeHeight: CGFloat = 40

        var originY = windowRect.maxY + 8
        if originY + badgeHeight > bounds.maxY - 8 {
            originY = windowRect.maxY - badgeHeight - 8
        }
        originY = max(8, min(originY, bounds.maxY - badgeHeight - 8))

        let badgeRect = CGRect(
            x: max(8, min(windowRect.minX, bounds.maxX - badgeWidth - 8)),
            y: originY,
            width: badgeWidth,
            height: badgeHeight
        )

        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.5)
        shadow.shadowBlurRadius = 12
        shadow.shadowOffset = NSSize(width: 0, height: -2)
        shadow.set()
        drawPill(
            rect: badgeRect,
            fill: NSColor.black.withAlphaComponent(0.82),
            stroke: NSColor.white.withAlphaComponent(0.12)
        )
        NSGraphicsContext.restoreGraphicsState()

        let iconRect = CGRect(
            x: badgeRect.minX + 10,
            y: badgeRect.midY - 9,
            width: 18,
            height: 18
        )
        if let icon = controller.appIcon(for: window) {
            icon.draw(in: iconRect)
        } else {
            controller.mode.accentColor.withAlphaComponent(0.25).setFill()
            NSBezierPath(ovalIn: iconRect).fill()
            let initial = String(applicationName.prefix(1)).uppercased()
            drawText(
                initial,
                in: iconRect,
                font: NSFont.systemFont(ofSize: 11, weight: .bold),
                color: .white,
                alignment: .center
            )
        }

        let textX = badgeRect.minX + 36
        let textWidth = badgeRect.width - 46
        drawText(
            resolvedTitle,
            in: CGRect(
                x: textX,
                y: badgeRect.midY + 2,
                width: textWidth,
                height: 16
            ),
            font: titleFont,
            color: .white
        )
        drawText(
            applicationName,
            in: CGRect(
                x: textX,
                y: badgeRect.midY - 14,
                width: textWidth,
                height: 14
            ),
            font: subtitleFont,
            color: NSColor.white.withAlphaComponent(0.62)
        )
    }

    private func drawHUD(controller: RegionSelectionController) {
        let rect = hudRect
        let accent = controller.mode.accentColor

        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.55)
        shadow.shadowBlurRadius = 18
        shadow.shadowOffset = NSSize(width: 0, height: -3)
        shadow.set()
        drawPill(
            rect: rect,
            fill: NSColor.black.withAlphaComponent(0.8),
            stroke: NSColor.white.withAlphaComponent(0.12)
        )
        NSGraphicsContext.restoreGraphicsState()

        accent.setFill()
        NSBezierPath(ovalIn: CGRect(
            x: rect.minX + 18,
            y: rect.midY - 3.5,
            width: 7,
            height: 7
        )).fill()

        let titleFont = NSFont.systemFont(ofSize: 13, weight: .semibold)
        let title = controller.mode.title
        let titleWidth = (title as NSString)
            .size(withAttributes: [.font: titleFont]).width
        drawText(
            title,
            in: CGRect(
                x: rect.minX + 34,
                y: rect.midY - 8,
                width: titleWidth + 8,
                height: 18
            ),
            font: titleFont,
            color: .white
        )

        let instruction = controller.mode == .window
            ? "Drag to crop   ·   Click to select   ·   Tab to switch   ·   Esc to cancel"
            : "Drag to select region   ·   Tab to switch   ·   Esc to cancel"

        let instructionX = rect.minX + 46 + titleWidth
        let instructionWidth = max(40, rect.maxX - 46 - instructionX)
        var instructionFont = NSFont.systemFont(ofSize: 11.5, weight: .regular)
        let instructionSize = (instruction as NSString)
            .size(withAttributes: [.font: instructionFont])
        if instructionSize.width > instructionWidth {
            let scale = instructionWidth / max(1, instructionSize.width)
            instructionFont = NSFont.systemFont(
                ofSize: max(9.5, 11.5 * scale),
                weight: .regular
            )
        }

        drawText(
            instruction,
            in: CGRect(
                x: instructionX,
                y: rect.midY - 7,
                width: instructionWidth,
                height: 16
            ),
            font: instructionFont,
            color: NSColor.white.withAlphaComponent(0.62),
            alignment: .right,
            lineBreakMode: .byClipping
        )

        let cancelRect = hudCancelRect
        NSColor.white.withAlphaComponent(0.08).setFill()
        NSBezierPath(ovalIn: cancelRect).fill()
        NSColor.white.withAlphaComponent(0.16).setStroke()
        let cancelCircle = NSBezierPath(ovalIn: cancelRect)
        cancelCircle.lineWidth = 1
        cancelCircle.stroke()

        NSColor.white.withAlphaComponent(0.78).setStroke()
        let cross = NSBezierPath()
        let inset: CGFloat = 6.5
        cross.move(to: CGPoint(x: cancelRect.minX + inset, y: cancelRect.minY + inset))
        cross.line(to: CGPoint(x: cancelRect.maxX - inset, y: cancelRect.maxY - inset))
        cross.move(to: CGPoint(x: cancelRect.minX + inset, y: cancelRect.maxY - inset))
        cross.line(to: CGPoint(x: cancelRect.maxX - inset, y: cancelRect.minY + inset))
        cross.lineWidth = 1.4
        cross.lineCapStyle = .round
        cross.stroke()

        accent.withAlphaComponent(0.5).setStroke()
        let path = NSBezierPath(roundedRect: rect, xRadius: rect.height / 2, yRadius: rect.height / 2)
        path.lineWidth = 1
        path.stroke()
    }

    private func drawPill(rect: CGRect, fill: NSColor, stroke: NSColor) {
        let path = NSBezierPath(
            roundedRect: rect,
            xRadius: rect.height / 2,
            yRadius: rect.height / 2
        )
        fill.setFill()
        path.fill()
        stroke.setStroke()
        path.lineWidth = 1
        path.stroke()
    }

    private func drawText(
        _ text: String,
        in rect: CGRect,
        font: NSFont,
        color: NSColor,
        alignment: NSTextAlignment = .left,
        lineBreakMode: NSLineBreakMode = .byTruncatingTail
    ) {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = alignment
        paragraph.lineBreakMode = lineBreakMode
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: color,
            .paragraphStyle: paragraph
        ]
        (text as NSString).draw(in: rect, withAttributes: attributes)
    }

    private func globalPoint(for event: NSEvent) -> CGPoint {
        window?.convertPoint(toScreen: event.locationInWindow) ?? NSEvent.mouseLocation
    }

    private func localRect(fromGlobal rect: CGRect) -> CGRect {
        if let window {
            return window.convertFromScreen(rect)
        }
        return rect.offsetBy(dx: -screen.frame.minX, dy: -screen.frame.minY)
    }

    private func localPoint(fromGlobal point: CGPoint) -> CGPoint {
        if let window {
            return convert(window.convertPoint(fromScreen: point), from: nil)
        }
        return CGPoint(
            x: point.x - screen.frame.minX,
            y: point.y - screen.frame.minY
        )
    }
}
