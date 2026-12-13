import CoreGraphics
import XCTest
@testable import SightHookCore

final class VisionOCREngineTests: XCTestCase {
    func testPreprocessingProducesHighContrastGrayscale() throws {
        let source = TestImageFactory.image(width: 128, height: 64) { x, _ in
            let value: UInt8 = (x / 8).isMultiple(of: 2) ? 110 : 135
            return (value, value, value, 255)
        }

        let processed = try XCTUnwrap(OCRImagePreprocessor.highContrastGrayscale(source))
        XCTAssertEqual(processed.width, source.width)
        XCTAssertEqual(processed.height, source.height)

        let bytes = TestImageFactory.rgbaBytes(of: processed)
        var minimum = 255
        var maximum = 0
        var allChannelsEqual = true

        for index in stride(from: 0, to: bytes.count, by: 4) {
            let red = Int(bytes[index])
            let green = Int(bytes[index + 1])
            let blue = Int(bytes[index + 2])
            if red != green || green != blue {
                allChannelsEqual = false
            }
            minimum = min(minimum, red)
            maximum = max(maximum, red)
        }

        XCTAssertTrue(allChannelsEqual)
        XCTAssertLessThan(minimum, 10)
        XCTAssertGreaterThan(maximum, 245)
    }

    func testPreprocessingLeavesFlatImagesSafe() throws {
        let source = TestImageFactory.solid(width: 32, height: 32, color: (120, 120, 120))
        let processed = try XCTUnwrap(OCRImagePreprocessor.highContrastGrayscale(source))
        let bytes = TestImageFactory.rgbaBytes(of: processed)

        XCTAssertTrue(bytes.indices.contains(0))
        XCTAssertEqual(bytes[0], 120)
        XCTAssertEqual(bytes[1], 120)
        XCTAssertEqual(bytes[2], 120)
        XCTAssertEqual(bytes[3], 255)
    }

    func testRecognizesSyntheticTextHeadlessly() async throws {
        let image = TestImageFactory.textImage(
            lines: ["BUILD SUCCEEDED"],
            size: CGSize(width: 1200, height: 320),
            fontSize: 92
        )

        let result = try await VisionOCREngine().recognizeText(
            in: image,
            options: OCRRequestOptions(
                accuracy: .accurate,
                automaticallyDetectsLanguage: true,
                boostsContrast: false
            )
        )

        let normalizedText = result.text.uppercased()
        XCTAssertTrue(normalizedText.contains("BUILD"), "Unexpected OCR output: \(result.text)")
        XCTAssertTrue(normalizedText.contains("SUCCEEDED"), "Unexpected OCR output: \(result.text)")
        XCTAssertFalse(result.lines.isEmpty)
        XCTAssertGreaterThan(result.averageConfidence, 0)
    }

    func testRecognizedLinesAreOrderedTopToBottom() async throws {
        let image = TestImageFactory.textImage(
            lines: ["ALPHA", "BRAVO", "CHARLIE"],
            size: CGSize(width: 1000, height: 620),
            fontSize: 78,
            lineHeight: 1.75
        )

        let result = try await VisionOCREngine().recognizeText(
            in: image,
            options: OCRRequestOptions(accuracy: .accurate)
        )

        let labels = ["ALPHA", "BRAVO", "CHARLIE"]
        var positions: [String: Int] = [:]

        for (index, line) in result.lines.enumerated() {
            let text = line.text.uppercased()
            for label in labels where text.contains(label) {
                positions[label] = index
            }
        }

        guard let alpha = positions["ALPHA"],
              let bravo = positions["BRAVO"],
              let charlie = positions["CHARLIE"] else {
            return XCTFail("Expected all three synthetic lines, got: \(result.lines.map(\.text))")
        }

        XCTAssertLessThan(alpha, bravo)
        XCTAssertLessThan(bravo, charlie)

        for index in 1..<result.lines.count {
            let previous = result.lines[index - 1].boundingBox
            let current = result.lines[index].boundingBox
            XCTAssertGreaterThanOrEqual(
                current.y + 0.01,
                previous.y,
                "OCR lines are not ordered top-to-bottom"
            )
        }
    }

    func testFastAccuracyRecognizesSyntheticText() async throws {
        let image = TestImageFactory.textImage(
            lines: ["BUILD SUCCEEDED"],
            size: CGSize(width: 1200, height: 320),
            fontSize: 92
        )

        let result = try await VisionOCREngine().recognizeText(
            in: image,
            options: OCRRequestOptions(
                accuracy: .fast,
                automaticallyDetectsLanguage: true
            )
        )

        XCTAssertTrue(result.text.uppercased().contains("BUILD"), "Unexpected OCR output: \(result.text)")
    }

    func testContrastBoostStillRecognizesFaintText() async throws {
        let image = TestImageFactory.textImage(
            lines: ["BUILD SUCCEEDED"],
            size: CGSize(width: 1200, height: 320),
            fontSize: 92,
            background: CGColor(gray: 0.72, alpha: 1),
            foreground: CGColor(gray: 0.48, alpha: 1)
        )

        let result = try await VisionOCREngine().recognizeText(
            in: image,
            options: OCRRequestOptions(
                accuracy: .accurate,
                automaticallyDetectsLanguage: true,
                boostsContrast: true
            )
        )

        let normalizedText = result.text.uppercased()
        XCTAssertTrue(normalizedText.contains("BUILD"), "Unexpected OCR output: \(result.text)")
        XCTAssertTrue(normalizedText.contains("SUCCEEDED"), "Unexpected OCR output: \(result.text)")
    }

    func testPercentileClippingIgnoresSingleOutlierPixels() throws {
        let width = 200
        let height = 100

        // Low-contrast text bands (120/140) with a single black and a single
        // white outlier pixel. Raw min/max stretching would be a no-op.
        let image = TestImageFactory.image(width: width, height: height) { x, y in
            if x == 0, y == 0 {
                return (0, 0, 0, 255)
            }
            if x == 1, y == 0 {
                return (255, 255, 255, 255)
            }
            let value: UInt8 = (x / 10).isMultiple(of: 2) ? 120 : 140
            return (value, value, value, 255)
        }

        let processed = try XCTUnwrap(OCRImagePreprocessor.highContrastGrayscale(image))
        let bytes = TestImageFactory.rgbaBytes(of: processed)

        var minimum = 255
        var maximum = 0
        for y in 0..<height {
            for x in 0..<width {
                if (x == 0 && y == 0) || (x == 1 && y == 0) {
                    continue
                }
                let value = Int(bytes[(y * width + x) * 4])
                minimum = min(minimum, value)
                maximum = max(maximum, value)
            }
        }

        XCTAssertLessThan(minimum, 10, "Low-contrast dark text should stretch toward black")
        XCTAssertGreaterThan(maximum, 245, "Low-contrast light text should stretch toward white")
    }
}
