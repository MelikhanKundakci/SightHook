import Foundation
import XCTest
@testable import SightHookCore

final class WatcherCoordinatorOCRLinesTests: XCTestCase {
    func testOCRLinesArePopulatedAndPreservedAcrossUnchangedPolls() async {
        let capture = MockCaptureProvider(
            windows: [makeTestWindow(id: 100)],
            frame: CapturedFrame(
                image: TestImageFactory.solid(width: 160, height: 120, color: (18, 18, 18))
            )
        )
        let ocr = MockOCRProvider(fallback: "READY")
        let coordinator = WatcherCoordinator(
            watcher: makeWindowWatcher(),
            capture: capture,
            ocr: ocr
        )

        let first = await coordinator.poll(force: true)
        XCTAssertTrue(first.didRunOCR)
        XCTAssertEqual(first.ocrLines.count, 1)
        XCTAssertEqual(first.ocrLines.first?.text, "READY")
        XCTAssertEqual(first.ocrLines.first?.boundingBox, .full)

        let second = await coordinator.poll()
        XCTAssertFalse(second.didRunOCR)
        XCTAssertTrue(second.skippedOCRDueToUnchangedPixels)
        XCTAssertEqual(second.ocrLines, first.ocrLines)
        XCTAssertEqual(second.ocrLines.first?.text, "READY")

        let ocrCount = await ocr.callCount
        XCTAssertEqual(ocrCount, 1)
    }

    func testOCRLinesUpdateWhenOCRRefreshes() async {
        let capture = MockCaptureProvider(
            windows: [makeTestWindow(id: 100)],
            frame: CapturedFrame(
                image: TestImageFactory.solid(width: 120, height: 90, color: (50, 50, 50))
            )
        )
        let ocr = MockOCRProvider(texts: ["first", "second"])
        let coordinator = WatcherCoordinator(
            watcher: makeWindowWatcher(),
            capture: capture,
            ocr: ocr
        )

        let first = await coordinator.poll(force: true)
        XCTAssertEqual(first.ocrLines.map(\.text), ["first"])

        let second = await coordinator.poll(force: true)
        XCTAssertEqual(second.ocrLines.map(\.text), ["second"])
    }
}
