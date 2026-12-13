import Foundation
import XCTest
@testable import SightHookCore

final class RuleEvaluatorInactivityTests: XCTestCase {
    private let evaluator = RuleEvaluator()

    func testInactivityWaitsForThreshold() {
        let rule = TriggerRule(condition: .inactivity(seconds: 60))

        let result = evaluator.evaluate(
            rule: rule,
            currentText: "READY",
            previousText: nil,
            unchangedDuration: 59
        )

        XCTAssertFalse(result.isMatch)
        XCTAssertEqual(result.failureReason, "Unchanged for 59s (< 60s)")
    }

    func testInactivityMatchesAtThresholdWithClearText() {
        let rule = TriggerRule(condition: .inactivity(seconds: 60))

        let result = evaluator.evaluate(
            rule: rule,
            currentText: "READY",
            previousText: nil,
            unchangedDuration: 62
        )

        XCTAssertTrue(result.isMatch)
        XCTAssertEqual(result.matchedText, "Unchanged for 62s (>= 60s)")
        XCTAssertEqual(result.snippet, "Unchanged for 62s (>= 60s)")
    }

    func testInactivityClampsSecondsToOne() {
        let rule = TriggerRule(condition: .inactivity(seconds: 0))
        XCTAssertEqual(rule.condition, .inactivity(seconds: 1))

        let result = evaluator.evaluate(
            rule: rule,
            currentText: "READY",
            previousText: nil,
            unchangedDuration: 1
        )

        XCTAssertTrue(result.isMatch)
        XCTAssertEqual(result.matchedText, "Unchanged for 1s (>= 1s)")
    }

    func testInactivityRequiresBaselineText() {
        let rule = TriggerRule(condition: .inactivity(seconds: 10))

        let result = evaluator.evaluate(
            rule: rule,
            currentText: "READY",
            previousText: nil,
            unchangedDuration: 30,
            hasBaselineText: false
        )

        XCTAssertFalse(result.isMatch)
        XCTAssertEqual(result.failureReason, "Waiting for a baseline sample")
    }

    func testInactivityRuleRoundTripsThroughTaggedJSON() throws {
        let rule = TriggerRule(
            condition: .inactivity(seconds: 30, ignoresWhitespace: false)
        )

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(rule)

        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(object["type"] as? String, "inactivity")
        let inactivity = try XCTUnwrap(object["inactivity"] as? [String: Any])
        XCTAssertEqual(inactivity["seconds"] as? Double, 30)
        XCTAssertEqual(inactivity["ignoresWhitespace"] as? Bool, false)

        let decoded = try JSONDecoder().decode(TriggerRule.self, from: data)
        XCTAssertEqual(decoded, rule)
    }

    func testInactivityContributesToOutcome() {
        let inactivity = TriggerRule(condition: .inactivity(seconds: 60))
        let contains = TriggerRule(condition: .contains(.init(text: "absent")))

        let outcome = evaluator.evaluate(
            rules: [inactivity, contains],
            matchMode: .any,
            currentText: "READY",
            previousText: nil,
            unchangedDuration: 90
        )

        XCTAssertTrue(outcome.isMatch)
        XCTAssertEqual(outcome.matchedRuleIDs, [inactivity.id])
    }
}
