import Foundation
import XCTest
@testable import SightHookCore

final class WatcherDuplicateImportExportTests: XCTestCase {
    private let fixedDate = Date(timeIntervalSince1970: 1_700_000_000)

    private func makeWatcher(name: String = "Build watcher") -> Watcher {
        Watcher(
            id: UUID(uuidString: "A5AA9606-6F29-4F9A-9F2A-A0BABB3E29B2")!,
            name: name,
            target: WatcherTarget(window: makeWindowTarget()),
            pollingInterval: .twoSeconds,
            rules: [TriggerRule(condition: .contains(.init(text: "READY")))],
            cooldown: CooldownPolicy(seconds: 30, isOneShot: true),
            actions: [ActionConfig(configuration: .sound(.init(name: "Glass")))],
            createdAt: fixedDate,
            updatedAt: fixedDate,
            lastTriggeredAt: fixedDate,
            isAutoPaused: true,
            snoozedUntil: fixedDate.addingTimeInterval(600)
        )
    }

    func testDuplicatedUsesFreshIdentityAndResetsRunState() {
        let watcher = makeWatcher()
        let now = fixedDate.addingTimeInterval(120)

        let copy = watcher.duplicated(now: now)

        XCTAssertNotEqual(copy.id, watcher.id)
        XCTAssertEqual(copy.name, "Build watcher Copy")
        XCTAssertFalse(copy.isAutoPaused)
        XCTAssertNil(copy.lastTriggeredAt)
        XCTAssertNil(copy.snoozedUntil)
        XCTAssertEqual(copy.createdAt, now)
        XCTAssertEqual(copy.updatedAt, now)
        XCTAssertEqual(copy.target, watcher.target)
        XCTAssertEqual(copy.rules, watcher.rules)
        XCTAssertEqual(copy.actions, watcher.actions)
        XCTAssertEqual(copy.cooldown, watcher.cooldown)
    }

    func testDuplicatedProducesUniqueNames() {
        let watcher = makeWatcher()

        XCTAssertEqual(
            watcher.duplicated(existingNames: ["Build watcher Copy"]).name,
            "Build watcher Copy 2"
        )
        XCTAssertEqual(
            watcher.duplicated(
                existingNames: ["Build watcher Copy", "Build watcher Copy 2"]
            ).name,
            "Build watcher Copy 3"
        )
        XCTAssertEqual(
            watcher.duplicated(
                existingNames: [
                    "Build watcher Copy",
                    "Build watcher Copy 2",
                    "Build watcher Copy 3"
                ]
            ).name,
            "Build watcher Copy 4"
        )
    }

    func testExportDataWritesVersionedPrettyPrintedDocument() throws {
        let store = WatcherStore(fileURL: temporaryStoreURL())
        let watchers = [makeWatcher()]

        let data = try store.exportData(for: watchers)
        let text = try XCTUnwrap(String(data: data, encoding: .utf8))
        XCTAssertTrue(text.contains("\n"))

        let object = try XCTUnwrap(
            JSONSerialization.jsonObject(with: data) as? [String: Any]
        )
        XCTAssertEqual(object["version"] as? Int, WatcherStore.schemaVersion)
        XCTAssertEqual((object["watchers"] as? [Any])?.count, 1)

        XCTAssertEqual(try store.importData(data), watchers)
    }

    func testImportDataAcceptsBareWatcherArray() throws {
        let store = WatcherStore(fileURL: temporaryStoreURL())
        let watchers = [makeWatcher(), makeWatcher(name: "Second watcher")]

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(watchers)

        XCTAssertEqual(try store.importData(data), watchers)
    }

    func testImportDataAcceptsSingleWatcherObject() throws {
        let store = WatcherStore(fileURL: temporaryStoreURL())
        let watcher = makeWatcher()

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(watcher)

        XCTAssertEqual(try store.importData(data), [watcher])
    }

    func testImportDataRejectsUnsupportedFutureVersion() {
        let store = WatcherStore(fileURL: temporaryStoreURL())
        let data = Data("{\"version\":999,\"watchers\":[]}".utf8)

        do {
            _ = try store.importData(data)
            XCTFail("Expected an unsupported-version error")
        } catch let error as WatcherStoreError {
            XCTAssertEqual(error, .unsupportedVersion(999))
        } catch {
            XCTFail("Unexpected error type: \(error)")
        }
    }

    func testImportDataRejectsUnparseableJSON() {
        let store = WatcherStore(fileURL: temporaryStoreURL())
        let data = Data("this is not json".utf8)

        do {
            _ = try store.importData(data)
            XCTFail("Expected a read error")
        } catch let error as WatcherStoreError {
            guard case .readFailed = error else {
                return XCTFail("Unexpected store error: \(error)")
            }
        } catch {
            XCTFail("Unexpected error type: \(error)")
        }
    }

    private func temporaryStoreURL() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("SightHookImportExport-\(UUID().uuidString)")
            .appendingPathComponent("watchers.json")
    }
}
