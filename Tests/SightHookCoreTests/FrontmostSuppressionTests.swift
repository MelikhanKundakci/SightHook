import Foundation
import XCTest
@testable import SightHookCore

final class FrontmostSuppressionTests: XCTestCase {
    // MARK: - Codable backward compatibility

    func testWatcherDefaultsSuppressWhenFrontmostToTrueWhenOmitted() throws {
        let watcher = makeWindowWatcher()
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601

        var object = try XCTUnwrap(
            JSONSerialization.jsonObject(with: encoder.encode(watcher)) as? [String: Any]
        )
        XCTAssertEqual(object["suppressWhenFrontmost"] as? Bool, true)
        object.removeValue(forKey: "suppressWhenFrontmost")

        let data = try JSONSerialization.data(withJSONObject: object)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let decoded = try decoder.decode(Watcher.self, from: data)

        XCTAssertTrue(decoded.suppressWhenFrontmost)
    }

    func testWatcherPreservesFalseSuppressWhenFrontmostThroughJSON() throws {
        var watcher = makeWindowWatcher()
        watcher.suppressWhenFrontmost = false

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        let decoded = try decoder.decode(Watcher.self, from: encoder.encode(watcher))

        XCTAssertFalse(decoded.suppressWhenFrontmost)
    }

    func testDuplicatedPreservesSuppressWhenFrontmost() {
        var watcher = makeWindowWatcher()
        watcher.suppressWhenFrontmost = false

        XCTAssertFalse(watcher.duplicated().suppressWhenFrontmost)
    }

    // MARK: - Window-level matching helper

    func testWatchedWindowFrontmostIsTrue() {
        let target = makeWindowTarget(windowID: 100)
        let resolved = makeTestWindow(id: 100, processIdentifier: 4242)

        let isFrontmost = WorkspaceFrontmostWindowProvider.isWindowFrontmost(
            target: target,
            resolvedWindow: resolved,
            frontmostProcessIdentifier: 4242,
            frontmostBundleIdentifier: "com.example.Terminal",
            windows: [
                FrontmostWindowInfo(
                    windowID: 100,
                    layer: 0,
                    alpha: 1,
                    width: 900,
                    height: 600,
                    processIdentifier: 4242
                )
            ]
        )

        XCTAssertTrue(isFrontmost)
    }

    func testSiblingWindowOfSameAppOnTopIsNotFrontmost() {
        let target = makeWindowTarget(windowID: 100)
        let resolved = makeTestWindow(id: 100, processIdentifier: 4242)

        let isFrontmost = WorkspaceFrontmostWindowProvider.isWindowFrontmost(
            target: target,
            resolvedWindow: resolved,
            frontmostProcessIdentifier: 4242,
            frontmostBundleIdentifier: "com.example.Terminal",
            windows: [
                FrontmostWindowInfo(
                    windowID: 200,
                    layer: 0,
                    alpha: 1,
                    width: 900,
                    height: 600,
                    processIdentifier: 4242
                ),
                FrontmostWindowInfo(
                    windowID: 100,
                    layer: 0,
                    alpha: 1,
                    width: 900,
                    height: 600,
                    processIdentifier: 4242
                )
            ]
        )

        XCTAssertFalse(isFrontmost)
    }

    func testDifferentAppFrontmostIsNotFrontmost() {
        let target = makeWindowTarget(windowID: 100)
        let resolved = makeTestWindow(id: 100, processIdentifier: 4242)

        let isFrontmost = WorkspaceFrontmostWindowProvider.isWindowFrontmost(
            target: target,
            resolvedWindow: resolved,
            frontmostProcessIdentifier: 999,
            frontmostBundleIdentifier: "com.example.Other",
            windows: [
                FrontmostWindowInfo(
                    windowID: 100,
                    layer: 0,
                    alpha: 1,
                    width: 900,
                    height: 600,
                    processIdentifier: 4242
                )
            ]
        )

        XCTAssertFalse(isFrontmost)
    }

    func testSightHookFrontmostIsNeverSuppressed() {
        let target = makeWindowTarget(windowID: 100)
        let resolved = makeTestWindow(id: 100, processIdentifier: 4242)

        let isFrontmost = WorkspaceFrontmostWindowProvider.isWindowFrontmost(
            target: target,
            resolvedWindow: resolved,
            frontmostProcessIdentifier: 777,
            frontmostBundleIdentifier: "com.melikhankundakci.sighthook",
            windows: [],
            sightHookProcessIdentifier: 777
        )

        XCTAssertFalse(isFrontmost)
    }

    func testMissingWindowInfoFallsBackToTrue() {
        let target = makeWindowTarget(windowID: 100)
        let resolved = makeTestWindow(id: 100, processIdentifier: 4242)

        let isFrontmost = WorkspaceFrontmostWindowProvider.isWindowFrontmost(
            target: target,
            resolvedWindow: resolved,
            frontmostProcessIdentifier: 4242,
            frontmostBundleIdentifier: "com.example.Terminal",
            windows: []
        )

        XCTAssertTrue(isFrontmost)
    }

    // MARK: - Coordinator suppression

    func testFrontmostSuppressionMutesActionsAndDoesNotReplaySeenChange() async throws {
        let notification = MockNotificationDeliverer()
        let dispatcher = ActionDispatcher(notification: notification)
        let provider = MockFrontmostWindowProvider(isFrontmost: true)

        let ocr = MockOCRProvider(
            texts: ["ALPHA", "BETA", "BETA", "GAMMA"],
            fallback: "GAMMA"
        )
        let capture = MockCaptureProvider(
            windows: [makeTestWindow(id: 100, processIdentifier: 4242)],
            frame: CapturedFrame(
                image: TestImageFactory.solid(width: 160, height: 120, color: (30, 30, 30))
            )
        )
        let watcher = makeWindowWatcher(
            rules: [TriggerRule(condition: .textChange(.init()))],
            actions: [ActionConfig(configuration: .notification(.init()))],
            suppressWhenFrontmost: true
        )
        let coordinator = WatcherCoordinator(
            watcher: watcher,
            capture: capture,
            ocr: ocr,
            actionDispatcher: dispatcher,
            frontmostProvider: provider
        )

        _ = await coordinator.poll(force: true)

        let suppressed = await coordinator.poll(force: true)
        XCTAssertTrue(suppressed.didRunOCR)
        XCTAssertTrue(suppressed.didTextChange)
        XCTAssertTrue(suppressed.suppressedBecauseFrontmost)
        XCTAssertFalse(suppressed.triggered)
        XCTAssertEqual(suppressed.status, .watching)
        XCTAssertEqual(suppressed.actionOutcomes.count, 0)
        XCTAssertNil(suppressed.event)
        XCTAssertFalse(suppressed.isAutoPaused)
        XCTAssertNil(suppressed.lastTriggeredAt)

        let suppressedPayloads = await notification.payloads
        XCTAssertEqual(suppressedPayloads.count, 0)

        let historyAfterSuppression = await coordinator.history
        XCTAssertEqual(historyAfterSuppression.count, 2)
        XCTAssertTrue(historyAfterSuppression.allSatisfy { !$0.isTriggered })

        let snapshot = await coordinator.snapshot()
        XCTAssertFalse(snapshot.isAutoPaused)
        XCTAssertNil(snapshot.lastTriggeredAt)

        // Switch away: the change the user already saw must not belatedly fire.
        await provider.setFrontmost(false)
        let backgroundSameText = await coordinator.poll(force: true)
        XCTAssertFalse(backgroundSameText.triggered)
        XCTAssertFalse(backgroundSameText.suppressedBecauseFrontmost)
        let backgroundPayloads = await notification.payloads
        XCTAssertEqual(backgroundPayloads.count, 0)

        // A fresh change while in the background does fire.
        let backgroundChange = await coordinator.poll(force: true)
        XCTAssertTrue(backgroundChange.triggered)
        XCTAssertFalse(backgroundChange.suppressedBecauseFrontmost)
        XCTAssertEqual(backgroundChange.actionOutcomes.count, 1)
        XCTAssertNotNil(backgroundChange.lastTriggeredAt)

        let firedPayloads = await notification.payloads
        XCTAssertEqual(firedPayloads.count, 1)
    }

    func testSuppressionDisabledStillFiresWhenFrontmost() async {
        let notification = MockNotificationDeliverer()
        let dispatcher = ActionDispatcher(notification: notification)
        let provider = MockFrontmostWindowProvider(isFrontmost: true)

        let capture = MockCaptureProvider(
            windows: [makeTestWindow(id: 100, processIdentifier: 4242)],
            frame: CapturedFrame(
                image: TestImageFactory.solid(width: 160, height: 120, color: (40, 40, 40))
            )
        )
        let watcher = makeWindowWatcher(
            rules: [TriggerRule(condition: .contains(.init(text: "READY")))],
            actions: [ActionConfig(configuration: .notification(.init()))],
            suppressWhenFrontmost: false
        )
        let coordinator = WatcherCoordinator(
            watcher: watcher,
            capture: capture,
            ocr: MockOCRProvider(fallback: "READY"),
            actionDispatcher: dispatcher,
            frontmostProvider: provider
        )

        let result = await coordinator.poll(force: true)

        XCTAssertTrue(result.triggered)
        XCTAssertFalse(result.suppressedBecauseFrontmost)
        XCTAssertEqual(result.actionOutcomes.count, 1)
        XCTAssertNotNil(result.lastTriggeredAt)

        let providerCalls = await provider.callCount
        XCTAssertEqual(providerCalls, 0)

        let payloads = await notification.payloads
        XCTAssertEqual(payloads.count, 1)
    }

    func testTestActionsFiresEvenWhenWindowIsFrontmost() async {
        let notification = MockNotificationDeliverer()
        let dispatcher = ActionDispatcher(notification: notification)
        let provider = MockFrontmostWindowProvider(isFrontmost: true)

        let capture = MockCaptureProvider(
            windows: [makeTestWindow(id: 100, processIdentifier: 4242)],
            frame: CapturedFrame(
                image: TestImageFactory.solid(width: 160, height: 120, color: (50, 50, 50))
            )
        )
        let watcher = makeWindowWatcher(
            rules: [TriggerRule(condition: .contains(.init(text: "READY")))],
            actions: [ActionConfig(configuration: .notification(.init()))],
            suppressWhenFrontmost: true
        )
        let coordinator = WatcherCoordinator(
            watcher: watcher,
            capture: capture,
            ocr: MockOCRProvider(fallback: "READY"),
            actionDispatcher: dispatcher,
            frontmostProvider: provider
        )

        let poll = await coordinator.poll(force: true)
        XCTAssertTrue(poll.suppressedBecauseFrontmost)
        XCTAssertFalse(poll.triggered)

        let event = await coordinator.testActions()

        XCTAssertTrue(event.isTestRun)
        XCTAssertEqual(event.actionOutcomes.count, 1)
        XCTAssertTrue(event.actionOutcomes.allSatisfy(\.succeeded))

        let payloads = await notification.payloads
        XCTAssertEqual(payloads.count, 1)
    }
}
