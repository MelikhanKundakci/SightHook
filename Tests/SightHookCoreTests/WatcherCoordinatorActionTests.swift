import Foundation
import XCTest
@testable import SightHookCore

final class WatcherCoordinatorActionTests: XCTestCase {
    func testTriggerDispatchesAllActionsAndLogsStructuredOutcomes() async throws {
        let notification = MockNotificationDeliverer()
        let sound = MockSoundPlayer()
        let shell = MockShellExecutor(
            result: ShellExecutionResult(
                exitCode: 0,
                standardOutput: "shell-hook-ok",
                standardError: "",
                duration: 0.01,
                timedOut: false
            )
        )
        let webhook = MockWebhookDeliverer(
            result: WebhookDeliveryResult(
                statusCode: 200,
                responseBody: "webhook-ok",
                duration: 0.01
            )
        )
        let dispatcher = ActionDispatcher(
            notification: notification,
            sound: sound,
            shell: shell,
            webhook: webhook
        )

        let actions = [
            ActionConfig(configuration: .notification(.init())),
            ActionConfig(configuration: .sound(.init(name: "Glass"))),
            ActionConfig(configuration: .shell(.init(command: "echo shell-hook-ok", timeout: 5))),
            ActionConfig(configuration: .webhook(.init(
                urlString: "https://example.com/hook",
                timeout: 5
            )))
        ]

        let rules = [TriggerRule(condition: .contains(.init(text: "READY")))]
        let watcher = makeWindowWatcher(rules: rules, actions: actions)
        let window = makeTestWindow(id: 100, title: "Build — zsh")
        let capture = MockCaptureProvider(
            windows: [window],
            frame: CapturedFrame(
                image: TestImageFactory.solid(width: 120, height: 80, color: (30, 30, 30))
            )
        )
        let ocr = MockOCRProvider(fallback: "READY")
        let coordinator = WatcherCoordinator(
            watcher: watcher,
            capture: capture,
            ocr: ocr,
            actionDispatcher: dispatcher
        )

        let result = await coordinator.poll(force: true)

        XCTAssertTrue(result.triggered)
        XCTAssertEqual(result.actionOutcomes.count, 4)
        XCTAssertTrue(result.actionOutcomes.allSatisfy(\.succeeded))

        let event = try XCTUnwrap(result.event)
        XCTAssertTrue(event.isTriggered)
        XCTAssertEqual(event.watcherID, watcher.id)
        XCTAssertEqual(event.text, "READY")
        XCTAssertEqual(event.matchedRuleIDs, [rules[0].id])
        XCTAssertEqual(event.match, "READY")
        XCTAssertEqual(event.actionOutcomes.count, 4)
        XCTAssertEqual(
            event.actionOutcomes.map(\.kind),
            [.notification, .sound, .shell, .webhook]
        )

        let notificationPayloads = await notification.payloads
        XCTAssertEqual(notificationPayloads.count, 1)
        XCTAssertEqual(notificationPayloads[0].watcherID, watcher.id)
        XCTAssertEqual(notificationPayloads[0].targetBundleIdentifier, "com.example.Terminal")
        XCTAssertEqual(notificationPayloads[0].targetProcessIdentifier, 4242)
        XCTAssertEqual(notificationPayloads[0].body, "READY")

        let shellRequests = await shell.requests
        let shellRequest = try XCTUnwrap(shellRequests.first)
        XCTAssertEqual(shellRequest.environment["SIGHTHOOK_WATCHER_NAME"], "Test Watcher")
        XCTAssertEqual(shellRequest.environment["SIGHTHOOK_APP_NAME"], "Terminal")
        XCTAssertEqual(shellRequest.environment["SIGHTHOOK_WINDOW_TITLE"], "Build — zsh")
        XCTAssertEqual(shellRequest.environment["SIGHTHOOK_TEXT"], "READY")
        XCTAssertEqual(shellRequest.environment["SIGHTHOOK_MATCH"], "READY")

        let webhookRequests = await webhook.requests
        let webhookRequest = try XCTUnwrap(webhookRequests.first)
        XCTAssertEqual(webhookRequest.payload.watcherName, "Test Watcher")
        XCTAssertEqual(webhookRequest.payload.appName, "Terminal")
        XCTAssertEqual(webhookRequest.payload.windowTitle, "Build — zsh")
        XCTAssertEqual(webhookRequest.payload.text, "READY")
        XCTAssertEqual(webhookRequest.payload.match, "READY")

        let playedNames = await sound.playedNames
        XCTAssertEqual(playedNames, ["Glass"])

        let history = await coordinator.history
        XCTAssertEqual(history.count, 1)
        XCTAssertTrue(history[0].isTriggered)
    }
}
