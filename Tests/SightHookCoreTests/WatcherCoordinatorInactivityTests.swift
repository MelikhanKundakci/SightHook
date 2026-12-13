import Foundation
import XCTest
@testable import SightHookCore

final class WatcherCoordinatorInactivityTests: XCTestCase {
    func testInactivityTriggersOnPixelUnchangedPollsAndResetsOnTextChange() async {
        let clock = TestClock()
        let image = TestImageFactory.solid(width: 160, height: 120, color: (24, 24, 24))
        let capture = MockCaptureProvider(
            windows: [makeTestWindow(id: 100)],
            frame: CapturedFrame(image: image)
        )
        let ocr = MockOCRProvider(fallback: "READY")
        let rules = [TriggerRule(condition: .inactivity(seconds: 60))]
        let watcher = makeWindowWatcher(rules: rules, cooldownSeconds: 0)
        let coordinator = WatcherCoordinator(
            watcher: watcher,
            capture: capture,
            ocr: ocr,
            now: { clock.now() }
        )

        let baseline = await coordinator.poll(force: true)
        XCTAssertTrue(baseline.didRunOCR)
        XCTAssertFalse(baseline.triggered)
        XCTAssertEqual(baseline.unchangedDuration, 0, accuracy: 0.001)

        clock.advance(by: 30)
        let waiting = await coordinator.poll()
        XCTAssertFalse(waiting.didRunOCR)
        XCTAssertTrue(waiting.skippedOCRDueToUnchangedPixels)
        XCTAssertFalse(waiting.triggered)
        XCTAssertEqual(waiting.unchangedDuration, 30, accuracy: 0.001)
        XCTAssertTrue(
            waiting.evaluation?.evaluations.first?.failureReason?.contains("< 60s") ?? false
        )

        clock.advance(by: 31)
        let stalled = await coordinator.poll()
        XCTAssertFalse(stalled.didRunOCR)
        XCTAssertTrue(stalled.skippedOCRDueToUnchangedPixels)
        XCTAssertTrue(stalled.triggered)
        XCTAssertEqual(stalled.unchangedDuration, 61, accuracy: 0.001)
        let matchedText = try? XCTUnwrap(stalled.evaluation?.matchedText)
        XCTAssertEqual(matchedText, "Unchanged for 61s (>= 60s)")
        let ocrCount = await ocr.callCount
        XCTAssertEqual(ocrCount, 1)

        await ocr.setFallbackText("CHANGED")
        let changed = await coordinator.poll(force: true)
        XCTAssertTrue(changed.didRunOCR)
        XCTAssertTrue(changed.didTextChange)
        XCTAssertFalse(changed.triggered)
        XCTAssertEqual(changed.unchangedDuration, 0, accuracy: 0.001)

        clock.advance(by: 61)
        let stalledAgain = await coordinator.poll()
        XCTAssertFalse(stalledAgain.didRunOCR)
        XCTAssertTrue(stalledAgain.triggered)
        XCTAssertEqual(stalledAgain.unchangedDuration, 61, accuracy: 0.001)
    }

    func testInactivityCanTreatWhitespaceChangesAsActivity() async {
        let clock = TestClock()
        let image = TestImageFactory.solid(width: 120, height: 80, color: (30, 30, 30))
        let capture = MockCaptureProvider(
            windows: [makeTestWindow(id: 100)],
            frame: CapturedFrame(image: image)
        )
        let ocr = MockOCRProvider(texts: ["READ Y", "READ  Y"])
        let rules = [
            TriggerRule(
                condition: .inactivity(seconds: 10, ignoresWhitespace: false)
            )
        ]
        let coordinator = WatcherCoordinator(
            watcher: makeWindowWatcher(rules: rules, cooldownSeconds: 0),
            capture: capture,
            ocr: ocr,
            now: { clock.now() }
        )

        _ = await coordinator.poll(force: true)
        clock.advance(by: 8)
        _ = await coordinator.poll(force: true)

        clock.advance(by: 8)
        let result = await coordinator.poll()
        XCTAssertFalse(result.triggered)
        XCTAssertEqual(result.unchangedDuration, 8, accuracy: 0.001)
    }
}
