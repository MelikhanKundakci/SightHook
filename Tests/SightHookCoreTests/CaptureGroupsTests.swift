import Foundation
import XCTest
@testable import SightHookCore

final class CaptureGroupsTests: XCTestCase {
    func testRuleEvaluationOutcomePropagatesCapturedGroups() {
        let rule = TriggerRule(condition: .regex(.init(pattern: "Build (\\w+) in (\\d+)s")))

        let outcome = RuleEvaluator().evaluate(
            rules: [rule],
            matchMode: .any,
            currentText: "Build failed in 12s",
            previousText: nil
        )

        XCTAssertTrue(outcome.isMatch)
        XCTAssertEqual(outcome.capturedGroups, ["failed", "12"])
        XCTAssertEqual(outcome.primaryMatch?.capturedGroups, ["failed", "12"])
    }

    func testRuleEvaluationOutcomeDefaultsToEmptyCapturedGroups() {
        let rule = TriggerRule(condition: .contains(.init(text: "READY")))

        let outcome = RuleEvaluator().evaluate(
            rules: [rule],
            matchMode: .any,
            currentText: "READY",
            previousText: nil
        )

        XCTAssertTrue(outcome.isMatch)
        XCTAssertEqual(outcome.capturedGroups, [])
        XCTAssertEqual(
            RuleEvaluationOutcome(isMatch: false, evaluations: []).capturedGroups,
            []
        )
    }

    func testActionContextCarriesCapturedGroups() {
        let context = makeTestActionContext(capturedGroups: ["alpha", "beta"])

        XCTAssertEqual(context.capturedGroups, ["alpha", "beta"])
        XCTAssertEqual(makeTestActionContext().capturedGroups, [])
    }

    func testShellEnvironmentExportsNumberedCaptureVariables() {
        let context = makeTestActionContext(
            matchedText: "Build failed in 12s",
            capturedGroups: ["failed", "12"]
        )

        let environment = ShellAction.environment(for: context)

        XCTAssertEqual(environment["SIGHTHOOK_MATCH_1"], "failed")
        XCTAssertEqual(environment["SIGHTHOOK_MATCH_2"], "12")
        XCTAssertEqual(environment["SIGHTHOOK_MATCH"], "Build failed in 12s")

        // The seven required variables remain present alongside the captures.
        for key in [
            "SIGHTHOOK_WATCHER_NAME",
            "SIGHTHOOK_APP_NAME",
            "SIGHTHOOK_WINDOW_TITLE",
            "SIGHTHOOK_TEXT",
            "SIGHTHOOK_PREV_TEXT",
            "SIGHTHOOK_MATCH",
            "SIGHTHOOK_TIMESTAMP"
        ] {
            XCTAssertNotNil(environment[key], "Missing \(key)")
        }
    }

    func testShellActionPassesCaptureGroupsToTheChildProcess() async throws {
        let outcome = await ShellAction(executor: ProcessShellExecutor()).perform(
            actionID: UUID(),
            configuration: .init(
                command: "printf '%s|%s' \"$SIGHTHOOK_MATCH_1\" \"$SIGHTHOOK_MATCH_2\"",
                timeout: 5
            ),
            context: makeTestActionContext(capturedGroups: ["alpha", "beta"])
        )

        XCTAssertTrue(outcome.succeeded)
        XCTAssertEqual(outcome.standardOutput, "alpha|beta")
    }

    func testWebhookPayloadIncludesCaptures() async throws {
        let deliverer = MockWebhookDeliverer()
        let action = WebhookAction(deliverer: deliverer)

        let outcome = await action.perform(
            actionID: UUID(),
            configuration: .init(urlString: "https://example.com/hook", timeout: 5),
            context: makeTestActionContext(capturedGroups: ["42"])
        )

        XCTAssertTrue(outcome.succeeded)
        let requests = await deliverer.requests
        let request = try XCTUnwrap(requests.first)
        XCTAssertEqual(request.payload.captures, ["42"])
    }

    func testWebhookPayloadDecodesMissingCapturesAsEmpty() throws {
        let json = """
        {"watcherName":"w","appName":"a","windowTitle":"t","text":"x","timestamp":"2025-01-01T00:00:00Z"}
        """

        let payload = try JSONDecoder().decode(
            WebhookPayload.self,
            from: Data(json.utf8)
        )

        XCTAssertEqual(payload.captures, [])
        XCTAssertEqual(payload.match, nil)
    }

    func testCoordinatorPropagatesRegexCapturesIntoActionEnvironment() async throws {
        let shell = MockShellExecutor()
        let dispatcher = ActionDispatcher(
            notification: MockNotificationDeliverer(),
            sound: MockSoundPlayer(),
            shell: shell,
            webhook: MockWebhookDeliverer()
        )
        let rule = TriggerRule(condition: .regex(.init(pattern: "queue (\\d+)")))
        let watcher = makeWindowWatcher(
            rules: [rule],
            requiredConsecutiveMatches: 1,
            cooldownSeconds: 0,
            actions: [ActionConfig(configuration: .shell(.init(command: "echo queue", timeout: 5)))]
        )
        let capture = MockCaptureProvider(
            windows: [makeTestWindow(id: 100)],
            frame: CapturedFrame(image: TestImageFactory.solid(width: 120, height: 80, color: (20, 20, 20)))
        )
        let coordinator = WatcherCoordinator(
            watcher: watcher,
            capture: capture,
            ocr: MockOCRProvider(fallback: "queue 42"),
            actionDispatcher: dispatcher
        )

        let result = await coordinator.poll(force: true)

        XCTAssertTrue(result.triggered)
        XCTAssertEqual(result.evaluation?.capturedGroups, ["42"])

        let requests = await shell.requests
        let request = try XCTUnwrap(requests.first)
        XCTAssertEqual(request.environment["SIGHTHOOK_MATCH_1"], "42")
        XCTAssertEqual(request.environment["SIGHTHOOK_MATCH"], "queue 42")
    }

    func testNotificationFallsBackToContextTextWhenMatchIsEmpty() async {
        let deliverer = MockNotificationDeliverer()
        let action = NotificationAction(deliverer: deliverer)

        _ = await action.perform(
            actionID: UUID(),
            configuration: .init(),
            context: makeTestActionContext(
                text: "FULL TEXT",
                matchedText: "   "
            )
        )

        let payloads = await deliverer.payloads
        XCTAssertEqual(payloads.first?.body, "FULL TEXT")
    }

    func testNotificationFallsBackToConditionMatchedWhenEverythingIsEmpty() async {
        let deliverer = MockNotificationDeliverer()
        let action = NotificationAction(deliverer: deliverer)

        _ = await action.perform(
            actionID: UUID(),
            configuration: .init(),
            context: makeTestActionContext(text: "", matchedText: nil)
        )

        let payloads = await deliverer.payloads
        XCTAssertEqual(payloads.first?.body, "Condition matched.")
    }
}
