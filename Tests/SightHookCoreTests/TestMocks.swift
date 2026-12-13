import CoreGraphics
import Foundation
@testable import SightHookCore

actor MockCaptureProvider: CaptureProviding {
    private(set) var windows: [WindowDescriptor]
    private var frame: CapturedFrame
    private var displayFrame: CapturedFrame?
    private var availableWindowsError: CaptureError?
    private var captureError: CaptureError?
    private var displayCaptureError: CaptureError?

    private(set) var availableWindowsCallCount = 0
    private(set) var captureWindowCallCount = 0
    private(set) var captureDisplayCallCount = 0
    private(set) var capturedWindowIDs: [UInt32] = []

    init(
        windows: [WindowDescriptor],
        frame: CapturedFrame,
        displayFrame: CapturedFrame? = nil
    ) {
        self.windows = windows
        self.frame = frame
        self.displayFrame = displayFrame
    }

    func setWindows(_ windows: [WindowDescriptor]) {
        self.windows = windows
    }

    func setFrame(_ frame: CapturedFrame) {
        self.frame = frame
    }

    func setDisplayFrame(_ frame: CapturedFrame?) {
        self.displayFrame = frame
    }

    func setAvailableWindowsError(_ error: CaptureError?) {
        availableWindowsError = error
    }

    func setCaptureError(_ error: CaptureError?) {
        captureError = error
    }

    func setDisplayCaptureError(_ error: CaptureError?) {
        displayCaptureError = error
    }

    func availableWindows() async throws -> [WindowDescriptor] {
        availableWindowsCallCount += 1
        if let availableWindowsError {
            throw availableWindowsError
        }
        return windows
    }

    func captureWindow(id: UInt32) async throws -> CapturedFrame {
        captureWindowCallCount += 1
        capturedWindowIDs.append(id)

        if let captureError {
            throw captureError
        }
        guard windows.contains(where: { $0.id == id }) else {
            throw CaptureError.windowNotFound(id)
        }
        return frame
    }

    func captureDisplayRegion(
        displayID: UInt32,
        normalizedRect: NormalizedRect
    ) async throws -> CapturedFrame {
        captureDisplayCallCount += 1
        if let displayCaptureError {
            throw displayCaptureError
        }
        guard let displayFrame else {
            throw CaptureError.displayNotFound(displayID)
        }
        return displayFrame
    }
}

actor MockOCRProvider: OCRProviding {
    private var texts: [String]
    private var fallbackText: String
    private var failure: OCRError?

    private(set) var callCount = 0
    private(set) var lastOptions: OCRRequestOptions?

    init(texts: [String] = [], fallback: String = "READY") {
        self.texts = texts
        self.fallbackText = fallback
    }

    func setTexts(_ texts: [String]) {
        self.texts = texts
    }

    func setFallbackText(_ text: String) {
        fallbackText = text
    }

    func setFailure(_ failure: OCRError?) {
        self.failure = failure
    }

    func recognizeText(
        in image: CGImage,
        options: OCRRequestOptions
    ) async throws -> OCRResult {
        callCount += 1
        lastOptions = options

        if let failure {
            throw failure
        }

        let text = texts.isEmpty ? fallbackText : texts.removeFirst()
        return OCRResult(
            text: text,
            lines: [
                OCRLine(text: text, confidence: 0.95, boundingBox: .full)
            ],
            averageConfidence: 0.95
        )
    }
}

actor MockFrontmostWindowProvider: FrontmostWindowProviding {
    private var isFrontmost: Bool
    private(set) var callCount = 0
    private(set) var lastTarget: WindowTarget?
    private(set) var lastResolvedWindow: WindowDescriptor?

    init(isFrontmost: Bool = false) {
        self.isFrontmost = isFrontmost
    }

    func setFrontmost(_ isFrontmost: Bool) {
        self.isFrontmost = isFrontmost
    }

    func isTargetFrontmost(
        _ target: WindowTarget,
        resolvedWindow: WindowDescriptor?
    ) async -> Bool {
        callCount += 1
        lastTarget = target
        lastResolvedWindow = resolvedWindow
        return isFrontmost
    }
}

final class TestClock: @unchecked Sendable {
    private let lock = NSLock()
    private var date: Date

    init(_ date: Date = Date(timeIntervalSince1970: 1_700_000_000)) {
        self.date = date
    }

    func now() -> Date {
        lock.lock()
        defer { lock.unlock() }
        return date
    }

    func advance(by seconds: TimeInterval) {
        lock.lock()
        defer { lock.unlock() }
        date = date.addingTimeInterval(seconds)
    }
}

func makeTestWindow(
    id: UInt32,
    title: String = "Build — zsh",
    bundleIdentifier: String? = "com.example.Terminal",
    applicationName: String = "Terminal",
    isOnScreen: Bool = true,
    isMinimized: Bool = false,
    isActive: Bool = false,
    isApplicationHidden: Bool = false,
    processIdentifier: pid_t = 4242,
    frame: ScreenRect = ScreenRect(x: 100, y: 120, width: 900, height: 600),
    windowLayer: Int = 0
) -> WindowDescriptor {
    WindowDescriptor(
        id: id,
        bundleIdentifier: bundleIdentifier,
        applicationName: applicationName,
        title: title,
        frame: frame,
        processIdentifier: processIdentifier,
        isOnScreen: isOnScreen,
        isMinimized: isMinimized,
        isActive: isActive,
        isApplicationHidden: isApplicationHidden,
        windowLayer: windowLayer
    )
}

func makeWindowTarget(
    windowID: UInt32? = 100,
    title: String = "Build — zsh",
    bundleIdentifier: String = "com.example.Terminal"
) -> WindowTarget {
    WindowTarget(
        windowID: windowID,
        bundleIdentifier: bundleIdentifier,
        applicationName: "Terminal",
        windowTitle: title,
        normalizedCrop: .full
    )
}

func makeWindowWatcher(
    windowID: UInt32? = 100,
    title: String = "Build — zsh",
    bundleIdentifier: String = "com.example.Terminal",
    rules: [TriggerRule] = [],
    requiredConsecutiveMatches: Int = 1,
    cooldownSeconds: TimeInterval = 0,
    isOneShot: Bool = false,
    actions: [ActionConfig] = [],
    suppressWhenFrontmost: Bool = true
) -> Watcher {
    Watcher(
        name: "Test Watcher",
        target: WatcherTarget(
            window: makeWindowTarget(
                windowID: windowID,
                title: title,
                bundleIdentifier: bundleIdentifier
            )
        ),
        pollingInterval: .oneSecond,
        rules: rules,
        requiredConsecutiveMatches: requiredConsecutiveMatches,
        cooldown: CooldownPolicy(seconds: cooldownSeconds, isOneShot: isOneShot),
        actions: actions,
        suppressWhenFrontmost: suppressWhenFrontmost
    )
}

func makeFixedRegionWatcher(
    displayID: UInt32 = 7,
    rules: [TriggerRule] = []
) -> Watcher {
    Watcher(
        name: "Fixed Region",
        target: WatcherTarget(
            fixedRegion: FixedScreenRegion(
                displayID: displayID,
                displayName: "Test Display",
                normalizedCrop: NormalizedRect(x: 0.25, y: 0.25, width: 0.5, height: 0.5)
            )
        ),
        pollingInterval: .oneSecond,
        rules: rules,
        cooldown: CooldownPolicy(seconds: 0, isOneShot: false)
    )
}
