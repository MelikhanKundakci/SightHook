@preconcurrency import Carbon
@preconcurrency import ScreenCaptureKit
import AppKit
import SightHookCore

@MainActor
final class RegionSelectionController {
    private struct ScreenPanel {
        let screen: NSScreen
        let displayID: CGDirectDisplayID
        let panel: SelectionOverlayPanel
        let view: SelectionOverlayView
    }

    private(set) var mode: RegionSelectionMode = .window
    private(set) var hoveredWindow: WindowDescriptor?
    private(set) var lockedWindow: WindowDescriptor?
    private(set) var selectionRect: CGRect?
    private(set) var activeScreenID: CGDirectDisplayID?
    private(set) var isDragging = false
    private(set) var hoveredPoint: CGPoint?

    let windows: [WindowDescriptor]

    private let panelCompletion: (RegionSelectionResult?) -> Void
    private let primaryDisplayHeight: CGFloat
    private var windowFrames: [UInt32: CGRect] = [:]
    private var windowOrder: [UInt32: Int] = [:]
    private var panels: [ScreenPanel] = []
    private var selectionStart: CGPoint?
    private var dragScreen: NSScreen?
    private var appIconCache: [pid_t: NSImage] = [:]
    private var backdrops: [CGDirectDisplayID: SelectionBackdropSnapshot] = [:]
    private var backdropTask: Task<Void, Never>?
    private var isFinished = false
    private var keyMonitor: Any?
    private var isCursorPushed = false
    private nonisolated(unsafe) var overlayHotKeyRefs: [EventHotKeyRef] = []
    private nonisolated(unsafe) var overlayHotKeyHandler: EventHandlerRef?

    init(
        windows: [WindowDescriptor],
        completion: @escaping (RegionSelectionResult?) -> Void
    ) {
        self.windows = windows
        self.panelCompletion = completion

        let primaryScreen = NSScreen.screens.first(where: { $0.frame.origin == .zero })
            ?? NSScreen.screens.first
        self.primaryDisplayHeight = primaryScreen?.frame.height ?? 0

        for window in windows where window.isOnScreen {
            windowFrames[window.id] = CoordinateMath.appKitGlobalRect(
                fromCGGlobal: window.frame.cgRect,
                primaryDisplayHeight: primaryDisplayHeight
            )
        }

        let windowList = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements],
            kCGNullWindowID
        ) as? [[String: Any]] ?? []
        let ownPID = ProcessInfo.processInfo.processIdentifier
        for (order, info) in windowList.enumerated() {
            guard let number = info[kCGWindowNumber as String] as? NSNumber,
                  let layer = info[kCGWindowLayer as String] as? NSNumber,
                  layer.intValue == 0,
                  let alpha = info[kCGWindowAlpha as String] as? NSNumber,
                  alpha.doubleValue > 0.05,
                  let ownerPID = info[kCGWindowOwnerPID as String] as? NSNumber,
                  ownerPID.int32Value != ownPID else {
                continue
            }

            let id = number.uint32Value
            if windowFrames[id] != nil {
                windowOrder[id] = order
            }
        }
    }

    deinit {
        for reference in overlayHotKeyRefs {
            UnregisterEventHotKey(reference)
        }
        if let overlayHotKeyHandler {
            RemoveEventHandler(overlayHotKeyHandler)
        }
    }

    func show() {
        guard panels.isEmpty, !isFinished else {
            return
        }

        for screen in NSScreen.screens {
            let panel = SelectionOverlayPanel(
                contentRect: screen.frame,
                styleMask: [.borderless],
                backing: .buffered,
                defer: false
            )
            panel.level = .screenSaver
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
            // A non-zero alpha (0.005 is visually invisible) keeps every pixel
            // hit-testable. `.clear` produces alpha 0.0 pixels that
            // WindowServer treats as click-through holes.
            panel.backgroundColor = NSColor(white: 0, alpha: 0.005)
            panel.isOpaque = false
            panel.ignoresMouseEvents = false
            panel.hasShadow = false
            panel.hidesOnDeactivate = false
            panel.isMovable = false
            panel.isMovableByWindowBackground = false
            panel.isReleasedWhenClosed = false
            panel.acceptsMouseMovedEvents = true
            panel.setFrame(screen.frame, display: false)

            let overlayView = SelectionOverlayView(
                frame: NSRect(origin: .zero, size: screen.frame.size),
                screen: screen,
                controller: self
            )
            overlayView.autoresizingMask = [.width, .height]
            panel.contentView = overlayView
            panel.initialFirstResponder = overlayView

            panels.append(ScreenPanel(
                screen: screen,
                displayID: Self.displayID(for: screen),
                panel: panel,
                view: overlayView
            ))
        }

        let mouseLocation = NSEvent.mouseLocation
        let initialScreen = screen(containing: mouseLocation)
            ?? NSScreen.main
            ?? NSScreen.screens.first

        hoveredPoint = mouseLocation
        activeScreenID = initialScreen.map(Self.displayID(for:))
        if let initialScreen {
            hoveredWindow = window(at: mouseLocation, on: initialScreen)
        }

        for panel in panels {
            panel.panel.orderFrontRegardless()
        }

        AppActivation.activate()
        NSApp.activate(ignoringOtherApps: true)

        if let activePanel = panels.first(where: { $0.displayID == activeScreenID }) {
            activePanel.panel.makeKeyAndOrderFront(nil)
            activePanel.panel.makeFirstResponder(activePanel.view)

            // Popover dismissal or the activation hand-off can steal key
            // status on the next runloop tick; re-assert it once.
            Task { @MainActor [weak self] in
                guard let self, !self.isFinished,
                      let activePanel = self.panels.first(where: {
                          $0.displayID == self.activeScreenID
                      }) else {
                    return
                }
                AppActivation.activate()
                activePanel.panel.makeKeyAndOrderFront(nil)
                activePanel.panel.makeFirstResponder(activePanel.view)
            }
        }

        installKeyMonitor()
        installHotKeys()
        startBackdropCapture()

        if !isCursorPushed {
            NSCursor.crosshair.push()
            isCursorPushed = true
        }

        refresh()
    }

    private func installKeyMonitor() {
        guard keyMonitor == nil else {
            return
        }

        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { [weak self] event in
            guard let self, !self.isFinished else {
                return event
            }

            switch Int(event.keyCode) {
            case kVK_Escape:
                self.cancel()
                return nil
            case kVK_Tab:
                self.toggleMode()
                return nil
            default:
                return event
            }
        }
    }

    private func installHotKeys() {
        guard overlayHotKeyHandler == nil else {
            return
        }

        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )

        let status = InstallEventHandler(
            GetApplicationEventTarget(),
            sighthookOverlayHotKeyHandler,
            1,
            &eventType,
            Unmanaged.passUnretained(self).toOpaque(),
            &overlayHotKeyHandler
        )

        guard status == noErr else {
            overlayHotKeyHandler = nil
            return
        }

        registerHotKey(id: overlayEscapeHotKeyID, keyCode: UInt32(kVK_Escape))
        registerHotKey(id: overlayTabHotKeyID, keyCode: UInt32(kVK_Tab))
    }

    private func registerHotKey(id: UInt32, keyCode: UInt32) {
        var reference: EventHotKeyRef?
        let hotKeyID = EventHotKeyID(
            signature: overlayHotKeySignature,
            id: id
        )

        let status = RegisterEventHotKey(
            keyCode,
            0,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &reference
        )

        if status == noErr, let reference {
            overlayHotKeyRefs.append(reference)
        }
    }

    private func uninstallHotKeys() {
        for reference in overlayHotKeyRefs {
            UnregisterEventHotKey(reference)
        }
        overlayHotKeyRefs.removeAll()

        if let overlayHotKeyHandler {
            RemoveEventHandler(overlayHotKeyHandler)
            self.overlayHotKeyHandler = nil
        }
    }

    private func refreshKeyPanel() {
        guard let activeScreenID,
              let activePanel = panels.first(where: { $0.displayID == activeScreenID }) else {
            return
        }

        if !activePanel.panel.isKeyWindow {
            activePanel.panel.makeKey()
        }
        activePanel.panel.makeFirstResponder(activePanel.view)
    }

    func cancel() {
        finish(with: nil)
    }

    func toggleMode() {
        guard !isFinished else {
            return
        }

        mode = mode == .window ? .fixedScreenRegion : .window
        resetDrag()

        let mouseLocation = NSEvent.mouseLocation
        if let screen = screen(containing: mouseLocation) {
            activeScreenID = Self.displayID(for: screen)
            hoveredWindow = mode == .window
                ? window(at: mouseLocation, on: screen)
                : nil
        } else {
            hoveredWindow = nil
        }

        refreshKeyPanel()
        refresh()
    }

    func updateHover(globalPoint: CGPoint, screen: NSScreen) {
        guard !isFinished else {
            return
        }

        hoveredPoint = globalPoint

        let previousScreenID = activeScreenID
        let previousHoveredID = hoveredWindow?.id

        activeScreenID = Self.displayID(for: screen)

        if !isDragging {
            hoveredWindow = mode == .window
                ? window(at: globalPoint, on: screen)
                : nil
        }
        refreshKeyPanel()

        let screenChanged = previousScreenID != activeScreenID
        let hoveredChanged = previousHoveredID != hoveredWindow?.id
        let loupeReady = backdrops[Self.displayID(for: screen)] != nil
        if screenChanged || hoveredChanged || loupeReady {
            refresh()
        }
    }

    func beginDrag(globalPoint: CGPoint, screen: NSScreen) -> Bool {
        guard !isFinished, !isDragging else {
            return false
        }

        let targetWindow: WindowDescriptor?
        switch mode {
        case .window:
            guard let candidate = window(at: globalPoint, on: screen) else {
                return false
            }
            targetWindow = candidate
        case .fixedScreenRegion:
            let frame = screen.frame
            let isInside = globalPoint.x >= frame.minX
                && globalPoint.x <= frame.maxX
                && globalPoint.y >= frame.minY
                && globalPoint.y <= frame.maxY
            guard isInside else {
                return false
            }
            targetWindow = nil
        }

        dragScreen = screen
        activeScreenID = Self.displayID(for: screen)
        hoveredPoint = globalPoint
        lockedWindow = targetWindow
        hoveredWindow = targetWindow
        selectionStart = globalPoint
        selectionRect = CGRect(origin: globalPoint, size: .zero)
        isDragging = true
        refreshKeyPanel()
        refresh()
        return true
    }

    func updateDrag(globalPoint: CGPoint) {
        guard isDragging,
              let selectionStart,
              let dragScreen else {
            return
        }

        hoveredPoint = globalPoint

        var selection = CGRect(
            x: min(selectionStart.x, globalPoint.x),
            y: min(selectionStart.y, globalPoint.y),
            width: abs(globalPoint.x - selectionStart.x),
            height: abs(globalPoint.y - selectionStart.y)
        )

        selection = selection.intersection(dragScreen.frame)

        if mode == .window, let lockedWindow, let frame = appKitFrame(for: lockedWindow) {
            selection = selection.intersection(frame)
        }

        selectionRect = selection.isNull || selection.isEmpty ? nil : selection
        refresh()
    }

    func endDrag() {
        guard isDragging else {
            return
        }

        guard let selection = selectionRect,
              selection.width >= 8,
              selection.height >= 8 else {
            if mode == .window,
               let window = lockedWindow,
               let frame = appKitFrame(for: window) {
                completeWindowSelection(window, selection: frame)
            } else {
                resetDrag()
                NSSound.beep()
                refresh()
            }
            return
        }

        switch mode {
        case .window:
            guard let window = lockedWindow else {
                resetDrag()
                refresh()
                return
            }
            completeWindowSelection(window, selection: selection)

        case .fixedScreenRegion:
            guard let dragScreen else {
                resetDrag()
                refresh()
                return
            }

            let displayID = Self.displayID(for: dragScreen)
            let normalizedCrop = CoordinateMath.normalizedRect(
                forSelectionInAppKit: selection,
                relativeTo: dragScreen.frame
            )
            guard !normalizedCrop.isEmpty else {
                resetDrag()
                NSSound.beep()
                refresh()
                return
            }

            let region = FixedScreenRegion(
                displayID: displayID,
                displayName: dragScreen.localizedName,
                normalizedCrop: normalizedCrop
            )
            let name = "\(dragScreen.localizedName) Region"
            let result = RegionSelectionResult(
                target: WatcherTarget(fixedRegion: region),
                suggestedName: name,
                sourceDescription: name
            )
            finish(with: result)
        }
    }

    private func completeWindowSelection(
        _ window: WindowDescriptor,
        selection: CGRect
    ) {
        guard let frame = appKitFrame(for: window) else {
            resetDrag()
            refresh()
            return
        }

        let normalizedCrop = CoordinateMath.normalizedRect(
            forSelectionInAppKit: selection,
            relativeTo: frame
        )
        guard !normalizedCrop.isEmpty else {
            resetDrag()
            NSSound.beep()
            refresh()
            return
        }

        let applicationName = window.applicationName?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .nilIfEmpty ?? "Application"
        let windowTitle = window.title
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .nilIfEmpty ?? applicationName
        let target = WindowTarget(
            windowID: window.id,
            bundleIdentifier: window.bundleIdentifier,
            applicationName: applicationName,
            windowTitle: windowTitle,
            normalizedCrop: normalizedCrop,
            lastKnownFrame: window.frame
        )
        let name = truncated("\(applicationName) — \(windowTitle)", limit: 64)
        let result = RegionSelectionResult(
            target: WatcherTarget(window: target),
            suggestedName: name,
            sourceDescription: name
        )
        finish(with: result)
    }

    func appKitFrame(for window: WindowDescriptor) -> CGRect? {
        windowFrames[window.id]
    }

    func isActive(screen: NSScreen) -> Bool {
        activeScreenID == Self.displayID(for: screen)
    }

    func appIcon(for window: WindowDescriptor) -> NSImage? {
        if let cached = appIconCache[window.processIdentifier] {
            return cached
        }

        var icon = NSRunningApplication(
            processIdentifier: window.processIdentifier
        )?.icon

        if icon == nil,
           let bundleIdentifier = window.bundleIdentifier,
           let applicationURL = NSWorkspace.shared.urlForApplication(
               withBundleIdentifier: bundleIdentifier
           ) {
            icon = NSWorkspace.shared.icon(forFile: applicationURL.path)
        }

        if let icon {
            appIconCache[window.processIdentifier] = icon
        }
        return icon
    }

    func pointSizeDescription(for selection: CGRect) -> String {
        let width = max(0, Int(selection.width.rounded()))
        let height = max(0, Int(selection.height.rounded()))
        return "\(width) × \(height) pt"
    }

    func cursorDescription(for point: CGPoint) -> String {
        "\(Int(point.x.rounded())), \(Int(point.y.rounded()))"
    }

    func backdrop(for screen: NSScreen) -> SelectionBackdropSnapshot? {
        backdrops[Self.displayID(for: screen)]
    }

    /// Captures one full-display image per screen so the loupe can follow the
    /// cursor without per-move captures. Runs after the panels are on screen,
    /// never blocks presentation, and silently yields no loupe on failure.
    private func startBackdropCapture() {
        guard backdropTask == nil, backdrops.isEmpty else {
            return
        }
        guard CGPreflightScreenCaptureAccess() else {
            return
        }

        let targets = panels.map { (displayID: $0.displayID, frame: $0.screen.frame) }
        backdropTask = Task { @MainActor [weak self] in
            defer { self?.backdropTask = nil }

            let deadline = ContinuousClock.now + .seconds(4)
            do {
                let content = try await SCShareableContent.excludingDesktopWindows(
                    false,
                    onScreenWindowsOnly: true
                )
                guard let self, !self.isFinished else {
                    return
                }

                let ownProcessID = ProcessInfo.processInfo.processIdentifier
                let ownWindows = content.windows.filter {
                    $0.owningApplication?.processID == ownProcessID
                }

                for target in targets {
                    guard !self.isFinished,
                          ContinuousClock.now < deadline,
                          let display = content.displays.first(where: {
                              $0.displayID == target.displayID
                          }) else {
                        continue
                    }

                    guard let image = await Self.captureBackdrop(
                        display: display,
                        excluding: ownWindows
                    ) else {
                        continue
                    }
                    guard !self.isFinished else {
                        return
                    }

                    self.backdrops[target.displayID] = SelectionBackdropSnapshot(
                        image: image,
                        screenFrame: target.frame
                    )
                    self.refresh()
                }
            } catch {
                // A failed or slow capture simply disables the loupe.
            }
        }
    }

    private static func captureBackdrop(
        display: SCDisplay,
        excluding ownWindows: [SCWindow]
    ) async -> CGImage? {
        let filter = SCContentFilter(display: display, excludingWindows: ownWindows)
        let configuration = SCStreamConfiguration()
        configuration.showsCursor = false
        configuration.scalesToFit = false
        configuration.ignoreShadowsDisplay = true
        configuration.captureResolution = .best
        configuration.width = max(1, display.width)
        configuration.height = max(1, display.height)

        do {
            return try await SCScreenshotManager.captureImage(
                contentFilter: filter,
                configuration: configuration
            )
        } catch {
            return nil
        }
    }

    func refresh() {
        for panel in panels {
            panel.view.needsDisplay = true
        }
    }

    private func resetDrag() {
        isDragging = false
        selectionStart = nil
        selectionRect = nil
        lockedWindow = nil
        dragScreen = nil
    }

    private func finish(with result: RegionSelectionResult?) {
        guard !isFinished else {
            return
        }
        isFinished = true

        backdropTask?.cancel()
        backdropTask = nil
        backdrops.removeAll()
        hoveredPoint = nil

        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }

        uninstallHotKeys()

        if isCursorPushed {
            NSCursor.pop()
            isCursorPushed = false
        }

        for panel in panels {
            panel.panel.orderOut(nil)
            panel.panel.close()
        }
        panels.removeAll()

        let completion = panelCompletion
        completion(result)
    }

    private func window(
        at globalPoint: CGPoint,
        on screen: NSScreen
    ) -> WindowDescriptor? {
        let containingWindows = windows.filter { window in
            guard window.isOnScreen,
                  window.windowLayer == 0,
                  windowOrder[window.id] != nil,
                  let frame = windowFrames[window.id],
                  frame.intersects(screen.frame),
                  frame.contains(globalPoint) else {
                return false
            }
            return true
        }

        return containingWindows.min { lhs, rhs in
            let lhsOrder = windowOrder[lhs.id] ?? Int.max
            let rhsOrder = windowOrder[rhs.id] ?? Int.max
            if lhsOrder != rhsOrder {
                return lhsOrder < rhsOrder
            }

            let lhsArea = (windowFrames[lhs.id]?.width ?? 0)
                * (windowFrames[lhs.id]?.height ?? 0)
            let rhsArea = (windowFrames[rhs.id]?.width ?? 0)
                * (windowFrames[rhs.id]?.height ?? 0)
            if abs(lhsArea - rhsArea) < 0.5 {
                return lhs.id < rhs.id
            }
            return lhsArea < rhsArea
        }
    }

    private func screen(containing point: CGPoint) -> NSScreen? {
        if let exact = NSScreen.screens.first(where: { screen in
            let frame = screen.frame
            return point.x >= frame.minX
                && point.x <= frame.maxX
                && point.y >= frame.minY
                && point.y <= frame.maxY
        }) {
            return exact
        }

        return NSScreen.screens.min {
            distanceSquared(from: point, to: $0.frame) < distanceSquared(from: point, to: $1.frame)
        }
    }

    private func distanceSquared(from point: CGPoint, to rect: CGRect) -> CGFloat {
        let dx: CGFloat
        if point.x < rect.minX {
            dx = rect.minX - point.x
        } else if point.x > rect.maxX {
            dx = point.x - rect.maxX
        } else {
            dx = 0
        }

        let dy: CGFloat
        if point.y < rect.minY {
            dy = rect.minY - point.y
        } else if point.y > rect.maxY {
            dy = point.y - rect.maxY
        } else {
            dy = 0
        }

        return dx * dx + dy * dy
    }

    private static func displayID(for screen: NSScreen) -> CGDirectDisplayID {
        let key = NSDeviceDescriptionKey("NSScreenNumber")
        return (screen.deviceDescription[key] as? NSNumber)?.uint32Value ?? 0
    }

    private func truncated(_ text: String, limit: Int) -> String {
        guard text.count > limit else {
            return text
        }
        return String(text.prefix(limit - 1)) + "…"
    }
}

private final class SelectionOverlayPanel: NSWindow {
    override var canBecomeKey: Bool {
        true
    }

    override var canBecomeMain: Bool {
        true
    }

    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }
}

private let overlayHotKeySignature: OSType = 0x5348_4F56
private let overlayEscapeHotKeyID: UInt32 = 1
private let overlayTabHotKeyID: UInt32 = 2

private func sighthookOverlayHotKeyHandler(
    _ nextHandler: EventHandlerCallRef?,
    _ event: EventRef?,
    _ userData: UnsafeMutableRawPointer?
) -> OSStatus {
    guard let event, let userData else {
        return OSStatus(eventNotHandledErr)
    }

    var hotKeyID = EventHotKeyID()
    let status = withUnsafeMutablePointer(to: &hotKeyID) { pointer in
        GetEventParameter(
            event,
            EventParamName(kEventParamDirectObject),
            EventParamType(typeEventHotKeyID),
            nil,
            MemoryLayout<EventHotKeyID>.size,
            nil,
            pointer
        )
    }

    guard status == noErr,
          hotKeyID.signature == overlayHotKeySignature else {
        return OSStatus(eventNotHandledErr)
    }

    let controller = Unmanaged<RegionSelectionController>
        .fromOpaque(userData)
        .takeUnretainedValue()

    switch hotKeyID.id {
    case overlayEscapeHotKeyID:
        Task { @MainActor in
            controller.cancel()
        }
        return noErr
    case overlayTabHotKeyID:
        Task { @MainActor in
            controller.toggleMode()
        }
        return noErr
    default:
        return OSStatus(eventNotHandledErr)
    }
}

private extension String {
    var nilIfEmpty: String? {
        isEmpty ? nil : self
    }
}
