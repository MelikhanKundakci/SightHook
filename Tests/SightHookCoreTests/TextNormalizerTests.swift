import Foundation
import XCTest
@testable import SightHookCore

final class TextNormalizerTests: XCTestCase {
    func testCollapsingWhitespaceTurnsAllRunsIntoASingleSpace() {
        let collapsed = TextNormalizer.collapsingWhitespace("  Build\n\tfinished   successfully \n")
        XCTAssertEqual(collapsed, "Build finished successfully")
    }

    func testNormalizationHonorsWhitespaceFlag() {
        XCTAssertEqual(
            TextNormalizer.normalized("Line one\nLine two", ignoringWhitespace: true),
            "Line one Line two"
        )
        XCTAssertEqual(
            TextNormalizer.normalized("Line one\nLine two", ignoringWhitespace: false),
            "Line one\nLine two"
        )
    }

    func testLevenshteinDistance() {
        XCTAssertEqual(Levenshtein.distance("kitten", "sitting"), 3)
        XCTAssertEqual(Levenshtein.distance("", "abc"), 3)
        XCTAssertEqual(Levenshtein.distance("same", "same"), 0)
    }

    func testSimilarityAndChangeRatio() {
        XCTAssertEqual(TextNormalizer.similarity("abcde", "abcde"), 1, accuracy: 1e-12)
        XCTAssertEqual(TextNormalizer.changeRatio("abcdefghij", "abcdeXXXXX"), 0.5, accuracy: 1e-12)
        XCTAssertEqual(TextNormalizer.changeRatio("", "text"), 1, accuracy: 1e-12)
        XCTAssertEqual(TextNormalizer.changeRatio("text", "text"), 0, accuracy: 1e-12)
    }

    func testSnippetCollapsesAndTruncates() {
        let longText = String(repeating: "abcdefghij ", count: 30)
        let snippet = TextNormalizer.snippet(from: longText, maxLength: 40)

        XCTAssertLessThanOrEqual(snippet.count, 40)
        XCTAssertTrue(snippet.hasSuffix("…"))
    }

    func testSnippetAroundRangeIncludesContext() {
        let text = "Step 1 complete. Build finished successfully in 42 seconds. Step 3 pending."
        let range = (text as NSString).range(of: "finished successfully")

        let snippet = TextNormalizer.snippet(from: text, around: range, maxLength: 60)

        XCTAssertTrue(snippet.contains("finished successfully"))
    }

    func testSnippetAroundRangeDoesNotSplitEmojiSurrogatePairs() {
        let text = "😀😀😀 target 😀😀😀"
        let range = (text as NSString).range(of: "target")

        let snippet = TextNormalizer.snippet(from: text, around: range, maxLength: 10)

        XCTAssertTrue(snippet.contains("target"))
        XCTAssertFalse(snippet.contains("\u{FFFD}"), "Truncation split a surrogate pair")
    }

    func testSnippetAroundRangePreservesMatchWhenItFits() {
        let matched = String(repeating: "abcdefghij", count: 10)
        let text = "prefix " + matched + " suffix"
        let range = (text as NSString).range(of: matched)

        let snippet = TextNormalizer.snippet(from: text, around: range, maxLength: 120)

        XCTAssertTrue(snippet.contains(matched), "The matched text itself must not be truncated")
    }

    func testSnippetFromEmojiTextIsGraphemeSafe() {
        let text = String(repeating: "😀", count: 80)
        let snippet = TextNormalizer.snippet(from: text, maxLength: 10)

        XCTAssertLessThanOrEqual(snippet.count, 10)
        XCTAssertFalse(snippet.contains("\u{FFFD}"))
    }

    func testHugeStringLevenshteinCompletesQuickly() {
        let lhs = String(repeating: "alpha beta gamma ", count: 3000)
        let rhs = String(repeating: "delta epsilon ", count: 3000)

        let startedAt = Date()
        let distance = Levenshtein.distance(lhs, rhs)
        let elapsed = Date().timeIntervalSince(startedAt)

        XCTAssertLessThan(elapsed, 1.0, "Huge-string distance must fall back to a bounded diff")
        XCTAssertGreaterThanOrEqual(distance, 0)
    }

    func testHugeStringChangeRatioCompletesQuickly() {
        let previous = String(repeating: "line alpha\n", count: 4000)
        let current = String(repeating: "line omega\n", count: 4000)

        let startedAt = Date()
        _ = TextNormalizer.changeRatio(previous, current)
        let elapsed = Date().timeIntervalSince(startedAt)

        XCTAssertLessThan(elapsed, 1.0)
    }
}
