import Foundation
import XCTest
@testable import SightHookCore

final class ModelCodingTests: XCTestCase {
    private func jsonObject(_ value: some Encodable) throws -> [String: Any] {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(value)
        let object = try JSONSerialization.jsonObject(with: data)
        return try XCTUnwrap(object as? [String: Any])
    }

    func testNumericTriggerRuleUsesReadableTaggedJSON() throws {
        let rule = TriggerRule(
            isEnabled: true,
            condition: .numeric(
                .init(comparison: .lessThan, target: 10, numberPattern: "Queue: (\\d+)")
            )
        )

        let object = try jsonObject(rule)
        XCTAssertEqual(object["type"] as? String, "numeric")
        XCTAssertEqual(object["isEnabled"] as? Bool, true)

        let numeric = try XCTUnwrap(object["numeric"] as? [String: Any])
        XCTAssertEqual(numeric["comparison"] as? String, "less_than")
        XCTAssertEqual(numeric["target"] as? Double, 10)
        XCTAssertEqual(numeric["numberPattern"] as? String, "Queue: (\\d+)")

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let decoded = try JSONDecoder().decode(TriggerRule.self, from: encoder.encode(rule))
        XCTAssertEqual(decoded, rule)
    }

    func testRegexTriggerRuleRoundTrips() throws {
        let rule = TriggerRule(
            condition: .regex(.init(pattern: "Build (\\w+)", isCaseSensitive: true, ignoresWhitespace: false))
        )

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let decoded = try JSONDecoder().decode(TriggerRule.self, from: encoder.encode(rule))

        XCTAssertEqual(decoded, rule)
    }

    func testActionConfigUsesReadableTaggedJSON() throws {
        let shellAction = ActionConfig(
            configuration: .shell(.init(command: "say 'Build finished'", timeout: 5))
        )

        let object = try jsonObject(shellAction)
        XCTAssertEqual(object["type"] as? String, "shell")

        let shell = try XCTUnwrap(object["shell"] as? [String: Any])
        XCTAssertEqual(shell["command"] as? String, "say 'Build finished'")
        XCTAssertEqual(shell["timeout"] as? Double, 5)

        let decoded = try JSONDecoder().decode(ActionConfig.self, from: JSONEncoder().encode(shellAction))
        XCTAssertEqual(decoded, shellAction)
    }

    func testNotificationAndWebhookActionsRoundTrip() throws {
        let notification = ActionConfig(configuration: .notification(.init()))
        let webhook = ActionConfig(
            configuration: .webhook(
                .init(
                    urlString: "https://example.com/hook",
                    timeout: 8,
                    additionalHeaders: ["Authorization": "Bearer token"]
                )
            )
        )

        let encoder = JSONEncoder()
        let decoder = JSONDecoder()

        XCTAssertEqual(
            try decoder.decode(ActionConfig.self, from: encoder.encode(notification)),
            notification
        )
        XCTAssertEqual(
            try decoder.decode(ActionConfig.self, from: encoder.encode(webhook)),
            webhook
        )
    }

    func testWatcherRoundTripsThroughHumanReadableJSON() throws {
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        let watcher = Watcher(
            id: UUID(uuidString: "A5AA9606-6F29-4F9A-9F2A-A0BABB3E29B2")!,
            name: "Terminal build finished",
            target: WatcherTarget(
                window: WindowTarget(
                    windowID: 4242,
                    bundleIdentifier: "com.apple.Terminal",
                    applicationName: "Terminal",
                    windowTitle: "SightHook — zsh",
                    normalizedCrop: NormalizedRect(x: 0.1, y: 0.2, width: 0.8, height: 0.6),
                    lastKnownFrame: ScreenRect(x: 120, y: 180, width: 900, height: 600)
                )
            ),
            pollingInterval: .twoSeconds,
            ocrOptions: OCRRequestOptions(accuracy: .accurate, boostsContrast: true),
            rules: [
                TriggerRule(condition: .contains(.init(text: "BUILD SUCCEEDED"))),
                TriggerRule(condition: .numeric(.init(comparison: .greaterThanOrEqual, target: 100)))
            ],
            matchMode: .any,
            requiredConsecutiveMatches: 2,
            cooldown: CooldownPolicy(seconds: 45, isOneShot: true),
            actions: [
                ActionConfig(configuration: .notification(.init())),
                ActionConfig(configuration: .sound(.init(name: "Glass"))),
                ActionConfig(configuration: .shell(.init(command: "echo done", timeout: 15)))
            ],
            createdAt: date,
            updatedAt: date,
            lastTriggeredAt: date
        )

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        let data = try encoder.encode(watcher)
        let decoded = try decoder.decode(Watcher.self, from: data)

        XCTAssertEqual(decoded, watcher)

        let json = try XCTUnwrap(String(data: data, encoding: .utf8))
        XCTAssertTrue(json.contains("\"type\" : \"contains\""))
        XCTAssertTrue(json.contains("\"normalizedCrop\""))
        XCTAssertTrue(json.contains("\"bundleIdentifier\" : \"com.apple.Terminal\""))
    }

    func testWebhookPayloadUsesCamelCaseFields() throws {
        let payload = WebhookPayload(
            watcherName: "Build watcher",
            appName: "Terminal",
            windowTitle: "build — zsh",
            text: "BUILD SUCCEEDED",
            previousText: "Building…",
            match: "BUILD SUCCEEDED",
            timestamp: "2025-01-02T03:04:05Z"
        )

        let object = try jsonObject(payload)

        XCTAssertEqual(object["watcherName"] as? String, "Build watcher")
        XCTAssertEqual(object["appName"] as? String, "Terminal")
        XCTAssertEqual(object["windowTitle"] as? String, "build — zsh")
        XCTAssertEqual(object["previousText"] as? String, "Building…")
        XCTAssertEqual(object["match"] as? String, "BUILD SUCCEEDED")
        XCTAssertEqual(object["timestamp"] as? String, "2025-01-02T03:04:05Z")
        XCTAssertNil(object["watcher_name"])
    }

    func testWebhookPayloadIncludesNullOptionalFields() throws {
        let payload = WebhookPayload(
            watcherName: "Watcher",
            appName: "Terminal",
            windowTitle: "Build",
            text: "READY",
            previousText: nil,
            match: nil,
            timestamp: "2025-01-02T03:04:05Z"
        )

        let object = try jsonObject(payload)

        XCTAssertTrue(object["previousText"] is NSNull)
        XCTAssertTrue(object["match"] is NSNull)
    }

    func testFixedScreenRegionRoundTrips() throws {
        let target = WatcherTarget(
            fixedRegion: FixedScreenRegion(
                displayID: 1,
                displayName: "Studio Display",
                normalizedCrop: NormalizedRect(x: 0.25, y: 0.25, width: 0.5, height: 0.5)
            )
        )

        let decoded = try JSONDecoder().decode(
            WatcherTarget.self,
            from: JSONEncoder().encode(target)
        )

        XCTAssertEqual(decoded, target)
    }

    func testOCREventRoundTrips() throws {
        let event = OCREvent(
            watcherID: UUID(),
            text: "BUILD SUCCEEDED",
            previousText: "Building…",
            isTriggered: true,
            matchedRuleIDs: [UUID()],
            match: "SUCCEEDED",
            snippet: "…BUILD SUCCEEDED…",
            actionOutcomes: [
                ActionOutcome(
                    actionID: UUID(),
                    kind: .shell,
                    succeeded: true,
                    detail: "Exit code 0"
                )
            ]
        )

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        let decoded = try decoder.decode(OCREvent.self, from: encoder.encode(event))
        XCTAssertEqual(decoded.id, event.id)
        XCTAssertEqual(decoded.snippet, event.snippet)
        XCTAssertEqual(decoded.actionOutcomes, event.actionOutcomes)
    }

    func testWatcherDecodesGracefullyWithoutAutoPausedField() throws {
        let watcher = makeLegacyWatcher()
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        var object = try XCTUnwrap(
            JSONSerialization.jsonObject(with: encoder.encode(watcher)) as? [String: Any]
        )
        XCTAssertNotNil(object["isAutoPaused"])
        object.removeValue(forKey: "isAutoPaused")

        let data = try JSONSerialization.data(withJSONObject: object)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let decoded = try decoder.decode(Watcher.self, from: data)

        XCTAssertFalse(decoded.isAutoPaused)
        XCTAssertEqual(decoded.id, watcher.id)
        XCTAssertEqual(decoded.name, watcher.name)
        XCTAssertEqual(decoded.requiredConsecutiveMatches, watcher.requiredConsecutiveMatches)
    }

    func testWatcherEncodesAutoPausedFlag() throws {
        var watcher = makeLegacyWatcher()
        watcher.isAutoPaused = true
        watcher.cooldown = CooldownPolicy(seconds: 0, isOneShot: true)

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let object = try jsonObject(watcher)

        XCTAssertEqual(object["isAutoPaused"] as? Bool, true)

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let decoded = try decoder.decode(Watcher.self, from: encoder.encode(watcher))
        XCTAssertEqual(decoded, watcher)
    }

    private func makeLegacyWatcher() -> Watcher {
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        return Watcher(
            id: UUID(uuidString: "A5AA9606-6F29-4F9A-9F2A-A0BABB3E29B2")!,
            name: "Legacy watcher",
            target: WatcherTarget(
                window: WindowTarget(
                    windowID: 100,
                    bundleIdentifier: "com.example.Terminal",
                    applicationName: "Terminal",
                    windowTitle: "Build — zsh",
                    normalizedCrop: NormalizedRect(x: 0.1, y: 0.2, width: 0.8, height: 0.6)
                )
            ),
            rules: [TriggerRule(condition: .contains(.init(text: "READY")))],
            requiredConsecutiveMatches: 2,
            createdAt: date,
            updatedAt: date
        )
    }
}
