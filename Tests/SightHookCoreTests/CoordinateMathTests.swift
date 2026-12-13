import CoreGraphics
import XCTest
@testable import SightHookCore

final class CoordinateMathTests: XCTestCase {
    func testAppKitAndCGGlobalConversionRoundTripsOnAGlobalCoordinate() {
        let primaryDisplayHeight: CGFloat = 1440
        let appKitRect = CGRect(x: -1920, y: 120, width: 800, height: 600)

        let cgRect = CoordinateMath.cgGlobalRect(
            fromAppKitGlobal: appKitRect,
            primaryDisplayHeight: primaryDisplayHeight
        )

        XCTAssertEqual(cgRect.minX, -1920)
        XCTAssertEqual(cgRect.minY, 720)
        XCTAssertEqual(cgRect.width, 800)
        XCTAssertEqual(cgRect.height, 600)

        let roundTrip = CoordinateMath.appKitGlobalRect(
            fromCGGlobal: cgRect,
            primaryDisplayHeight: primaryDisplayHeight
        )

        XCTAssertEqual(roundTrip, appKitRect)
    }

    func testDisplayAbovePrimaryProducesNegativeCoreGraphicsOrigin() {
        let primaryDisplayHeight: CGFloat = 1440
        let appKitRect = CGRect(x: 0, y: 1440, width: 1920, height: 1080)

        let cgRect = CoordinateMath.cgGlobalRect(
            fromAppKitGlobal: appKitRect,
            primaryDisplayHeight: primaryDisplayHeight
        )

        XCTAssertEqual(cgRect.minY, -1080)
        XCTAssertEqual(cgRect.width, 1920)
        XCTAssertEqual(cgRect.height, 1080)
    }

    func testSelectionNormalizationOnSecondaryDisplayWithNegativeOrigin() {
        let windowFrame = CGRect(x: -1800, y: 100, width: 800, height: 600)
        let selection = CGRect(x: -1700, y: 200, width: 400, height: 300)

        let normalized = CoordinateMath.normalizedRect(
            forSelectionInAppKit: selection,
            relativeTo: windowFrame
        )

        XCTAssertEqual(normalized.x, 0.125, accuracy: 1e-9)
        XCTAssertEqual(normalized.y, 1.0 / 3.0, accuracy: 1e-9)
        XCTAssertEqual(normalized.width, 0.5, accuracy: 1e-9)
        XCTAssertEqual(normalized.height, 0.5, accuracy: 1e-9)

        let denormalized = CoordinateMath.appKitRect(
            for: normalized,
            relativeTo: windowFrame
        )

        XCTAssertEqual(denormalized.minX, selection.minX, accuracy: 1e-6)
        XCTAssertEqual(denormalized.minY, selection.minY, accuracy: 1e-6)
        XCTAssertEqual(denormalized.width, selection.width, accuracy: 1e-6)
        XCTAssertEqual(denormalized.height, selection.height, accuracy: 1e-6)
    }

    func testSelectionPartiallyOutsideWindowIsClipped() {
        let windowFrame = CGRect(x: 0, y: 0, width: 100, height: 100)
        let selection = CGRect(x: -50, y: 50, width: 100, height: 100)

        let normalized = CoordinateMath.normalizedRect(
            forSelectionInAppKit: selection,
            relativeTo: windowFrame
        )

        XCTAssertEqual(normalized.x, 0, accuracy: 1e-9)
        XCTAssertEqual(normalized.y, 0, accuracy: 1e-9)
        XCTAssertEqual(normalized.width, 0.5, accuracy: 1e-9)
        XCTAssertEqual(normalized.height, 0.5, accuracy: 1e-9)
    }

    func testSelectionEntirelyOutsideWindowProducesZeroRect() {
        let normalized = CoordinateMath.normalizedRect(
            forSelectionInAppKit: CGRect(x: 500, y: 500, width: 100, height: 100),
            relativeTo: CGRect(x: 0, y: 0, width: 100, height: 100)
        )

        XCTAssertTrue(normalized.isEmpty)
        XCTAssertEqual(normalized, .zero)
    }

    func testNormalizedRectClampsAndPreservesIntersection() {
        let normalized = NormalizedRect(x: -0.25, y: -0.1, width: 0.5, height: 0.5).clamped

        XCTAssertEqual(normalized.x, 0, accuracy: 1e-9)
        XCTAssertEqual(normalized.y, 0, accuracy: 1e-9)
        XCTAssertEqual(normalized.width, 0.25, accuracy: 1e-9)
        XCTAssertEqual(normalized.height, 0.4, accuracy: 1e-9)
    }

    func testRetinaPixelCropUsesBackingScaleFactor() {
        let crop = CoordinateMath.pixelCropRect(
            for: NormalizedRect(x: 0.1, y: 0.2, width: 0.5, height: 0.4),
            pointSize: CGSize(width: 800, height: 600),
            backingScaleFactor: 2
        )

        XCTAssertEqual(crop, CGRect(x: 160, y: 240, width: 800, height: 480))
    }

    func testPixelCropClampsToImageBounds() {
        let crop = CoordinateMath.pixelCropRect(
            for: NormalizedRect(x: -0.2, y: -0.1, width: 0.5, height: 0.5),
            imagePixelSize: CGSize(width: 100, height: 100)
        )

        XCTAssertEqual(crop, CGRect(x: 0, y: 0, width: 30, height: 40))
    }

    func testTinyNormalizedCropStillProducesAtLeastOnePixel() {
        let crop = CoordinateMath.pixelCropRect(
            for: NormalizedRect(x: 0.5, y: 0.5, width: 0.0001, height: 0.0001),
            imagePixelSize: CGSize(width: 200, height: 200)
        )

        XCTAssertGreaterThanOrEqual(crop.width, 1)
        XCTAssertGreaterThanOrEqual(crop.height, 1)
    }

    func testCroppedImageUsesTopLeftPixelOrigin() {
        let image = TestImageFactory.image(width: 100, height: 100) { _, y in
            y < 50 ? (220, 30, 30, 255) : (30, 30, 220, 255)
        }

        let topHalf = CoordinateMath.croppedImage(
            image,
            to: NormalizedRect(x: 0, y: 0, width: 1, height: 0.5)
        )

        XCTAssertNotNil(topHalf)
        XCTAssertEqual(topHalf?.width, 100)
        XCTAssertEqual(topHalf?.height, 50)

        let color = TestImageFactory.averageColor(of: topHalf!)
        XCTAssertGreaterThan(color.0, 180)
        XCTAssertLessThan(color.2, 80)
    }

    func testVisionBoundingBoxConversionFlipsYAxis() {
        let converted = CoordinateMath.normalizedTopLeftRect(
            fromBottomLeftUnitRect: CGRect(x: 0.1, y: 0.7, width: 0.2, height: 0.2)
        )

        XCTAssertEqual(converted.x, 0.1, accuracy: 1e-9)
        XCTAssertEqual(converted.y, 0.1, accuracy: 1e-9)
        XCTAssertEqual(converted.width, 0.2, accuracy: 1e-9)
        XCTAssertEqual(converted.height, 0.2, accuracy: 1e-9)
    }

    func testDisplayLocalNormalizationHandlesNegativeDisplayOrigin() {
        let displayFrame = CGRect(x: -1920, y: -300, width: 1920, height: 1080)
        let selection = CGRect(x: -1500, y: 100, width: 400, height: 200)

        let normalized = CoordinateMath.normalizedRect(
            forSelectionInAppKit: selection,
            relativeTo: displayFrame
        )

        let restored = CoordinateMath.appKitRect(
            for: normalized,
            relativeTo: displayFrame
        )

        XCTAssertEqual(restored.minX, selection.minX, accuracy: 1e-6)
        XCTAssertEqual(restored.minY, selection.minY, accuracy: 1e-6)
        XCTAssertEqual(restored.width, selection.width, accuracy: 1e-6)
        XCTAssertEqual(restored.height, selection.height, accuracy: 1e-6)
    }

    func testPixelCropAtRightEdgeDoesNotCollapse() {
        let nearRightEdge = NormalizedRect(
            x: 0.9999999,
            y: 0.5,
            width: 0.0000001,
            height: 0.1
        )

        let crop = CoordinateMath.pixelCropRect(
            for: nearRightEdge,
            imagePixelSize: CGSize(width: 1000, height: 1000)
        )

        XCTAssertGreaterThan(crop.width, 0)
        XCTAssertGreaterThan(crop.height, 0)
        XCTAssertLessThanOrEqual(crop.maxX, 1000)
        XCTAssertLessThanOrEqual(crop.maxY, 1000)
    }

    func testPixelCropAtBottomEdgeDoesNotCollapse() {
        let nearBottomEdge = NormalizedRect(
            x: 0.5,
            y: 0.9999999,
            width: 0.1,
            height: 0.0000001
        )

        let crop = CoordinateMath.pixelCropRect(
            for: nearBottomEdge,
            imagePixelSize: CGSize(width: 1000, height: 1000)
        )

        XCTAssertGreaterThan(crop.width, 0)
        XCTAssertGreaterThan(crop.height, 0)
        XCTAssertLessThanOrEqual(crop.maxX, 1000)
        XCTAssertLessThanOrEqual(crop.maxY, 1000)
    }

    func testPixelCropFullRectExactlyMatchesImageBounds() {
        let crop = CoordinateMath.pixelCropRect(
            for: .full,
            imagePixelSize: CGSize(width: 1000, height: 800)
        )

        XCTAssertEqual(crop, CGRect(x: 0, y: 0, width: 1000, height: 800))
    }
}
