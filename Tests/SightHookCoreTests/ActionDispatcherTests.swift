import Foundation
import XCTest
@testable import SightHookCore

final class ActionDispatcherTests: XCTestCase {
    func testDispatchesAllActionsAndPreservesConfigurationOrder() async {
        let notification = MockNotificationDeliverer()
        let sound = MockSoundPlayer()
        let shell = MockShellExecutor(
            result: ShellExecutionResult(
                exitCode: 0,
                standardOutput: "hook-ok",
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
            ActionConfig(configuration: .shell(.init(command: "echo hook-ok", timeout: 5))),
            ActionConfig(configuration: .webhook(.init(
                urlString: "https://example.com/hook",
                timeout: 5
            )))
        ]

        let outcomes = await dispatcher.dispatch(
            actions: actions,
            context: makeTestActionContext()
        )

        XCTAssertEqual(outcomes.map(\.actionID), actions.map(\.id))
        XCTAssertEqual(outcomes.map(\.kind), [.notification, .sound, .shell, .webhook])
        XCTAssertTrue(outcomes.allSatisfy(\.succeeded))
        XCTAssertEqual(outcomes[2].exitCode, 0)
        XCTAssertEqual(outcomes[2].standardOutput, "hook-ok")
        XCTAssertEqual(outcomes[3].httpStatusCode, 200)
        XCTAssertEqual(outcomes[3].responseBody, "webhook-ok")
    }

    func testFailingActionDoesNotBlockOtherActions() async {
        let notification = MockNotificationDeliverer()
        let sound = MockSoundPlayer()
        let shell = MockShellExecutor()
        await shell.setFailure(.launchFailed("zsh unavailable"))
        let webhook = MockWebhookDeliverer()
        let dispatcher = ActionDispatcher(
            notification: notification,
            sound: sound,
            shell: shell,
            webhook: webhook
        )

        let actions = [
            ActionConfig(configuration: .shell(.init(command: "exit 1", timeout: 5))),
            ActionConfig(configuration: .notification(.init())),
            ActionConfig(configuration: .sound(.init(name: "Pop"))),
            ActionConfig(configuration: .webhook(.init(
                urlString: "https://example.com/hook",
                timeout: 5
            )))
        ]

        let outcomes = await dispatcher.dispatch(
            actions: actions,
            context: makeTestActionContext()
        )

        XCTAssertEqual(outcomes.count, 4)
        XCTAssertFalse(outcomes[0].succeeded)
        XCTAssertTrue(outcomes[0].errorMessage?.contains("zsh unavailable") ?? false)
        XCTAssertTrue(outcomes[1].succeeded)
        XCTAssertTrue(outcomes[2].succeeded)
        XCTAssertTrue(outcomes[3].succeeded)

        let payloads = await notification.payloads
        let playedNames = await sound.playedNames
        let webhookRequests = await webhook.requests
        XCTAssertEqual(payloads.count, 1)
        XCTAssertEqual(playedNames, ["Pop"])
        XCTAssertEqual(webhookRequests.count, 1)
    }

    func testDisabledActionsAreSkipped() async {
        let notification = MockNotificationDeliverer()
        let dispatcher = ActionDispatcher(
            notification: notification,
            sound: MockSoundPlayer(),
            shell: MockShellExecutor(),
            webhook: MockWebhookDeliverer()
        )

        let disabled = ActionConfig(
            isEnabled: false,
            configuration: .sound(.init(name: "Glass"))
        )
        let enabled = ActionConfig(configuration: .notification(.init()))

        let outcomes = await dispatcher.dispatch(
            actions: [disabled, enabled],
            context: makeTestActionContext()
        )

        XCTAssertEqual(outcomes.count, 1)
        XCTAssertEqual(outcomes[0].actionID, enabled.id)
        let payloads = await notification.payloads
        XCTAssertEqual(payloads.count, 1)
    }

    func testActionsRunConcurrently() async {
        let shell = MockShellExecutor()
        await shell.setDelay(nanoseconds: 400_000_000)
        let webhook = MockWebhookDeliverer()
        await webhook.setDelay(nanoseconds: 400_000_000)
        let dispatcher = ActionDispatcher(
            notification: MockNotificationDeliverer(),
            sound: MockSoundPlayer(),
            shell: shell,
            webhook: webhook
        )

        let actions = [
            ActionConfig(configuration: .shell(.init(command: "echo ok", timeout: 5))),
            ActionConfig(configuration: .webhook(.init(
                urlString: "https://example.com/hook",
                timeout: 5
            )))
        ]

        let startedAt = Date()
        let outcomes = await dispatcher.dispatch(
            actions: actions,
            context: makeTestActionContext()
        )
        let elapsed = Date().timeIntervalSince(startedAt)

        XCTAssertEqual(outcomes.count, 2)
        XCTAssertLessThan(elapsed, 0.7)
    }
}
