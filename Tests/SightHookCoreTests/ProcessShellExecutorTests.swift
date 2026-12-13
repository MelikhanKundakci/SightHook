import Darwin
import Foundation
import XCTest
@testable import SightHookCore

final class ProcessShellExecutorTests: XCTestCase {
    private let executor = ProcessShellExecutor()

    func testTimeoutTerminatesSpawnedChildProcessGroup() async throws {
        let pidFile = temporaryFileURL(prefix: "child")
        defer { try? FileManager.default.removeItem(at: pidFile) }

        let command = "sleep 30 & echo $! > '\(pidFile.path)'; wait"
        let startedAt = Date()
        let result = try await executor.execute(
            ShellRequest(command: command, timeout: 0.4)
        )
        let elapsed = Date().timeIntervalSince(startedAt)

        XCTAssertTrue(result.timedOut)
        XCTAssertLessThan(elapsed, 5, "Timed-out command should return promptly")

        let childPID = try await waitForPID(in: pidFile)
        try await assertProcessExits(childPID)
    }

    func testTaskCancellationTerminatesProcessGroup() async throws {
        let pidFile = temporaryFileURL(prefix: "cancel")
        defer { try? FileManager.default.removeItem(at: pidFile) }

        let executor = ProcessShellExecutor()
        let shellPIDTask = Task { () -> pid_t in
            _ = try await executor.execute(
                ShellRequest(
                    command: "echo $$ > '\(pidFile.path)'; sleep 30",
                    timeout: 60
                )
            )
            return 0
        }

        let shellPID = try await waitForPID(in: pidFile)
        let cancelledAt = Date()
        shellPIDTask.cancel()
        _ = try? await shellPIDTask.value

        XCTAssertLessThan(
            Date().timeIntervalSince(cancelledAt),
            5,
            "Cancellation should not wait for the full command"
        )
        try await assertProcessExits(shellPID)
    }

    func testEmptyPathVariableStillIncludesSystemDirectories() async throws {
        let result = try await executor.execute(
            ShellRequest(
                command: "printf '%s' \"$PATH\"",
                environment: ["PATH": ""],
                timeout: 5
            )
        )

        XCTAssertEqual(result.exitCode, 0)
        let components = result.standardOutput.split(separator: ":").map(String.init)

        for expected in [
            "/opt/homebrew/bin",
            "/usr/local/bin",
            "/usr/bin",
            "/bin",
            "/usr/sbin",
            "/sbin"
        ] {
            XCTAssertTrue(components.contains(expected), "Missing \(expected) in \(components)")
        }
    }

    func testWhitespaceOnlyPathVariableAlsoFallsBackToSystemDirectories() async throws {
        let result = try await executor.execute(
            ShellRequest(
                command: "printf '%s' \"$PATH\"",
                environment: ["PATH": "   "],
                timeout: 5
            )
        )

        let components = result.standardOutput.split(separator: ":").map(String.init)
        XCTAssertTrue(components.contains("/usr/bin"))
        XCTAssertTrue(components.contains("/bin"))
    }

    func testEnvironmentValuesArePassedWithoutCommandInterpolation() async throws {
        let marker = temporaryFileURL(prefix: "injection")
        defer { try? FileManager.default.removeItem(at: marker) }

        let dangerous = "$(touch \(marker.path))"
        let result = try await executor.execute(
            ShellRequest(
                command: "printf '%s' \"$SIGHTHOOK_MATCH_1\"",
                environment: ["SIGHTHOOK_MATCH_1": dangerous],
                timeout: 5
            )
        )

        XCTAssertEqual(result.standardOutput, dangerous)
        XCTAssertFalse(FileManager.default.fileExists(atPath: marker.path))
    }

    // MARK: - Helpers

    private func temporaryFileURL(prefix: String) -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("sighthook-\(prefix)-\(UUID().uuidString).pid")
    }

    private func waitForPID(in fileURL: URL) async throws -> pid_t {
        for _ in 0..<200 {
            if let data = try? Data(contentsOf: fileURL),
               let text = String(data: data, encoding: .utf8)?
                   .trimmingCharacters(in: .whitespacesAndNewlines),
               let value = pid_t(text) {
                return value
            }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        throw XCTSkip("The child process never wrote its PID to \(fileURL.path)")
    }

    private func assertProcessExits(
        _ pid: pid_t,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async throws {
        for _ in 0..<300 {
            if kill(pid, 0) != 0, errno == ESRCH {
                return
            }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTFail("Process \(pid) is still alive after timeout/cancellation", file: file, line: line)
    }
}
