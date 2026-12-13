import Foundation
import XCTest
@testable import SightHookCore

final class NotificationActionTests: XCTestCase {
    func testNotificationActionBuildsPayloadAndTargetMetadata() async {
        let deliverer = MockNotificationDeliverer()
        let action = NotificationAction(deliverer: deliverer)
        let context = makeTestActionContext()

        let outcome = await action.perform(
            actionID: UUID(),
            configuration: .init(),
            context: context
        )

        XCTAssertTrue(outcome.succeeded)
        let payloads = await deliverer.payloads
        XCTAssertEqual(payloads.count, 1)

        let payload = payloads[0]
        XCTAssertEqual(payload.title, "Build watcher")
        XCTAssertEqual(payload.body, "BUILD SUCCEEDED")
        XCTAssertEqual(payload.watcherID, context.watcherID)
        XCTAssertEqual(payload.watcherName, "Build watcher")
        XCTAssertEqual(payload.targetBundleIdentifier, "com.example.Terminal")
        XCTAssertEqual(payload.targetProcessIdentifier, 4242)
    }

    func testNotificationActionSurfacesDeliveryFailure() async {
        let deliverer = MockNotificationDeliverer()
        await deliverer.setFailure(.deliveryFailed("permission missing"))
        let action = NotificationAction(deliverer: deliverer)

        let outcome = await action.perform(
            actionID: UUID(),
            configuration: .init(),
            context: makeTestActionContext()
        )

        XCTAssertFalse(outcome.succeeded)
        XCTAssertTrue(outcome.errorMessage?.contains("permission missing") ?? false)
    }

    func testNotificationActionSurfacesAuthorizationDenied() async {
        let deliverer = MockNotificationDeliverer()
        await deliverer.setFailure(.authorizationDenied)
        let action = NotificationAction(deliverer: deliverer)

        let outcome = await action.perform(
            actionID: UUID(),
            configuration: .init(),
            context: makeTestActionContext()
        )

        XCTAssertFalse(outcome.succeeded)
        XCTAssertEqual(
            outcome.errorMessage,
            NotificationDeliveryError.authorizationDenied.errorDescription
        )
        XCTAssertTrue(outcome.errorMessage?.contains("System Settings") ?? false)
    }

    func testNotificationUserInfoCarriesWatcherAndTargetMetadata() {
        let payload = NotificationPayload(
            title: "Build watcher",
            body: "BUILD SUCCEEDED",
            watcherID: UUID(uuidString: "A5AA9606-6F29-4F9A-9F2A-A0BABB3E29B2")!,
            watcherName: "Build watcher",
            targetBundleIdentifier: "com.example.Terminal",
            targetProcessIdentifier: 4242
        )

        let userInfo = UserNotificationDelivery.makeUserInfo(for: payload)

        XCTAssertEqual(
            userInfo[NotificationUserInfoKey.watcherID] as? String,
            "A5AA9606-6F29-4F9A-9F2A-A0BABB3E29B2"
        )
        XCTAssertEqual(
            userInfo[NotificationUserInfoKey.watcherName] as? String,
            "Build watcher"
        )
        XCTAssertEqual(
            userInfo[NotificationUserInfoKey.targetBundleIdentifier] as? String,
            "com.example.Terminal"
        )
        XCTAssertEqual(
            userInfo[NotificationUserInfoKey.targetProcessIdentifier] as? Int,
            4242
        )
    }

    func testUserNotificationDeliveryIsGuardedOutsideAnAppBundle() async {
        XCTAssertFalse(UserNotificationDelivery.isAvailableInCurrentProcess)

        do {
            try await UserNotificationDelivery().deliver(
                NotificationPayload(
                    title: "Title",
                    body: "Body",
                    watcherID: UUID(),
                    watcherName: "Test"
                )
            )
            XCTFail("Expected notification delivery to be unavailable in unit tests")
        } catch {
            XCTAssertEqual(error as? NotificationDeliveryError, .notAvailable)
        }
    }
}

final class SoundActionTests: XCTestCase {
    func testSoundActionUsesConfiguredSystemSound() async {
        let player = MockSoundPlayer()
        let action = SoundAction(player: player)

        let outcome = await action.perform(
            actionID: UUID(),
            configuration: .init(name: "Submarine"),
            context: makeTestActionContext()
        )

        XCTAssertTrue(outcome.succeeded)
        let names = await player.playedNames
        XCTAssertEqual(names, ["Submarine"])
    }

    func testSoundActionSurfacesPlaybackFailure() async {
        let player = MockSoundPlayer()
        await player.setFailure(.soundNotFound("Nonexistent"))
        let action = SoundAction(player: player)

        let outcome = await action.perform(
            actionID: UUID(),
            configuration: .init(name: "Nonexistent"),
            context: makeTestActionContext()
        )

        XCTAssertFalse(outcome.succeeded)
        XCTAssertTrue(outcome.errorMessage?.contains("Nonexistent") ?? false)
    }

    func testSystemSoundCatalogContainsNativeChoices() {
        for name in ["Glass", "Ping", "Pop", "Hero", "Submarine", "Basso", "Funk", "Purr"] {
            XCTAssertTrue(SystemSoundCatalog.names.contains(name))
        }
    }
}
