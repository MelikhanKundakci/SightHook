import CoreGraphics
import Foundation
import XCTest
@testable import SightHookCore

final class WatcherCoordinatorTests: XCTestCase {
    func testUnchangedPixelsSkipOCRAndForceCheckBypassesFilter() async {
        let image = TestImageFactory.solid(width: 160, height: 120, color: (40, 40, 40))
        let window = makeTestWindow(id: 100)
        let capture = MockCaptureProvider(
            windows: [window],
            frame: CapturedFrame(image: image)
        )
        let ocr = MockOCRProvider(fallback: "READY")
        let coordinator = WatcherCoordinator(
            watcher: makeWindowWatcher(),
            capture: capture,
            ocr: ocr
        )

        let first = await coordinator.poll()
        XCTAssertTrue(first.didRunOCR)
        XCTAssertFalse(first.skippedOCRDueToUnchangedPixels)
        XCTAssertEqual(first.text, "READY")
        let firstCount = await ocr.callCount
        XCTAssertEqual(firstCount, 1)

        let second = await coordinator.poll()
        XCTAssertFalse(second.didRunOCR)
        XCTAssertTrue(second.skippedOCRDueToUnchangedPixels)
        XCTAssertEqual(second.text, "READY")
        let secondCount = await ocr.callCount
        XCTAssertEqual(secondCount, 1)

        let forced = await coordinator.poll(force: true)
        XCTAssertTrue(forced.didRunOCR)
        XCTAssertFalse(forced.skippedOCRDueToUnchangedPixels)
        let forcedCount = await ocr.callCount
        XCTAssertEqual(forcedCount, 2)
    }

    func testDebounceRequiresConsecutiveMatchingPolls() async {
        let image = TestImageFactory.solid(width: 160, height: 120, color: (25, 25, 25))
        let capture = MockCaptureProvider(
            windows: [makeTestWindow(id: 100)],
            frame: CapturedFrame(image: image)
        )
        let ocr = MockOCRProvider(fallback: "READY")
        let rules = [TriggerRule(condition: .contains(.init(text: "READY")))]
        let watcher = makeWindowWatcher(
            rules: rules,
            requiredConsecutiveMatches: 2,
            cooldownSeconds: 0
        )
        let coordinator = WatcherCoordinator(watcher: watcher, capture: capture, ocr: ocr)

        let first = await coordinator.poll(force: true)
        XCTAssertFalse(first.triggered)
        XCTAssertEqual(first.consecutiveMatches, 1)
        XCTAssertEqual(first.status, .watching)

        let second = await coordinator.poll(force: true)
        XCTAssertTrue(second.triggered)
        XCTAssertEqual(second.status, .triggered)
        XCTAssertEqual(second.consecutiveMatches, 0)
        let callCount = await ocr.callCount
        XCTAssertEqual(callCount, 2)
    }

    func testCooldownSuppressesRepeatedTriggersUntilElapsed() async {
        let clock = TestClock()
        let image = TestImageFactory.solid(width: 160, height: 120, color: (30, 30, 30))
        let capture = MockCaptureProvider(
            windows: [makeTestWindow(id: 100)],
            frame: CapturedFrame(image: image)
        )
        let ocr = MockOCRProvider(fallback: "READY")
        let rules = [TriggerRule(condition: .contains(.init(text: "READY")))]
        let watcher = makeWindowWatcher(rules: rules, cooldownSeconds: 10)
        let coordinator = WatcherCoordinator(
            watcher: watcher,
            capture: capture,
            ocr: ocr,
            now: { clock.now() }
        )

        let first = await coordinator.poll(force: true)
        XCTAssertTrue(first.triggered)

        clock.advance(by: 5)
        let suppressed = await coordinator.poll(force: true)
        XCTAssertFalse(suppressed.triggered)
        XCTAssertEqual(suppressed.status, .watching)

        clock.advance(by: 5)
        let repeated = await coordinator.poll(force: true)
        XCTAssertTrue(repeated.triggered)
        let callCount = await ocr.callCount
        XCTAssertEqual(callCount, 3)
    }

    func testOneShotAutoPausesUntilExplicitlyResumed() async {
        let image = TestImageFactory.solid(width: 160, height: 120, color: (35, 35, 35))
        let capture = MockCaptureProvider(
            windows: [makeTestWindow(id: 100)],
            frame: CapturedFrame(image: image)
        )
        let ocr = MockOCRProvider(fallback: "READY")
        let rules = [TriggerRule(condition: .contains(.init(text: "READY")))]
        let watcher = makeWindowWatcher(
            rules: rules,
            cooldownSeconds: 0,
            isOneShot: true
        )
        let coordinator = WatcherCoordinator(watcher: watcher, capture: capture, ocr: ocr)

        let first = await coordinator.poll(force: true)
        XCTAssertTrue(first.triggered)
        XCTAssertTrue(first.isAutoPaused)

        let snapshotBefore = await coordinator.snapshot()
        XCTAssertTrue(snapshotBefore.isAutoPaused)

        let paused = await coordinator.poll(force: true)
        XCTAssertEqual(paused.status, .paused)
        XCTAssertFalse(paused.triggered)
        XCTAssertFalse(paused.didCapture)
        let pausedOCRCount = await ocr.callCount
        let pausedCaptureCount = await capture.captureWindowCallCount
        XCTAssertEqual(pausedOCRCount, 1)
        XCTAssertEqual(pausedCaptureCount, 1)

        await coordinator.resumeAfterOneShot()
        let resumed = await coordinator.poll(force: true)
        XCTAssertTrue(resumed.triggered)
        let resumedOCRCount = await ocr.callCount
        XCTAssertEqual(resumedOCRCount, 2)
    }

    func testRollingHistoryKeepsLastTwentyChanges() async {
        let texts = (1...25).map { "line \($0)" }
        let ocr = MockOCRProvider(texts: texts)
        let capture = MockCaptureProvider(
            windows: [makeTestWindow(id: 100)],
            frame: CapturedFrame(image: TestImageFactory.solid(width: 100, height: 80, color: (20, 20, 20)))
        )
        let coordinator = WatcherCoordinator(
            watcher: makeWindowWatcher(),
            capture: capture,
            ocr: ocr
        )

        for _ in 0..<25 {
            _ = await coordinator.poll(force: true)
        }

        let history = await coordinator.history
        XCTAssertEqual(history.count, 20)
        XCTAssertEqual(history.first?.text, "line 6")
        XCTAssertEqual(history.first?.previousText, "line 5")
        XCTAssertEqual(history.last?.text, "line 25")
        XCTAssertTrue(history.allSatisfy(\.diff.hasChanges))
        let callCount = await ocr.callCount
        XCTAssertEqual(callCount, 25)

        let snapshot = await coordinator.snapshot()
        XCTAssertEqual(snapshot.historyCount, 20)
    }

    func testWindowLossWarnsWithoutChangingHistoryAndReattachesByTitle() async {
        let frameA = CapturedFrame(
            image: TestImageFactory.solid(width: 120, height: 80, color: (20, 20, 20))
        )
        let frameB = CapturedFrame(
            image: TestImageFactory.solid(width: 120, height: 80, color: (190, 190, 190))
        )
        let originalWindow = makeTestWindow(id: 100, title: "Build — zsh")
        let capture = MockCaptureProvider(windows: [originalWindow], frame: frameA)
        let ocr = MockOCRProvider(fallback: "READY")
        let coordinator = WatcherCoordinator(
            watcher: makeWindowWatcher(title: "Build — zsh"),
            capture: capture,
            ocr: ocr
        )

        let first = await coordinator.poll()
        XCTAssertNil(first.warning)
        XCTAssertEqual(first.resolvedWindow?.id, 100)
        let firstOCRCount = await ocr.callCount
        let firstHistory = await coordinator.history
        XCTAssertEqual(firstOCRCount, 1)
        XCTAssertEqual(firstHistory.count, 1)

        await capture.setWindows([])
        await capture.setCaptureError(.windowNotFound(100))

        let lost = await coordinator.poll()
        XCTAssertEqual(lost.warning, .windowMissing)
        XCTAssertEqual(lost.status, .warning)
        XCTAssertFalse(lost.didCapture)
        let lostOCRCount = await ocr.callCount
        let lostHistory = await coordinator.history
        XCTAssertEqual(lostOCRCount, 1)
        XCTAssertEqual(lostHistory.count, 1)

        await capture.setWindows([makeTestWindow(id: 200, title: "Build — zsh")])
        await capture.setCaptureError(nil)
        await capture.setFrame(frameB)

        let recovered = await coordinator.poll()
        XCTAssertNil(recovered.warning)
        XCTAssertTrue(recovered.didCapture)
        XCTAssertEqual(recovered.resolvedWindow?.id, 200)
        XCTAssertTrue(recovered.didRunOCR)
        let recoveredOCRCount = await ocr.callCount
        XCTAssertEqual(recoveredOCRCount, 2)

        let snapshot = await coordinator.snapshot()
        XCTAssertNil(snapshot.warning)
        XCTAssertEqual(snapshot.status, .watching)
        XCTAssertEqual(snapshot.resolvedWindow?.id, 200)
    }

    func testStageManagerOffscreenWindowShowsAmberWarning() async {
        let offscreenWindow = makeTestWindow(id: 100, isOnScreen: false, isActive: true)
        let capture = MockCaptureProvider(
            windows: [offscreenWindow],
            frame: CapturedFrame(image: TestImageFactory.solid(width: 80, height: 60, color: (20, 20, 20)))
        )
        let ocr = MockOCRProvider(fallback: "READY")
        let coordinator = WatcherCoordinator(
            watcher: makeWindowWatcher(),
            capture: capture,
            ocr: ocr
        )

        let result = await coordinator.poll()

        guard case .windowUnavailable(let reason) = result.warning else {
            return XCTFail("Expected an unavailable-window warning, got \(String(describing: result.warning))")
        }
        XCTAssertTrue(reason.contains("Stage Manager"))
        XCTAssertEqual(result.status, .warning)
        XCTAssertFalse(result.didCapture)
        let captureCount = await capture.captureWindowCallCount
        let ocrCount = await ocr.callCount
        XCTAssertEqual(captureCount, 0)
        XCTAssertEqual(ocrCount, 0)
    }

    func testHiddenApplicationOffscreenWindowShowsHiddenWarning() async {
        let hiddenWindow = makeTestWindow(
            id: 100,
            isOnScreen: false,
            isApplicationHidden: true
        )
        let capture = MockCaptureProvider(
            windows: [hiddenWindow],
            frame: CapturedFrame(image: TestImageFactory.solid(width: 80, height: 60, color: (20, 20, 20)))
        )
        let coordinator = WatcherCoordinator(
            watcher: makeWindowWatcher(),
            capture: capture,
            ocr: MockOCRProvider(fallback: "READY")
        )

        let result = await coordinator.poll()

        guard case .windowUnavailable(let reason) = result.warning else {
            return XCTFail("Expected an unavailable-window warning, got \(String(describing: result.warning))")
        }
        XCTAssertTrue(reason.contains("hidden"))
        XCTAssertFalse(result.didCapture)
    }

    func testMinimizedWindowShowsMinimizedWarning() async {
        let minimizedWindow = makeTestWindow(
            id: 100,
            isOnScreen: false,
            isMinimized: true
        )
        let capture = MockCaptureProvider(
            windows: [minimizedWindow],
            frame: CapturedFrame(image: TestImageFactory.solid(width: 80, height: 60, color: (20, 20, 20)))
        )
        let coordinator = WatcherCoordinator(
            watcher: makeWindowWatcher(),
            capture: capture,
            ocr: MockOCRProvider(fallback: "READY")
        )

        let result = await coordinator.poll()

        guard case .windowUnavailable(let reason) = result.warning else {
            return XCTFail("Expected an unavailable-window warning, got \(String(describing: result.warning))")
        }
        XCTAssertTrue(reason.contains("minimized"))
        XCTAssertFalse(result.didCapture)
    }

    func testMissingPermissionSurfacesWarningWithoutCapturing() async {
        let capture = MockCaptureProvider(
            windows: [],
            frame: CapturedFrame(image: TestImageFactory.solid(width: 80, height: 60, color: (20, 20, 20)))
        )
        await capture.setAvailableWindowsError(.screenRecordingPermissionDenied)
        let ocr = MockOCRProvider(fallback: "READY")
        let coordinator = WatcherCoordinator(
            watcher: makeWindowWatcher(),
            capture: capture,
            ocr: ocr
        )

        let result = await coordinator.poll()

        XCTAssertEqual(result.warning, .screenRecordingPermissionDenied)
        XCTAssertEqual(result.status, .warning)
        XCTAssertFalse(result.didCapture)
        let captureCount = await capture.captureWindowCallCount
        let ocrCount = await ocr.callCount
        XCTAssertEqual(captureCount, 0)
        XCTAssertEqual(ocrCount, 0)
        XCTAssertTrue(result.warningMessage?.contains("Screen Recording") ?? false)
    }

    func testFixedScreenRegionUsesDisplayCapturePath() async {
        let displayFrame = CapturedFrame(
            image: TestImageFactory.solid(width: 120, height: 90, color: (70, 70, 70))
        )
        let capture = MockCaptureProvider(
            windows: [],
            frame: CapturedFrame(image: TestImageFactory.solid(width: 30, height: 30, color: (10, 10, 10))),
            displayFrame: displayFrame
        )
        let ocr = MockOCRProvider(fallback: "READY")
        let rules = [TriggerRule(condition: .contains(.init(text: "READY")))]
        let coordinator = WatcherCoordinator(
            watcher: makeFixedRegionWatcher(displayID: 7, rules: rules),
            capture: capture,
            ocr: ocr
        )

        let result = await coordinator.poll()

        XCTAssertTrue(result.didCapture)
        XCTAssertTrue(result.didRunOCR)
        XCTAssertNil(result.resolvedWindow)
        let displayCaptureCount = await capture.captureDisplayCallCount
        let windowCaptureCount = await capture.captureWindowCallCount
        let ocrCount = await ocr.callCount
        let lastOptions = await ocr.lastOptions
        XCTAssertEqual(displayCaptureCount, 1)
        XCTAssertEqual(windowCaptureCount, 0)
        XCTAssertEqual(ocrCount, 1)
        XCTAssertEqual(lastOptions?.accuracy, .accurate)
        XCTAssertEqual(lastOptions?.automaticallyDetectsLanguage, true)
    }
}
