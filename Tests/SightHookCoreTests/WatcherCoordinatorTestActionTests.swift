import Foundation
import XCTest
@testable import SightHookCore

final class WatcherCoordinatorTestActionTests: XCTestCase {
    private func makeDispatcher() -> (
        ActionDispatcher,
        MockNotificationDeliverer,
        MockSoundPlayer,
        MockShellExecutor,
        MockWebhookDeliverer
    ) {
        let notification = MockNotificationDeliverer()
        let sound = MockSoundPlayer()
        let shell = MockShellExecutor()
        let webhook = MockWebhookDeliverer()
        let dispatcher = ActionDispatcher(
            notification: notification,
            sound: sound,
            shell: shell,
            webhook: webhook
        )
        return (dispatcher, notification, sound, shell, webhook)
    }

    private func makeActions() -> [ActionConfig] {
        [
            ActionConfig(configuration: .notification(.init())),
            ActionConfig(configuration: .sound(.init(name: "Glass"))),
            ActionConfig(configuration: .shell(.init(command: "echo test", timeout: 5))),
            ActionConfig(configuration: .webhook(.init(urlString: "https://example.com/hook")))
        ]
    }

    func testTestActionsDispatchesWithoutMutatingRunState() async {
        let (dispatcher, notification, sound, shell, webhook) = makeDispatcher()
        let capture = MockCaptureProvider(
            windows: [makeTestWindow(id: 100)],
            frame: CapturedFrame(
                image: TestImageFactory.solid(width: 120, height: 80, color: (20, 20, 20))
            )
        )
        let ocr = MockOCRProvider(fallback: "READY")
        let watcher = makeWindowWatcher(
            cooldownSeconds: 30,
            isOneShot: true,
            actions: makeActions()
        )
        let coordinator = WatcherCoordinator(
            watcher: watcher,
            capture: capture,
            ocr: ocr,
            actionDispatcher: dispatcher
        )

        let poll = await coordinator.poll(force: true)
        XCTAssertFalse(poll.triggered)

        let before = await coordinator.snapshot()
        XCTAssertNil(before.lastTriggeredAt)
        XCTAssertFalse(before.isAutoPaused)
        XCTAssertEqual(before.consecutiveMatches, 0)

        let event = await coordinator.testActions()

        XCTAssertTrue(event.isTestRun)
        XCTAssertEqual(event.watcherID, watcher.id)
        XCTAssertEqual(event.text, "READY")
        XCTAssertEqual(event.previousText, "READY")
        XCTAssertEqual(event.matchedText, "Manual test run")
        XCTAssertEqual(event.actionOutcomes.count, 4)
        XCTAssertTrue(event.actionOutcomes.allSatisfy(\.succeeded))
        XCTAssertEqual(
            event.actionOutcomes.map(\.kind),
            [.notification, .sound, .shell, .webhook]
        )

        let payloads = await notification.payloads
        XCTAssertEqual(payloads.count, 1)
        XCTAssertEqual(payloads.first?.body, "Manual test run")

        let played = await sound.playedNames
        XCTAssertEqual(played, ["Glass"])
        let shellRequests = await shell.requests
        XCTAssertEqual(shellRequests.count, 1)
        XCTAssertEqual(shellRequests.first?.environment["SIGHTHOOK_MATCH"], "Manual test run")
        let webhookRequests = await webhook.requests
        XCTAssertEqual(webhookRequests.count, 1)
        XCTAssertEqual(webhookRequests.first?.payload.match, "Manual test run")

        let after = await coordinator.snapshot()
        XCTAssertNil(after.lastTriggeredAt)
        XCTAssertFalse(after.isAutoPaused)
        XCTAssertEqual(after.consecutiveMatches, 0)
        XCTAssertEqual(after.historyCount, before.historyCount)

        let current = await coordinator.currentWatcher
        XCTAssertNil(current.lastTriggeredAt)
        XCTAssertFalse(current.isAutoPaused)

        let history = await coordinator.history
        XCTAssertEqual(history.count, before.historyCount)
        XCTAssertTrue(history.allSatisfy { !$0.isTriggered })
    }

    func testTestActionsFallsBackToSampleTextBeforeAnyOCR() async {
        let (dispatcher, _, _, _, _) = makeDispatcher()
        let capture = MockCaptureProvider(
            windows: [makeTestWindow(id: 100)],
            frame: CapturedFrame(
                image: TestImageFactory.solid(width: 60, height: 40, color: (5, 5, 5))
            )
        )
        let coordinator = WatcherCoordinator(
            watcher: makeWindowWatcher(actions: makeActions()),
            capture: capture,
            ocr: MockOCRProvider(fallback: "READY"),
            actionDispatcher: dispatcher
        )

        let event = await coordinator.testActions()

        XCTAssertTrue(event.isTestRun)
        XCTAssertEqual(event.text, "Sample OCR test text")
        XCTAssertNil(event.previousText)
        XCTAssertEqual(event.matchedText, "Manual test run")
        XCTAssertEqual(event.actionOutcomes.count, 4)
    }
}
