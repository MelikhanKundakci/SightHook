import Foundation
import XCTest
@testable import SightHookCore

final class WatcherStoreTests: XCTestCase {
    func testDefaultFileURLIsUnderApplicationSupport() {
        XCTAssertTrue(
            WatcherStore.defaultFileURL.path.hasSuffix(
                "/Library/Application Support/SightHook/watchers.json"
            )
        )
    }

    func testSaveCreatesDirectoriesAndPrettyVersionedJSONRoundTrips() throws {
        let root = makeTemporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }

        let fileURL = root.appendingPathComponent("nested/SightHook/watchers.json")
        let store = WatcherStore(fileURL: fileURL)
        let watchers = [makePersistedWatcher()]

        try store.save(watchers)

        XCTAssertTrue(
            FileManager.default.fileExists(
                atPath: fileURL.deletingLastPathComponent().path
            )
        )
        let data = try Data(contentsOf: fileURL)
        let json = try XCTUnwrap(
            JSONSerialization.jsonObject(with: data) as? [String: Any]
        )
        XCTAssertEqual(json["version"] as? Int, WatcherStore.schemaVersion)
        XCTAssertEqual((json["watchers"] as? [Any])?.count, 1)

        let text = try XCTUnwrap(String(data: data, encoding: .utf8))
        XCTAssertTrue(text.contains("\n"))
        let versionRange = try XCTUnwrap(text.range(of: "\"version\""))
        let watchersRange = try XCTUnwrap(text.range(of: "\"watchers\""))
        XCTAssertLessThan(versionRange.lowerBound, watchersRange.lowerBound)

        XCTAssertEqual(try store.load(), watchers)
    }

    func testSaveOverwritesCompleteFileWithoutTemporaryArtifacts() throws {
        let root = makeTemporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }

        let fileURL = root.appendingPathComponent("SightHook/watchers.json")
        let store = WatcherStore(fileURL: fileURL)
        let first = [makePersistedWatcher(name: "First")]
        let second = [makePersistedWatcher(name: "Second")]

        try store.save(first)
        try store.save(second)

        XCTAssertEqual(try store.load(), second)

        let files = try FileManager.default.contentsOfDirectory(
            atPath: fileURL.deletingLastPathComponent().path
        )
        XCTAssertEqual(files, ["watchers.json"])
    }

    func testCorruptJSONIsBackedUpAndLoadSurfacesClearError() throws {
        let root = makeTemporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }

        let fileURL = root.appendingPathComponent("SightHook/watchers.json")
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let corruptData = Data("{ \"version\": 1, \"watchers\": [".utf8)
        try corruptData.write(to: fileURL)

        let store = WatcherStore(fileURL: fileURL)

        do {
            _ = try store.load()
            XCTFail("Expected a corrupt-file error")
        } catch let error as WatcherStoreError {
            guard case .corruptFile(let originalURL, let backupURL, let reason) = error else {
                return XCTFail("Unexpected store error: \(error)")
            }

            XCTAssertEqual(originalURL, fileURL)
            let unwrappedBackupURL = try XCTUnwrap(backupURL)
            XCTAssertTrue(FileManager.default.fileExists(atPath: unwrappedBackupURL.path))
            XCTAssertEqual(try Data(contentsOf: unwrappedBackupURL), corruptData)
            XCTAssertFalse(FileManager.default.fileExists(atPath: fileURL.path))
            XCTAssertFalse(reason.isEmpty)
            XCTAssertTrue(error.localizedDescription.contains("backed up"))
        } catch {
            XCTFail("Unexpected error type: \(error)")
        }

        XCTAssertEqual(try store.load(), [])
    }

    func testUnsupportedVersionSurfacesWithoutMovingTheFile() throws {
        let root = makeTemporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }

        let fileURL = root.appendingPathComponent("SightHook/watchers.json")
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try Data("{ \"version\": 999, \"watchers\": [] }".utf8).write(to: fileURL)
        let store = WatcherStore(fileURL: fileURL)

        do {
            _ = try store.load()
            XCTFail("Expected an unsupported-version error")
        } catch let error as WatcherStoreError {
            XCTAssertEqual(error, .unsupportedVersion(999))
            XCTAssertTrue(FileManager.default.fileExists(atPath: fileURL.path))
        } catch {
            XCTFail("Unexpected error type: \(error)")
        }
    }

    func testMissingFileLoadsEmpty() throws {
        let root = makeTemporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }

        let store = WatcherStore(
            fileURL: root.appendingPathComponent("SightHook/watchers.json")
        )

        XCTAssertEqual(try store.load(), [])
    }

    func testLoadsWatcherFilesWithNonFractionalISO8601Dates() throws {
        let root = makeTemporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }

        let fileURL = root.appendingPathComponent("SightHook/watchers.json")
        let store = WatcherStore(fileURL: fileURL)
        let watcher = makePersistedWatcher()

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(
            WatcherStoreFile(version: WatcherStore.schemaVersion, watchers: [watcher])
        )
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try data.write(to: fileURL)

        XCTAssertEqual(try store.load(), [watcher])
    }

    func testLoadsWatcherFilesWithFractionalISO8601Dates() throws {
        let root = makeTemporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }

        let fileURL = root.appendingPathComponent("SightHook/watchers.json")
        let store = WatcherStore(fileURL: fileURL)
        let watcher = makePersistedWatcher()

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            try container.encode(formatter.string(from: date))
        }
        let data = try encoder.encode(
            WatcherStoreFile(version: WatcherStore.schemaVersion, watchers: [watcher])
        )
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try data.write(to: fileURL)

        let text = try XCTUnwrap(String(data: data, encoding: .utf8))
        XCTAssertTrue(text.contains("."), "Expected fractional-second timestamps in the fixture")

        XCTAssertEqual(try store.load(), [watcher])
    }

    func testConcurrentSavesAlwaysLeaveAValidFile() async throws {
        let root = makeTemporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }

        let store = WatcherStore(fileURL: root.appendingPathComponent("SightHook/watchers.json"))
        let watchersA = [makePersistedWatcher(name: "A")]
        let watchersB = [makePersistedWatcher(name: "B")]

        await withTaskGroup(of: Void.self) { group in
            for index in 0..<20 {
                let payload = index.isMultiple(of: 2) ? watchersA : watchersB
                group.addTask {
                    try? store.save(payload)
                }
            }
        }

        let loaded = try store.load()
        XCTAssertTrue(loaded == watchersA || loaded == watchersB)
    }

    func testPersistedAutoPausedFlagRoundTrips() throws {
        let root = makeTemporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }

        let fileURL = root.appendingPathComponent("SightHook/watchers.json")
        let store = WatcherStore(fileURL: fileURL)

        var watcher = makePersistedWatcher()
        watcher.isAutoPaused = true
        watcher.cooldown = CooldownPolicy(seconds: 0, isOneShot: true)

        try store.save([watcher])
        let loaded = try store.load()

        XCTAssertEqual(loaded, [watcher])
        XCTAssertTrue(loaded.first?.isAutoPaused ?? false)
    }

    private func makeTemporaryRoot() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("SightHookStoreTests-\(UUID().uuidString)", isDirectory: true)
    }

    private func makePersistedWatcher(name: String = "Persisted watcher") -> Watcher {
        let timestamp = Date(timeIntervalSince1970: 1_700_000_000)
        let rules = [
            TriggerRule(condition: .contains(.init(text: "READY"))),
            TriggerRule(condition: .numeric(.init(comparison: .lessThan, target: 10)))
        ]
        let actions = [
            ActionConfig(configuration: .sound(.init(name: "Glass"))),
            ActionConfig(configuration: .shell(.init(command: "echo ready", timeout: 5)))
        ]

        return Watcher(
            id: UUID(uuidString: "A5AA9606-6F29-4F9A-9F2A-A0BABB3E29B2")!,
            name: name,
            isEnabled: true,
            target: WatcherTarget(
                window: WindowTarget(
                    windowID: 100,
                    bundleIdentifier: "com.example.Terminal",
                    applicationName: "Terminal",
                    windowTitle: "Build — zsh",
                    normalizedCrop: NormalizedRect(x: 0.1, y: 0.2, width: 0.8, height: 0.6),
                    lastKnownFrame: ScreenRect(x: 100, y: 120, width: 900, height: 600)
                )
            ),
            pollingInterval: .fiveSeconds,
            ocrOptions: OCRRequestOptions(accuracy: .fast, boostsContrast: true),
            rules: rules,
            matchMode: .all,
            requiredConsecutiveMatches: 2,
            cooldown: CooldownPolicy(seconds: 30, isOneShot: true),
            actions: actions,
            createdAt: timestamp,
            updatedAt: timestamp,
            lastTriggeredAt: timestamp
        )
    }
}
