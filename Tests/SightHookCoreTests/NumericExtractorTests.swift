import Foundation
import XCTest
@testable import SightHookCore

final class NumericExtractorTests: XCTestCase {
    func testExtractsFirstNumberInText() {
        let extraction = NumericExtractor.firstNumber(in: "Queue position: 12 of 30")
        XCTAssertEqual(extraction?.value, 12)
        XCTAssertEqual(extraction?.matchedText, "12")
    }

    func testParsesCommaDecimal() {
        XCTAssertEqual(NumericExtractor.firstNumber(in: "Progress: 87,5%")?.value, 87.5)
    }

    func testParsesNegativeCommaDecimal() {
        XCTAssertEqual(NumericExtractor.firstNumber(in: "Temperature -3,5°C")?.value, -3.5)
    }

    func testParsesThousandsAndDecimalSeparators() {
        XCTAssertEqual(NumericExtractor.firstNumber(in: "Transferred 1,234.56 MB")?.value, 1234.56)
        XCTAssertEqual(
            NumericExtractor.firstNumber(in: "Total 1\u{00A0}234\u{00A0}567 items")?.value,
            1_234_567
        )
        XCTAssertEqual(NumericExtractor.parse("1.234,56"), 1234.56)
    }

    func testSingleCommaThousandsVersusEuropeanDecimal() {
        XCTAssertEqual(NumericExtractor.firstNumber(in: "1,234")?.value, 1234)
        XCTAssertEqual(NumericExtractor.firstNumber(in: "10,000")?.value, 10_000)
        XCTAssertEqual(NumericExtractor.firstNumber(in: "1,234.56")?.value, 1234.56)
        XCTAssertEqual(NumericExtractor.firstNumber(in: "1.234,56")?.value, 1234.56)

        XCTAssertEqual(NumericExtractor.firstNumber(in: "12,5")?.value, 12.5)
        XCTAssertEqual(NumericExtractor.firstNumber(in: "0,75")?.value, 0.75)
        XCTAssertEqual(NumericExtractor.firstNumber(in: "1,5")?.value, 1.5)
        XCTAssertEqual(NumericExtractor.firstNumber(in: "1,25")?.value, 1.25)
        XCTAssertEqual(NumericExtractor.firstNumber(in: "0,123")?.value, 0.123)
    }

    func testSpaceSeparatedNumbersAreNotMerged() {
        XCTAssertEqual(NumericExtractor.firstNumber(in: "Error 404 500")?.value, 404)
        XCTAssertEqual(NumericExtractor.firstNumber(in: "Step 1 100%")?.value, 1)
        XCTAssertEqual(NumericExtractor.firstNumber(in: "Total 1 234 567 items")?.value, 1)
    }

    func testInvalidMultiSeparatorStringsAreRejected() {
        XCTAssertNil(NumericExtractor.firstNumber(in: "1.2.3"))
        XCTAssertNil(NumericExtractor.firstNumber(in: "1,2,3"))
        XCTAssertEqual(NumericExtractor.firstNumber(in: "1.000.000")?.value, 1_000_000)
        XCTAssertEqual(NumericExtractor.firstNumber(in: "1,000,000")?.value, 1_000_000)
    }

    func testLeadingDecimalNumbers() {
        XCTAssertEqual(NumericExtractor.firstNumber(in: "ratio .5")?.value, 0.5)
        XCTAssertEqual(NumericExtractor.firstNumber(in: "ratio ,5")?.value, 0.5)
        XCTAssertEqual(NumericExtractor.firstNumber(in: "value -.75")?.value, -0.75)
    }

    func testExtractsFromRegexCaptureGroup() throws {
        let extraction = try NumericExtractor.number(
            in: "queue depth=42, retries=3",
            matching: "depth=(\\d+)"
        )

        XCTAssertEqual(extraction?.value, 42)
        XCTAssertEqual(extraction?.matchedText, "42")
    }

    func testRegexWithoutCaptureGroupUsesWholeMatch() throws {
        let extraction = try NumericExtractor.number(
            in: "value 42",
            matching: "\\d+"
        )

        XCTAssertEqual(extraction?.value, 42)
    }

    func testRegexCapturesTrimmedNumbers() throws {
        let extraction = try NumericExtractor.number(
            in: "ETA 17.5 seconds",
            matching: "ETA\\s+([\\d.,]+)"
        )

        XCTAssertEqual(extraction?.value, 17.5)
    }

    func testEmptyPatternFallsBackToFirstNumber() throws {
        let extraction = try NumericExtractor.number(in: "value 9", matching: "   ")
        XCTAssertEqual(extraction?.value, 9)
    }

    func testInvalidPatternThrows() {
        XCTAssertThrowsError(
            try NumericExtractor.number(in: "value 9", matching: "([0-9")
        ) { error in
            guard case NumericExtractionError.invalidPattern = error else {
                return XCTFail("Expected invalidPattern, got \(error)")
            }
        }
    }

    func testNoNumberReturnsNil() {
        XCTAssertNil(NumericExtractor.firstNumber(in: "No values available"))
    }

    func testComparisonsUseNumericTolerance() {
        XCTAssertTrue(NumericComparison.equal.evaluate(0.1 + 0.2, against: 0.3))
        XCTAssertFalse(NumericComparison.notEqual.evaluate(0.1 + 0.2, against: 0.3))
        XCTAssertTrue(NumericComparison.greaterThan.evaluate(1.0001, against: 1))
        XCTAssertTrue(NumericComparison.lessThanOrEqual.evaluate(10, against: 10))
    }

    func testComparisonEpsilonIsConsistentAcrossOperators() {
        let target = 10.0
        let epsilon = max(1e-9, abs(target) * 1e-9)

        XCTAssertTrue(NumericComparison.greaterThanOrEqual.evaluate(target - epsilon / 2, against: target))
        XCTAssertTrue(NumericComparison.lessThanOrEqual.evaluate(target + epsilon / 2, against: target))
        XCTAssertTrue(NumericComparison.equal.evaluate(target + epsilon / 2, against: target))
        XCTAssertFalse(NumericComparison.notEqual.evaluate(target - epsilon / 2, against: target))

        XCTAssertFalse(NumericComparison.greaterThan.evaluate(target + epsilon / 2, against: target))
        XCTAssertFalse(NumericComparison.lessThan.evaluate(target - epsilon / 2, against: target))

        XCTAssertTrue(NumericComparison.greaterThan.evaluate(target + epsilon * 10, against: target))
        XCTAssertTrue(NumericComparison.lessThan.evaluate(target - epsilon * 10, against: target))
    }
}
