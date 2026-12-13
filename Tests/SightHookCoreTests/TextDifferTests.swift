import XCTest
@testable import SightHookCore

final class TextDifferTests: XCTestCase {
    func testDiffFromEmptyTextAddsLinesAndWords() {
        let diff = TextDiffer.summary(previous: nil, current: "hello world\nsecond line")

        XCTAssertEqual(diff.addedLines, ["hello world", "second line"])
        XCTAssertTrue(diff.removedLines.isEmpty)
        XCTAssertEqual(diff.addedWords, ["hello", "world", "second", "line"])
        XCTAssertTrue(diff.removedWords.isEmpty)
        XCTAssertTrue(diff.hasChanges)
    }

    func testDiffReportsChangedAndAddedLinesAndWords() {
        let diff = TextDiffer.summary(
            previous: "alpha beta\nsecond line",
            current: "alpha gamma\nsecond line\nnew line"
        )

        XCTAssertEqual(Set(diff.addedLines), Set(["alpha gamma", "new line"]))
        XCTAssertEqual(Set(diff.removedLines), Set(["alpha beta"]))
        XCTAssertEqual(Set(diff.addedWords), Set(["line", "gamma", "new"]))
        XCTAssertEqual(Set(diff.removedWords), Set(["beta"]))
        XCTAssertTrue(diff.hasChanges)
    }

    func testWhitespaceOnlyChangesProduceNoMeaningfulDiff() {
        let diff = TextDiffer.summary(
            previous: "alpha   beta",
            current: "alpha beta"
        )

        XCTAssertFalse(diff.hasChanges)
    }

    func testIdenticalTextProducesNoDiff() {
        let diff = TextDiffer.summary(
            previous: "same text",
            current: "same text"
        )

        XCTAssertFalse(diff.hasChanges)
    }
}
