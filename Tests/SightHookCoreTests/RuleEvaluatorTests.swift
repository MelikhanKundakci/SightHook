import Foundation
import XCTest
@testable import SightHookCore

final class RuleEvaluatorTests: XCTestCase {
    private let evaluator = RuleEvaluator()

    func testTextChangeWaitsForPreviousSample() {
        let rule = TriggerRule(condition: .textChange(.init()))

        let result = evaluator.evaluate(
            rule: rule,
            currentText: "Build finished",
            previousText: nil
        )

        XCTAssertFalse(result.isMatch)
        XCTAssertEqual(result.failureReason, "Waiting for a previous sample")
    }

    func testTextChangeMatchesWhenTextDiffers() {
        let rule = TriggerRule(condition: .textChange(.init()))

        let result = evaluator.evaluate(
            rule: rule,
            currentText: "Build finished",
            previousText: "Building"
        )

        XCTAssertTrue(result.isMatch)
        XCTAssertTrue(result.snippet?.contains("Build finished") ?? false)
    }

    func testTextChangeCanIgnoreWhitespace() {
        let ignoring = TriggerRule(condition: .textChange(.init(ignoresWhitespace: true)))
        let strict = TriggerRule(condition: .textChange(.init(ignoresWhitespace: false)))

        XCTAssertFalse(
            evaluator.evaluate(
                rule: ignoring,
                currentText: "Build\nfinished",
                previousText: "Build finished"
            ).isMatch
        )

        XCTAssertTrue(
            evaluator.evaluate(
                rule: strict,
                currentText: "Build\nfinished",
                previousText: "Build finished"
            ).isMatch
        )
    }

    func testTextChangeMinimumRatioFiltersSmallDifferences() {
        let sensitive = TriggerRule(
            condition: .textChange(.init(ignoresWhitespace: false, minimumChangeRatio: 0.4))
        )
        let strict = TriggerRule(
            condition: .textChange(.init(ignoresWhitespace: false, minimumChangeRatio: 0.6))
        )

        XCTAssertTrue(
            evaluator.evaluate(
                rule: sensitive,
                currentText: "abcdeXXXXX",
                previousText: "abcdefghij"
            ).isMatch
        )

        XCTAssertFalse(
            evaluator.evaluate(
                rule: strict,
                currentText: "abcdeXXXXX",
                previousText: "abcdefghij"
            ).isMatch
        )
    }

    func testContainsIsCaseInsensitiveByDefault() {
        let rule = TriggerRule(condition: .contains(.init(text: "build")))

        let result = evaluator.evaluate(
            rule: rule,
            currentText: "BUILD SUCCEEDED in 42s",
            previousText: nil
        )

        XCTAssertTrue(result.isMatch)
        XCTAssertEqual(result.matchedText, "BUILD")
        XCTAssertTrue(result.snippet?.contains("SUCCEEDED") ?? false)
    }

    func testContainsCanBeCaseSensitive() {
        let rule = TriggerRule(condition: .contains(.init(text: "build", isCaseSensitive: true)))

        let result = evaluator.evaluate(
            rule: rule,
            currentText: "BUILD SUCCEEDED",
            previousText: nil
        )

        XCTAssertFalse(result.isMatch)
    }

    func testContainsIgnoresWhitespaceByDefault() {
        let rule = TriggerRule(condition: .contains(.init(text: "Build finished")))

        let result = evaluator.evaluate(
            rule: rule,
            currentText: "Build\nfinished successfully",
            previousText: nil
        )

        XCTAssertTrue(result.isMatch)
    }

    func testNotContainsMatchesWhenPhraseIsAbsent() {
        let rule = TriggerRule(condition: .notContains(.init(text: "failed")))

        XCTAssertTrue(
            evaluator.evaluate(
                rule: rule,
                currentText: "Build succeeded",
                previousText: nil
            ).isMatch
        )

        XCTAssertFalse(
            evaluator.evaluate(
                rule: rule,
                currentText: "Build failed",
                previousText: nil
            ).isMatch
        )
    }

    func testRegexCapturesGroups() {
        let rule = TriggerRule(
            condition: .regex(.init(pattern: "Build (succeeded|failed) in (\\d+)s"))
        )

        let result = evaluator.evaluate(
            rule: rule,
            currentText: "Step 3: Build failed in 12s. Retrying.",
            previousText: nil
        )

        XCTAssertTrue(result.isMatch)
        XCTAssertEqual(result.capturedGroups, ["failed", "12"])
        XCTAssertEqual(result.matchedText, "Build failed in 12s")
    }

    func testRegexCaseSensitivityOption() {
        let insensitive = TriggerRule(condition: .regex(.init(pattern: "ERROR")))
        let sensitive = TriggerRule(condition: .regex(.init(pattern: "ERROR", isCaseSensitive: true)))

        XCTAssertTrue(
            evaluator.evaluate(
                rule: insensitive,
                currentText: "error: connection lost",
                previousText: nil
            ).isMatch
        )

        XCTAssertFalse(
            evaluator.evaluate(
                rule: sensitive,
                currentText: "error: connection lost",
                previousText: nil
            ).isMatch
        )
    }

    func testInvalidRegexFailsSafely() {
        let rule = TriggerRule(condition: .regex(.init(pattern: "([0-9")))

        let result = evaluator.evaluate(
            rule: rule,
            currentText: "anything",
            previousText: nil
        )

        XCTAssertFalse(result.isMatch)
        XCTAssertNotNil(result.failureReason)
    }

    func testInvalidRegexInAnyMatchModeDoesNotCrashWholeEvaluation() {
        let invalid = TriggerRule(condition: .regex(.init(pattern: "([")))
        let contains = TriggerRule(condition: .contains(.init(text: "ready")))

        let outcome = evaluator.evaluate(
            rules: [invalid, contains],
            matchMode: .any,
            currentText: "ready",
            previousText: nil
        )

        XCTAssertTrue(outcome.isMatch)
        XCTAssertEqual(outcome.matchedRuleIDs, [contains.id])
    }

    func testNumericLessThanCondition() {
        let rule = TriggerRule(
            condition: .numeric(.init(comparison: .lessThan, target: 10))
        )

        let matching = evaluator.evaluate(
            rule: rule,
            currentText: "Queue position: 7",
            previousText: nil
        )
        XCTAssertTrue(matching.isMatch)
        XCTAssertEqual(matching.numericValue, 7)
        XCTAssertEqual(matching.matchedText, "7")

        let failing = evaluator.evaluate(
            rule: rule,
            currentText: "Queue position: 12",
            previousText: nil
        )
        XCTAssertFalse(failing.isMatch)
        XCTAssertEqual(failing.numericValue, 12)
    }

    func testNumericConditionSupportsCommaDecimal() {
        let rule = TriggerRule(
            condition: .numeric(.init(comparison: .greaterThan, target: 7))
        )

        let result = evaluator.evaluate(
            rule: rule,
            currentText: "Median processing time: 7,5 seconds",
            previousText: nil
        )

        XCTAssertTrue(result.isMatch)
        XCTAssertEqual(result.numericValue, 7.5)
    }

    func testNumericRegexCaptureCondition() {
        let rule = TriggerRule(
            condition: .numeric(
                .init(
                    comparison: .greaterThanOrEqual,
                    target: 100,
                    numberPattern: "Progress: (\\d+)%"
                )
            )
        )

        let result = evaluator.evaluate(
            rule: rule,
            currentText: "Download Progress: 100%",
            previousText: nil
        )

        XCTAssertTrue(result.isMatch)
        XCTAssertEqual(result.numericValue, 100)
    }

    func testNumericConditionWithoutNumberFails() {
        let rule = TriggerRule(
            condition: .numeric(.init(comparison: .equal, target: 0))
        )

        let result = evaluator.evaluate(
            rule: rule,
            currentText: "No numeric data here",
            previousText: nil
        )

        XCTAssertFalse(result.isMatch)
        XCTAssertEqual(result.failureReason, "No numeric value found")
    }

    func testNumericEqualityUsesTolerance() {
        let rule = TriggerRule(condition: .numeric(.init(comparison: .equal, target: 2.5)))

        let result = evaluator.evaluate(
            rule: rule,
            currentText: "score 2.50",
            previousText: nil
        )

        XCTAssertTrue(result.isMatch)
    }

    func testAnyMatchModeFiresWhenOneRuleMatches() {
        let contains = TriggerRule(condition: .contains(.init(text: "done")))
        let numeric = TriggerRule(condition: .numeric(.init(comparison: .lessThan, target: 5)))

        let outcome = evaluator.evaluate(
            rules: [contains, numeric],
            matchMode: .any,
            currentText: "Build done, queue 12",
            previousText: nil
        )

        XCTAssertTrue(outcome.isMatch)
        XCTAssertEqual(outcome.matchedRuleIDs, [contains.id])
    }

    func testAllMatchModeRequiresEveryRule() {
        let contains = TriggerRule(condition: .contains(.init(text: "done")))
        let numeric = TriggerRule(condition: .numeric(.init(comparison: .lessThan, target: 5)))

        let outcome = evaluator.evaluate(
            rules: [contains, numeric],
            matchMode: .all,
            currentText: "Build done, queue 12",
            previousText: nil
        )

        XCTAssertFalse(outcome.isMatch)
        XCTAssertEqual(outcome.evaluations.count, 2)
        XCTAssertEqual(outcome.matchedRuleIDs, [contains.id])
    }

    func testDisabledRulesAreSkipped() {
        let disabled = TriggerRule(
            isEnabled: false,
            condition: .contains(.init(text: "never"))
        )
        let enabled = TriggerRule(condition: .contains(.init(text: "ready")))

        let outcome = evaluator.evaluate(
            rules: [disabled, enabled],
            matchMode: .all,
            currentText: "ready",
            previousText: nil
        )

        XCTAssertTrue(outcome.isMatch)
        XCTAssertEqual(outcome.evaluations.count, 1)
        XCTAssertEqual(outcome.evaluations.first?.ruleID, enabled.id)
    }

    func testNoEnabledRulesNeverMatches() {
        let outcome = evaluator.evaluate(
            rules: [TriggerRule(isEnabled: false, condition: .contains(.init(text: "x")))],
            matchMode: .any,
            currentText: "x",
            previousText: nil
        )

        XCTAssertFalse(outcome.isMatch)
        XCTAssertTrue(outcome.evaluations.isEmpty)
    }

    func testContainsWithEmptyNeedleFailsSafely() {
        let rule = TriggerRule(condition: .contains(.init(text: "   ")))

        let result = evaluator.evaluate(
            rule: rule,
            currentText: "anything",
            previousText: nil
        )

        XCTAssertFalse(result.isMatch)
    }
}
