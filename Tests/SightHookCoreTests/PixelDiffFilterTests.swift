import CoreGraphics
import XCTest
@testable import SightHookCore

final class PixelDiffFilterTests: XCTestCase {
    func testIdenticalImagesAreUnchanged() {
        let image = TestImageFactory.image(width: 64, height: 64) { x, y in
            (UInt8(30 + x), UInt8(40 + y), 50, 255)
        }

        let result = PixelDiffFilter().compare(image, with: image)

        XCTAssertFalse(result.isSignificantChange)
        XCTAssertFalse(result.dimensionsChanged)
        XCTAssertEqual(result.changedPixelRatio, 0, accuracy: 1e-12)
        XCTAssertEqual(result.meanAbsoluteDifference, 0, accuracy: 1e-12)
    }

    func testLargeRegionChangeIsSignificant() {
        let base = TestImageFactory.solid(width: 64, height: 64, color: (20, 20, 20))
        let changed = TestImageFactory.image(width: 64, height: 64) { x, _ in
            x < 32 ? (20, 20, 20, 255) : (230, 230, 230, 255)
        }

        let result = PixelDiffFilter().compare(changed, with: base)

        XCTAssertTrue(result.isSignificantChange)
        XCTAssertEqual(result.changedPixelRatio, 0.5, accuracy: 0.01)
        XCTAssertGreaterThan(result.meanAbsoluteDifference, 0.3)
    }

    func testSinglePixelChangeIsIgnoredByDefaultThreshold() {
        let base = TestImageFactory.solid(width: 100, height: 100, color: (20, 20, 20))
        let changed = TestImageFactory.image(width: 100, height: 100) { x, y in
            x == 50 && y == 50 ? (255, 255, 255, 255) : (20, 20, 20, 255)
        }

        let result = PixelDiffFilter().compare(changed, with: base)

        XCTAssertFalse(result.isSignificantChange)
        XCTAssertEqual(result.changedPixelRatio, 0.0001, accuracy: 1e-9)
    }

    func testLowAmplitudeNoiseIsIgnoredByChannelTolerance() {
        let base = TestImageFactory.solid(width: 64, height: 64, color: (100, 100, 100))
        let noise = TestImageFactory.image(width: 64, height: 64) { x, y in
            (x + y).isMultiple(of: 2) ? (104, 99, 101, 255) : (96, 105, 98, 255)
        }

        let result = PixelDiffFilter().compare(noise, with: base)

        XCTAssertFalse(result.isSignificantChange)
        XCTAssertEqual(result.changedPixelRatio, 0, accuracy: 1e-12)
    }

    func testChangedDimensionsAlwaysSignalResize() {
        let smaller = TestImageFactory.solid(width: 64, height: 64, color: (20, 20, 20))
        let larger = TestImageFactory.solid(width: 65, height: 64, color: (20, 20, 20))

        let result = PixelDiffFilter().compare(larger, with: smaller)

        XCTAssertTrue(result.isSignificantChange)
        XCTAssertTrue(result.dimensionsChanged)
        XCTAssertEqual(result.changedPixelRatio, 1)
    }

    func testZeroThresholdDetectsASingleChangedPixel() {
        let configuration = PixelDiffConfiguration(
            minimumChangedPixelRatio: 0,
            minimumChangedPixelCount: 1
        )
        let base = TestImageFactory.solid(width: 100, height: 100, color: (20, 20, 20))
        let changed = TestImageFactory.image(width: 100, height: 100) { x, y in
            x == 10 && y == 10 ? (255, 255, 255, 255) : (20, 20, 20, 255)
        }

        let result = PixelDiffFilter(configuration: configuration).compare(changed, with: base)

        XCTAssertTrue(result.isSignificantChange)
    }

    func testDownsamplingKeepsRatiosStableForLargeImages() {
        let base = TestImageFactory.solid(width: 1200, height: 800, color: (15, 15, 15))
        let changed = TestImageFactory.image(width: 1200, height: 800) { x, _ in
            x < 600 ? (15, 15, 15, 255) : (200, 200, 200, 255)
        }

        let result = PixelDiffFilter().compare(changed, with: base)

        XCTAssertTrue(result.isSignificantChange)
        XCTAssertEqual(result.changedPixelRatio, 0.5, accuracy: 0.02)
    }

    func testSmallLocalizedDigitChangeIsDetectedOnLargeRetinaImage() {
        let blockOrigin = (x: 520, y: 360)
        let blockSize = (width: 28, height: 34)

        let base = TestImageFactory.image(width: 1200, height: 800) { x, y in
            let inside = x >= blockOrigin.x && x < blockOrigin.x + blockSize.width
                && y >= blockOrigin.y && y < blockOrigin.y + blockSize.height
            return inside ? (210, 210, 210, 255) : (24, 24, 24, 255)
        }

        // Simulate changing a single digit: light up only the lower half of the
        // small block, leaving the rest of the 1200x800 frame identical.
        let changed = TestImageFactory.image(width: 1200, height: 800) { x, y in
            let inside = x >= blockOrigin.x && x < blockOrigin.x + blockSize.width
                && y >= blockOrigin.y && y < blockOrigin.y + blockSize.height
            if inside {
                let isChangedDigit = y >= blockOrigin.y + blockSize.height / 2
                return isChangedDigit ? (60, 60, 60, 255) : (210, 210, 210, 255)
            }
            return (24, 24, 24, 255)
        }

        let result = PixelDiffFilter().compare(changed, with: base)

        XCTAssertTrue(
            result.isSignificantChange,
            "A localized digit change inside a large Retina crop must be detected"
        )
        XCTAssertGreaterThan(result.changedPixelRatio, 0)
    }

    func testLargeIdenticalFramesProduceZeroDifference() {
        let first = TestImageFactory.solid(width: 1600, height: 1000, color: (45, 45, 45))
        let second = TestImageFactory.solid(width: 1600, height: 1000, color: (45, 45, 45))

        let result = PixelDiffFilter().compare(first, with: second)

        XCTAssertFalse(result.isSignificantChange)
        XCTAssertEqual(result.changedPixelRatio, 0, accuracy: 1e-12)
        XCTAssertEqual(result.meanAbsoluteDifference, 0, accuracy: 1e-12)
    }

    func testTransparentBackgroundTextChangeIsDetected() {
        let configuration = PixelDiffConfiguration(
            minimumChangedPixelRatio: 0,
            minimumChangedPixelCount: 1
        )

        let base = TestImageFactory.image(width: 64, height: 64) { x, y in
            let text = x >= 20 && x < 28 && y >= 20 && y < 44
            return text ? (0, 0, 0, 255) : (0, 0, 0, 0)
        }
        let changed = TestImageFactory.image(width: 64, height: 64) { x, y in
            let text = x >= 30 && x < 38 && y >= 20 && y < 44
            return text ? (0, 0, 0, 255) : (0, 0, 0, 0)
        }

        let result = PixelDiffFilter(configuration: configuration).compare(changed, with: base)

        XCTAssertTrue(
            result.isSignificantChange,
            "Dark text on a transparent background must not be erased during sampling"
        )
    }
}
