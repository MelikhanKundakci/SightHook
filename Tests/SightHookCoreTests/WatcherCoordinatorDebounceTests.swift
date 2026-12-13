import CoreGraphics
import Foundation
import XCTest
@testable import SightHookCore

final class WatcherCoordinatorDebounceTests: XCTestCase {
    func testTextChangeDebounceConfirmsOnSecondStablePollAndDoesNotRefire() async {
        let ocr = MockOCRProvider(texts: ["alpha", "beta", "beta", "beta"])
        let coordinator = makeCoordinator(
            rules: [TriggerRule(condition: .textChange(.init()))],
            requiredConsecutiveMatches: 2,
            ocr: ocr
        )

        let first = await coordinator.poll(force: true)
        XCTAssertFalse(first.triggered)
        XCTAssertEqual(first.consecutiveMatches, 0)

        let second = await coordinator.poll(force: true)
        XCTAssertFalse(second.triggered, "A single changed poll must not trigger a debounced rule")
        XCTAssertEqual(second.consecutiveMatches, 1)

        let third = await coordinator.poll(force: true)
        XCTAssertTrue(third.triggered, "Stable changed text should confirm on the second poll")
        XCTAssertEqual(third.consecutiveMatches, 0)
        XCTAssertFalse(third.didTextChange)
        XCTAssertEqual(third.historyEntry?.isTriggered, true)

        let fourth = await coordinator.poll(force: true)
        XCTAssertFalse(fourth.triggered, "Unchanged text must not re-fire")
        XCTAssertEqual(fourth.consecutiveMatches, 0)
    }

    func testTextChangeDebounceWithThreeConsecutiveMatches() async {
        let ocr = MockOCRProvider(texts: ["one", "two", "two", "two"])
        let coordinator = makeCoordinator(
            rules: [TriggerRule(condition: .textChange(.init()))],
            requiredConsecutiveMatches: 3,
            ocr: ocr
        )

        let first = await coordinator.poll(force: true)
        XCTAssertFalse(first.triggered)

        let second = await coordinator.poll(force: true)
        XCTAssertFalse(second.triggered)
        XCTAssertEqual(second.consecutiveMatches, 1)

        let third = await coordinator.poll(force: true)
        XCTAssertFalse(third.triggered)
        XCTAssertEqual(third.consecutiveMatches, 2)

        let fourth = await coordinator.poll(force: true)
        XCTAssertTrue(fourth.triggered)
        XCTAssertEqual(fourth.consecutiveMatches, 0)
    }

    func testRevertingToBaselineResetsConsecutiveMatches() async {
        let ocr = MockOCRProvider(texts: ["alpha", "beta", "alpha", "beta"])
        let coordinator = makeCoordinator(
            rules: [TriggerRule(condition: .textChange(.init()))],
            requiredConsecutiveMatches: 2,
            ocr: ocr
        )

        _ = await coordinator.poll(force: true)
        let changed = await coordinator.poll(force: true)
        XCTAssertEqual(changed.consecutiveMatches, 1)

        let reverted = await coordinator.poll(force: true)
        XCTAssertFalse(reverted.triggered)
        XCTAssertEqual(reverted.consecutiveMatches, 0, "Reverting to the baseline must reset the debounce")

        let changedAgain = await coordinator.poll(force: true)
        XCTAssertFalse(changedAgain.triggered)
        XCTAssertEqual(changedAgain.consecutiveMatches, 1)
    }

    func testSingleConsecutiveMatchTextChangeStillFiresExactlyOnce() async {
        let ocr = MockOCRProvider(texts: ["alpha", "beta", "beta"])
        let coordinator = makeCoordinator(
            rules: [TriggerRule(condition: .textChange(.init()))],
            requiredConsecutiveMatches: 1,
            ocr: ocr
        )

        let first = await coordinator.poll(force: true)
        XCTAssertFalse(first.triggered)

        let changed = await coordinator.poll(force: true)
        XCTAssertTrue(changed.triggered)
        XCTAssertTrue(changed.didTextChange)

        let unchanged = await coordinator.poll(force: true)
        XCTAssertFalse(unchanged.triggered, "Unchanged text must not re-fire a textChange rule")
    }

    func testInitRestoresPersistedLastTriggeredAtAndAutoPause() async {
        let triggeredAt = Date(timeIntervalSince1970: 1_700_000_500)
        var watcher = makeWindowWatcher(
            rules: [TriggerRule(condition: .contains(.init(text: "READY")))],
            isOneShot: true
        )
        watcher.lastTriggeredAt = triggeredAt
        watcher.isAutoPaused = true

        let capture = MockCaptureProvider(
            windows: [makeTestWindow(id: 100)],
            frame: CapturedFrame(image: TestImageFactory.solid(width: 80, height: 60, color: (20, 20, 20)))
        )
        let coordinator = WatcherCoordinator(
            watcher: watcher,
            capture: capture,
            ocr: MockOCRProvider(fallback: "READY")
        )

        let snapshot = await coordinator.snapshot()
        XCTAssertEqual(snapshot.lastTriggeredAt, triggeredAt)
        XCTAssertTrue(snapshot.isAutoPaused)
        XCTAssertEqual(snapshot.status, .paused)

        let result = await coordinator.poll(force: true)
        XCTAssertEqual(result.status, .paused)
        XCTAssertEqual(result.lastTriggeredAt, triggeredAt)
        XCTAssertFalse(result.didCapture)
    }

    func testOCRRequestOptionsChangeInvalidatesPreviousFrame() async {
        let image = TestImageFactory.solid(width: 160, height: 120, color: (32, 32, 32))
        let capture = MockCaptureProvider(
            windows: [makeTestWindow(id: 100)],
            frame: CapturedFrame(image: image)
        )
        let ocr = MockOCRProvider(fallback: "READY")
        let watcher = makeWindowWatcher()
        let coordinator = WatcherCoordinator(watcher: watcher, capture: capture, ocr: ocr)

        let first = await coordinator.poll()
        XCTAssertTrue(first.didRunOCR)

        let unchanged = await coordinator.poll()
        XCTAssertTrue(unchanged.skippedOCRDueToUnchangedPixels)

        var updated = watcher
        updated.ocrOptions = OCRRequestOptions(accuracy: .fast, boostsContrast: true)
        await coordinator.updateWatcher(updated)

        let afterChange = await coordinator.poll()
        XCTAssertTrue(afterChange.didRunOCR)
        XCTAssertFalse(afterChange.skippedOCRDueToUnchangedPixels)
    }

    func testTriggerWithTextChangeMarksReturnedHistoryEntryTriggered() async {
        let coordinator = makeCoordinator(
            rules: [TriggerRule(condition: .contains(.init(text: "READY")))],
            requiredConsecutiveMatches: 1,
            ocr: MockOCRProvider(fallback: "READY")
        )

        let result = await coordinator.poll(force: true)
        XCTAssertTrue(result.triggered)
        XCTAssertTrue(result.didTextChange)
        XCTAssertEqual(result.historyEntry?.isTriggered, true)
        XCTAssertEqual(result.historyEntry?.match, "READY")

        let history = await coordinator.history
        XCTAssertEqual(history.count, 1)
        XCTAssertTrue(history[0].isTriggered)
    }

    func testTriggerWithoutTextChangeAppendsNewEntryInsteadOfMutatingOldOne() async {
        let clock = TestClock()
        let ocr = MockOCRProvider(texts: ["alpha", "beta", "beta"])
        let capture = MockCaptureProvider(
            windows: [makeTestWindow(id: 100)],
            frame: CapturedFrame(image: TestImageFactory.solid(width: 160, height: 120, color: (30, 30, 30)))
        )
        let rules = [TriggerRule(condition: .textChange(.init()))]
        let watcher = makeWindowWatcher(rules: rules, requiredConsecutiveMatches: 2)
        let coordinator = WatcherCoordinator(
            watcher: watcher,
            capture: capture,
            ocr: ocr,
            now: { clock.now() }
        )

        let firstTimestamp = clock.now()
        _ = await coordinator.poll(force: true)

        clock.advance(by: 1)
        let secondTimestamp = clock.now()
        let second = await coordinator.poll(force: true)
        XCTAssertFalse(second.triggered)
        XCTAssertTrue(second.didTextChange)

        clock.advance(by: 1)
        let thirdTimestamp = clock.now()
        let third = await coordinator.poll(force: true)
        XCTAssertTrue(third.triggered)
        XCTAssertFalse(third.didTextChange)

        let history = await coordinator.history
        XCTAssertEqual(history.count, 3)
        XCTAssertEqual(history[0].timestamp, firstTimestamp)

        // The debounce-confirmation trigger must not rewrite the older beta row.
        XCTAssertEqual(history[1].timestamp, secondTimestamp)
        XCTAssertFalse(history[1].isTriggered)
        XCTAssertTrue(history[1].diff.hasChanges)

        XCTAssertEqual(history[2].timestamp, thirdTimestamp)
        XCTAssertTrue(history[2].isTriggered)
        XCTAssertFalse(history[2].diff.hasChanges)
        XCTAssertEqual(history[2].text, "beta")
    }

    func testWhitespaceOnlyChangeCountsWhenRuleIsStrict() async {
        let strictOCR = MockOCRProvider(texts: ["a b", "a\nb"])
        let strictCoordinator = makeCoordinator(
            rules: [TriggerRule(condition: .textChange(.init(ignoresWhitespace: false)))],
            requiredConsecutiveMatches: 1,
            ocr: strictOCR
        )

        _ = await strictCoordinator.poll(force: true)
        let strictResult = await strictCoordinator.poll(force: true)
        XCTAssertTrue(strictResult.didTextChange)
        XCTAssertTrue(strictResult.triggered)

        let looseOCR = MockOCRProvider(texts: ["a b", "a\nb"])
        let looseCoordinator = makeCoordinator(
            rules: [TriggerRule(condition: .textChange(.init(ignoresWhitespace: true)))],
            requiredConsecutiveMatches: 1,
            ocr: looseOCR
        )

        _ = await looseCoordinator.poll(force: true)
        let looseResult = await looseCoordinator.poll(force: true)
        XCTAssertFalse(looseResult.didTextChange)
        XCTAssertFalse(looseResult.triggered)
    }

    func testUpdateWatcherWithResumeClearsAutoPause() async {
        var watcher = makeWindowWatcher(
            rules: [TriggerRule(condition: .contains(.init(text: "READY")))],
            isOneShot: true
        )
        watcher.isAutoPaused = true

        let capture = MockCaptureProvider(
            windows: [makeTestWindow(id: 100)],
            frame: CapturedFrame(image: TestImageFactory.solid(width: 80, height: 60, color: (20, 20, 20)))
        )
        let coordinator = WatcherCoordinator(
            watcher: watcher,
            capture: capture,
            ocr: MockOCRProvider(fallback: "READY")
        )

        var snapshot = await coordinator.snapshot()
        XCTAssertTrue(snapshot.isAutoPaused)
        XCTAssertEqual(snapshot.status, .paused)

        var resumed = watcher
        resumed.isAutoPaused = false
        await coordinator.updateWatcher(resumed)

        snapshot = await coordinator.snapshot()
        XCTAssertFalse(snapshot.isAutoPaused)
        XCTAssertNotEqual(snapshot.status, .paused)

        let result = await coordinator.poll(force: true)
        XCTAssertTrue(result.triggered)
        XCTAssertTrue(result.isAutoPaused, "A one-shot watcher re-pauses after firing")

        let current = await coordinator.currentWatcher
        XCTAssertTrue(current.isAutoPaused)
    }

    func testUpdateWatcherToNonOneShotClearsPersistedAutoPause() async {
        var watcher = makeWindowWatcher(rules: [], isOneShot: true)
        watcher.isAutoPaused = true

        let capture = MockCaptureProvider(
            windows: [makeTestWindow(id: 100)],
            frame: CapturedFrame(image: TestImageFactory.solid(width: 80, height: 60, color: (20, 20, 20)))
        )
        let coordinator = WatcherCoordinator(
            watcher: watcher,
            capture: capture,
            ocr: MockOCRProvider(fallback: "READY")
        )

        var updated = watcher
        updated.cooldown = CooldownPolicy(seconds: 0, isOneShot: false)
        updated.isAutoPaused = true
        await coordinator.updateWatcher(updated)

        let snapshot = await coordinator.snapshot()
        XCTAssertFalse(snapshot.isAutoPaused)
        XCTAssertEqual(snapshot.status, .idle)

        let current = await coordinator.currentWatcher
        XCTAssertFalse(current.isAutoPaused)
    }

    func testTargetChangeClearsCachedFrameAndLastText() async {
        let image = TestImageFactory.solid(width: 160, height: 120, color: (30, 30, 30))
        let capture = MockCaptureProvider(
            windows: [makeTestWindow(id: 100)],
            frame: CapturedFrame(image: image)
        )
        let ocr = MockOCRProvider(fallback: "READY")
        let watcher = makeWindowWatcher()
        let coordinator = WatcherCoordinator(watcher: watcher, capture: capture, ocr: ocr)

        _ = await coordinator.poll()
        let unchanged = await coordinator.poll()
        XCTAssertTrue(unchanged.skippedOCRDueToUnchangedPixels)

        var updated = watcher
        updated.target = WatcherTarget(
            window: WindowTarget(
                windowID: 200,
                bundleIdentifier: "com.example.Terminal",
                applicationName: "Terminal",
                windowTitle: "Build — zsh",
                normalizedCrop: .full
            )
        )
        await capture.setWindows([makeTestWindow(id: 200)])
        await coordinator.updateWatcher(updated)

        let afterChange = await coordinator.poll()
        XCTAssertTrue(afterChange.didRunOCR)
        XCTAssertFalse(afterChange.skippedOCRDueToUnchangedPixels)
        XCTAssertEqual(afterChange.resolvedWindow?.id, 200)
    }

    func testUpdateWatcherMidPollBailsWithoutRunningStaleWork() async throws {
        let blockingCapture = BlockingCaptureProvider(
            windows: [makeTestWindow(id: 100)],
            frame: CapturedFrame(image: TestImageFactory.solid(width: 80, height: 60, color: (20, 20, 20)))
        )
        let ocr = MockOCRProvider(fallback: "READY")
        let watcher = makeWindowWatcher(
            rules: [TriggerRule(condition: .contains(.init(text: "READY")))]
        )
        let coordinator = WatcherCoordinator(
            watcher: watcher,
            capture: blockingCapture,
            ocr: ocr
        )

        let pollTask = Task { await coordinator.poll(force: true) }

        for _ in 0..<200 {
            if await blockingCapture.hasStarted() {
                break
            }
            try await Task.sleep(nanoseconds: 5_000_000)
        }
        let started = await blockingCapture.hasStarted()
        XCTAssertTrue(started, "The poll should reach the capture await")

        var updated = watcher
        updated.name = "Renamed mid poll"
        updated.isEnabled = false
        await coordinator.updateWatcher(updated)

        await blockingCapture.release()
        let result = await pollTask.value

        XCTAssertFalse(result.didCapture, "A poll invalidated mid-flight must not mutate stale state")
        XCTAssertFalse(result.didRunOCR)
        XCTAssertFalse(result.triggered)

        let ocrCount = await ocr.callCount
        XCTAssertEqual(ocrCount, 0)

        let current = await coordinator.currentWatcher
        XCTAssertEqual(current.name, "Renamed mid poll")
    }

    // MARK: - Helpers

    private func makeCoordinator(
        rules: [TriggerRule],
        requiredConsecutiveMatches: Int,
        ocr: MockOCRProvider
    ) -> WatcherCoordinator {
        let capture = MockCaptureProvider(
            windows: [makeTestWindow(id: 100)],
            frame: CapturedFrame(image: TestImageFactory.solid(width: 160, height: 120, color: (30, 30, 30)))
        )
        let watcher = makeWindowWatcher(
            rules: rules,
            requiredConsecutiveMatches: requiredConsecutiveMatches,
            cooldownSeconds: 0
        )
        return WatcherCoordinator(watcher: watcher, capture: capture, ocr: ocr)
    }
}

private actor BlockingCaptureProvider: CaptureProviding {
    private let windows: [WindowDescriptor]
    private let frame: CapturedFrame
    private var started = false
    private var continuation: CheckedContinuation<Void, Never>?

    init(windows: [WindowDescriptor], frame: CapturedFrame) {
        self.windows = windows
        self.frame = frame
    }

    func hasStarted() -> Bool {
        started
    }

    func release() {
        continuation?.resume()
        continuation = nil
    }

    func availableWindows() async throws -> [WindowDescriptor] {
        windows
    }

    func captureWindow(id: UInt32) async throws -> CapturedFrame {
        started = true
        await withCheckedContinuation { continuation in
            self.continuation = continuation
        }
        return frame
    }

    func captureDisplayRegion(
        displayID: UInt32,
        normalizedRect: NormalizedRect
    ) async throws -> CapturedFrame {
        throw CaptureError.displayNotFound(displayID)
    }
}
