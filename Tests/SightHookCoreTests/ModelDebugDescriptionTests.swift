import Foundation
import XCTest
@testable import SightHookCore

final class ModelDebugDescriptionTests: XCTestCase {
    func testNormalizedRectDebugDescriptionIsConcise() {
        let rect = NormalizedRect(x: 0.1, y: 0.2, width: 0.3, height: 0.4)

        XCTAssertEqual(
            rect.debugDescription,
            "NormalizedRect(x: 0.100, y: 0.200, w: 0.300, h: 0.400)"
        )
        XCTAssertEqual("\(rect)", rect.debugDescription)
    }

    func testScreenRectDebugDescriptionIsConcise() {
        let rect = ScreenRect(x: 10.5, y: 20.25, width: 300, height: 400)

        XCTAssertEqual(
            rect.debugDescription,
            "ScreenRect(x: 10.500, y: 20.250, w: 300.000, h: 400.000)"
        )
    }

    func testDebugDescriptionHandlesNegativeAndOutOfRangeValues() {
        let rect = ScreenRect(x: -1920, y: -12.5, width: 800, height: 600)

        XCTAssertEqual(
            rect.debugDescription,
            "ScreenRect(x: -1920.000, y: -12.500, w: 800.000, h: 600.000)"
        )
    }
}
