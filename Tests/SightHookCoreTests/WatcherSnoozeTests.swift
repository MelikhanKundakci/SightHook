import Foundation
import XCTest
@testable import SightHookCore

final class WatcherSnoozeTests: XCTestCase {
    private let baseDate = Date(timeIntervalSince1970: 1_700_000_000)

    func testIsSnoozedBoundaries() {
        var watcher = makeWindowWatcher()

        watcher.snoozedUntil = nil
        XCTAssertFalse(watcher.isSnoozed(at: baseDate))

        watcher.snoozedUntil = baseDate.addingTimeInterval(60)
        XCTAssertTrue(watcher.isSnoozed(at: baseDate))
        XCTAssertTrue(watcher.isSnoozed(at: baseDate.addingTimeInterval(59.9)))
        XCTAssertFalse(watcher.isSnoozed(at: baseDate.addingTimeInterval(60)))
        XCTAssertFalse(watcher.isSnoozed(at: baseDate.addingTimeInterval(61)))
    }

    func testSnoozeDecodesAsNilForLegacyWatchers() throws {
        let watcher = makeWindowWatcher()
        var watcherWithSnooze = watcher
        watcherWithSnooze.snoozedUntil = baseDate.addingTimeInterval(600)

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let object = try XCTUnwrap(
            JSONSerialization.jsonObject(with: encoder.encode(watcherWithSnooze))
                as? [String: Any]
        )
        XCTAssertNotNil(object["snoozedUntil"])

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        var withoutSnooze = object
        withoutSnooze.removeValue(forKey: "snoozedUntil")
        let data = try JSONSerialization.data(withJSONObject: withoutSnooze)
        let decoded = try decoder.decode(Watcher.self, from: data)
        XCTAssertNil(decoded.snoozedUntil)

        let withSnooze = try decoder.decode(
            Watcher.self,
            from: encoder.encode(watcherWithSnooze)
        )
        XCTAssertEqual(withSnooze.snoozedUntil, baseDate.addingTimeInterval(600))
    }

    func testCoordinatorPausesUntilSnoozeExpiresThenResumes() async {
        let clock = TestClock()
        var watcher = makeWindowWatcher(
            rules: [TriggerRule(condition: .contains(.init(text: "READY")))],
            cooldownSeconds: 0
        )
        watcher.snoozedUntil = clock.now().addingTimeInterval(60)

        let capture = MockCaptureProvider(
            windows: [makeTestWindow(id: 100)],
            frame: CapturedFrame(
                image: TestImageFactory.solid(width: 120, height: 80, color: (20, 20, 20))
            )
        )
        let ocr = MockOCRProvider(fallback: "READY")
        let coordinator = WatcherCoordinator(
            watcher: watcher,
            capture: capture,
            ocr: ocr,
            now: { clock.now() }
        )

        let snoozed = await coordinator.poll(force: true)
        XCTAssertEqual(snoozed.status, .paused)
        XCTAssertTrue(snoozed.isSnoozed)
        XCTAssertFalse(snoozed.didCapture)
        XCTAssertFalse(snoozed.didRunOCR)
        XCTAssertFalse(snoozed.triggered)
        let pausedCaptureCount = await capture.captureWindowCallCount
        let pausedOCRCount = await ocr.callCount
        XCTAssertEqual(pausedCaptureCount, 0)
        XCTAssertEqual(pausedOCRCount, 0)

        clock.advance(by: 59)
        let stillSnoozed = await coordinator.poll()
        XCTAssertEqual(stillSnoozed.status, .paused)
        XCTAssertTrue(stillSnoozed.isSnoozed)
        let stillCaptureCount = await capture.captureWindowCallCount
        XCTAssertEqual(stillCaptureCount, 0)

        clock.advance(by: 2)
        let resumed = await coordinator.poll()
        XCTAssertFalse(resumed.isSnoozed)
        XCTAssertTrue(resumed.didCapture)
        XCTAssertTrue(resumed.didRunOCR)
        XCTAssertTrue(resumed.triggered)
        let resumedCaptureCount = await capture.captureWindowCallCount
        let resumedOCRCount = await ocr.callCount
        XCTAssertEqual(resumedCaptureCount, 1)
        XCTAssertEqual(resumedOCRCount, 1)
    }

    func testNotificationSnoozeIdentifiersAreStable() {
        XCTAssertEqual(NotificationAction.snoozeCategoryIdentifier, "SIGHTHOOK_TRIGGER_ALERT")
        XCTAssertEqual(NotificationAction.snooze15MinutesActionIdentifier, "SIGHTHOOK_SNOOZE_15M")
    }
}
