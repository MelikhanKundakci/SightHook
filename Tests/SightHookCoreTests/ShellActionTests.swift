import Foundation
import XCTest
@testable import SightHookCore

final class ShellActionTests: XCTestCase {
    private let executor = ProcessShellExecutor()

    func testShellActionPassesAllSevenEnvironmentVariables() async throws {
        let context = makeTestActionContext(
            watcherName: "Build watcher",
            applicationName: "Terminal",
            windowTitle: "build — zsh",
            text: "BUILD SUCCEEDED",
            previousText: "Building",
            matchedText: "SUCCEEDED"
        )
        let command = """
        printf '%s\\n' "$SIGHTHOOK_WATCHER_NAME" "$SIGHTHOOK_APP_NAME" "$SIGHTHOOK_WINDOW_TITLE" "$SIGHTHOOK_TEXT" "$SIGHTHOOK_PREV_TEXT" "$SIGHTHOOK_MATCH" "$SIGHTHOOK_TIMESTAMP"
        """

        let outcome = await ShellAction(executor: executor).perform(
            actionID: UUID(),
            configuration: .init(command: command, timeout: 5),
            context: context
        )

        XCTAssertTrue(outcome.succeeded)
        XCTAssertEqual(outcome.exitCode, 0)

        let output = try XCTUnwrap(outcome.standardOutput)
        let lines = output.split(separator: "\n").map(String.init)
        XCTAssertEqual(lines.count, 7)
        XCTAssertEqual(lines[0], "Build watcher")
        XCTAssertEqual(lines[1], "Terminal")
        XCTAssertEqual(lines[2], "build — zsh")
        XCTAssertEqual(lines[3], "BUILD SUCCEEDED")
        XCTAssertEqual(lines[4], "Building")
        XCTAssertEqual(lines[5], "SUCCEEDED")

        let formatter = ISO8601DateFormatter()
        let timestamp = try XCTUnwrap(formatter.date(from: lines[6]))
        XCTAssertEqual(timestamp, Date(timeIntervalSince1970: 1_700_000_000))
    }

    func testShellActionNeverInterpolatesOCRTextIntoCommand() async throws {
        let markerDirectory = FileManager.default.temporaryDirectory
        let firstMarker = markerDirectory.appendingPathComponent("sighthook-injection-\(UUID().uuidString)").path
        let secondMarker = markerDirectory.appendingPathComponent("sighthook-injection-\(UUID().uuidString)").path

        let adversarialText = """
        $(touch \(firstMarker))
        `touch \(secondMarker)`
        "double quotes" 'single quotes' ; echo injected
        """

        let context = makeTestActionContext(
            text: adversarialText,
            previousText: "`touch \(secondMarker)`",
            matchedText: "$(touch \(firstMarker))"
        )

        let outcome = await ShellAction(executor: executor).perform(
            actionID: UUID(),
            configuration: .init(command: "printf '%s' \"$SIGHTHOOK_TEXT\"", timeout: 5),
            context: context
        )

        XCTAssertTrue(outcome.succeeded)
        XCTAssertEqual(outcome.standardOutput, adversarialText)
        XCTAssertFalse(FileManager.default.fileExists(atPath: firstMarker))
        XCTAssertFalse(FileManager.default.fileExists(atPath: secondMarker))
    }

    func testShellActionCapturesStdoutStderrAndNonZeroExit() async throws {
        let outcome = await ShellAction(executor: executor).perform(
            actionID: UUID(),
            configuration: .init(
                command: "printf 'hello-out'; printf 'hello-err' >&2; exit 3",
                timeout: 5
            ),
            context: makeTestActionContext()
        )

        XCTAssertFalse(outcome.succeeded)
        XCTAssertEqual(outcome.exitCode, 3)
        XCTAssertEqual(outcome.standardOutput, "hello-out")
        XCTAssertEqual(outcome.standardError, "hello-err")
        XCTAssertTrue(outcome.errorMessage?.contains("hello-err") ?? false)
    }

    func testExecutorEnrichesAndDeduplicatesPath() async throws {
        let request = ShellRequest(
            command: "printf '%s' \"$PATH\"",
            environment: ["PATH": "/usr/bin:/opt/homebrew/bin:/usr/bin:/usr/local/bin"],
            timeout: 5
        )

        let result = try await executor.execute(request)
        let components = result.standardOutput.split(separator: ":").map(String.init)

        XCTAssertEqual(components.filter { $0 == "/opt/homebrew/bin" }.count, 1)
        XCTAssertEqual(components.filter { $0 == "/usr/local/bin" }.count, 1)
        XCTAssertEqual(components.filter { $0 == "/usr/bin" }.count, 1)
        XCTAssertTrue(components.contains("/opt/homebrew/bin"))
        XCTAssertTrue(components.contains("/usr/local/bin"))
        XCTAssertTrue(components.contains("/usr/bin"))
    }

    func testShellActionRunsRealZshWithEnrichedHomebrewPath() async throws {
        let outcome = await ShellAction(executor: executor).perform(
            actionID: UUID(),
            configuration: .init(command: "printf '%s' \"$PATH\"", timeout: 5),
            context: makeTestActionContext()
        )

        XCTAssertTrue(outcome.succeeded)
        let path = try XCTUnwrap(outcome.standardOutput)
        let components = path.split(separator: ":").map(String.init)
        XCTAssertTrue(components.contains("/opt/homebrew/bin"))
        XCTAssertTrue(components.contains("/usr/local/bin"))
        XCTAssertEqual(components.filter { $0 == "/opt/homebrew/bin" }.count, 1)
        XCTAssertEqual(components.filter { $0 == "/usr/local/bin" }.count, 1)
    }

    func testTimeoutTerminatesUnresponsiveProcessAndMarksResult() async {
        let outcome = await ShellAction(executor: executor).perform(
            actionID: UUID(),
            configuration: .init(
                command: "trap '' TERM; sleep 5",
                timeout: 0.3
            ),
            context: makeTestActionContext()
        )

        XCTAssertFalse(outcome.succeeded)
        XCTAssertEqual(outcome.timedOut, true)
        XCTAssertTrue(outcome.detail.localizedCaseInsensitiveContains("timed out"))
        XCTAssertTrue(outcome.errorMessage?.localizedCaseInsensitiveContains("timed out") ?? false)
        XCTAssertLessThan(outcome.duration ?? .infinity, 4)
    }

    func testOutputIsCappedAtSixtyFourKilobytesPerStream() async throws {
        let command = "head -c 100000 /dev/zero | tr '\\0' 'a'"
        let result = try await executor.execute(
            ShellRequest(command: command, timeout: 10)
        )

        XCTAssertTrue(result.standardOutputTruncated)
        XCTAssertEqual(result.standardOutput.utf8.count, ProcessShellExecutor.maximumOutputBytes)
        XCTAssertEqual(result.exitCode, 0)
    }

    func testEmptyCommandIsRejected() async {
        let outcome = await ShellAction(executor: executor).perform(
            actionID: UUID(),
            configuration: .init(command: "   ", timeout: 5),
            context: makeTestActionContext()
        )

        XCTAssertFalse(outcome.succeeded)
        XCTAssertTrue(outcome.errorMessage?.contains("empty") ?? false)
    }
}
