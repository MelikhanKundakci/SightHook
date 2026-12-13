import Darwin
import Foundation

/// Runs `/bin/zsh -c <command>` without blocking a Swift cooperative thread.
///
/// The child is spawned with `posix_spawn` into its own process group so a
/// timeout or Swift task cancellation can signal the whole group
/// (`kill(-pgid, …)`). That terminates the shell *and* any processes it
/// spawned, so no orphaned `sleep`/`curl` children survive. stdout/stderr are
/// drained concurrently with a hard 64 KB cap per stream, and the timeout path
/// escalates from SIGTERM to SIGKILL after a short grace period.
public struct ProcessShellExecutor: ShellExecuting {
    public static let maximumOutputBytes = 64 * 1024
    private static let defaultPath = "/usr/bin:/bin:/usr/sbin:/sbin"

    private let shellPath: String

    public init(shellPath: String = "/bin/zsh") {
        self.shellPath = shellPath
    }

    public func execute(_ request: ShellRequest) async throws -> ShellExecutionResult {
        guard !request.command.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw ShellExecutionError.emptyCommand
        }

        if let workingDirectory = request.workingDirectory {
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(
                atPath: workingDirectory,
                isDirectory: &isDirectory
            ), isDirectory.boolValue else {
                throw ShellExecutionError.invalidWorkingDirectory(workingDirectory)
            }
        }

        let startedAt = Date()
        let environment = enrichedEnvironment(merging: request.environment)

        let spawned = try Self.spawn(
            shellPath: shellPath,
            command: request.command,
            environment: environment,
            workingDirectory: request.workingDirectory
        )

        let stdoutCapture = PipeCapture(pipe: spawned.stdoutPipe, limit: Self.maximumOutputBytes)
        let stderrCapture = PipeCapture(pipe: spawned.stderrPipe, limit: Self.maximumOutputBytes)
        stdoutCapture.start()
        stderrCapture.start()

        let group = spawned.group
        group.startReaper()

        let timeout = min(max(request.timeout, 0.1), 600)
        let timeoutNanoseconds = UInt64(timeout * 1_000_000_000)

        let timeoutTask = Task {
            do {
                try await Task.sleep(nanoseconds: timeoutNanoseconds)
            } catch {
                return
            }

            guard group.markTimedOut() else {
                return
            }
            group.terminateGroup()
        }

        let exitCode = await withTaskCancellationHandler {
            await group.waitForExit()
        } onCancel: {
            group.terminateGroup()
        }
        timeoutTask.cancel()

        // Most pipes finish immediately at EOF. The watchdog guarantees this
        // never waits on a grandchild that inherited a pipe and stayed alive.
        let drainWatchdog = Task {
            do {
                try await Task.sleep(nanoseconds: 300_000_000)
            } catch {
                return
            }
            stdoutCapture.stop()
            stderrCapture.stop()
        }

        await stdoutCapture.waitForFinish()
        await stderrCapture.waitForFinish()
        drainWatchdog.cancel()
        stdoutCapture.stop()
        stderrCapture.stop()

        let stdout = stdoutCapture.snapshot()
        let stderr = stderrCapture.snapshot()

        return ShellExecutionResult(
            exitCode: exitCode,
            standardOutput: stdout.text,
            standardError: stderr.text,
            duration: Date().timeIntervalSince(startedAt),
            timedOut: group.didTimeOut,
            standardOutputTruncated: stdout.truncated,
            standardErrorTruncated: stderr.truncated
        )
    }

    // MARK: - Spawning

    private struct SpawnedProcess {
        let group: ProcessGroup
        let stdoutPipe: Pipe
        let stderrPipe: Pipe
    }

    private static func spawn(
        shellPath: String,
        command: String,
        environment: [String: String],
        workingDirectory: String?
    ) throws -> SpawnedProcess {
        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()

        var fileActions: posix_spawn_file_actions_t?
        var attributes: posix_spawnattr_t?

        guard posix_spawn_file_actions_init(&fileActions) == 0 else {
            throw ShellExecutionError.launchFailed("Could not initialize spawn file actions.")
        }
        guard posix_spawnattr_init(&attributes) == 0 else {
            posix_spawn_file_actions_destroy(&fileActions)
            throw ShellExecutionError.launchFailed("Could not initialize spawn attributes.")
        }
        defer {
            posix_spawn_file_actions_destroy(&fileActions)
            posix_spawnattr_destroy(&attributes)
        }

        let stdoutWriteDescriptor = stdoutPipe.fileHandleForWriting.fileDescriptor
        let stderrWriteDescriptor = stderrPipe.fileHandleForWriting.fileDescriptor
        let stdoutReadDescriptor = stdoutPipe.fileHandleForReading.fileDescriptor
        let stderrReadDescriptor = stderrPipe.fileHandleForReading.fileDescriptor

        posix_spawn_file_actions_addopen(&fileActions, STDIN_FILENO, "/dev/null", O_RDONLY, 0)
        posix_spawn_file_actions_adddup2(&fileActions, stdoutWriteDescriptor, STDOUT_FILENO)
        posix_spawn_file_actions_adddup2(&fileActions, stderrWriteDescriptor, STDERR_FILENO)
        posix_spawn_file_actions_addclose(&fileActions, stdoutReadDescriptor)
        posix_spawn_file_actions_addclose(&fileActions, stderrReadDescriptor)
        posix_spawn_file_actions_addclose(&fileActions, stdoutWriteDescriptor)
        posix_spawn_file_actions_addclose(&fileActions, stderrWriteDescriptor)

        if let workingDirectory {
            posix_spawn_file_actions_addchdir_np(&fileActions, workingDirectory)
        }

        // `pgroup` 0 makes the child its own group leader, so its process group
        // ID equals its PID and `kill(-pid, …)` reaches every descendant.
        posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_SETPGROUP))
        posix_spawnattr_setpgroup(&attributes, 0)

        let argumentStrings: [String] = [shellPath, "-c", command]
        var arguments: [UnsafeMutablePointer<CChar>?] = argumentStrings.map { strdup($0) }
        arguments.append(nil)

        let environmentStrings: [String] = environment.map { "\($0.key)=\($0.value)" }
        var environmentVariables: [UnsafeMutablePointer<CChar>?] = environmentStrings.map { strdup($0) }
        environmentVariables.append(nil)

        defer {
            for pointer in arguments where pointer != nil {
                free(pointer)
            }
            for pointer in environmentVariables where pointer != nil {
                free(pointer)
            }
        }

        var pid: pid_t = 0
        let spawnResult = shellPath.withCString { pathPointer in
            arguments.withUnsafeMutableBufferPointer { argumentBuffer in
                environmentVariables.withUnsafeMutableBufferPointer { environmentBuffer in
                    posix_spawn(
                        &pid,
                        pathPointer,
                        &fileActions,
                        &attributes,
                        argumentBuffer.baseAddress,
                        environmentBuffer.baseAddress
                    )
                }
            }
        }

        // The child inherited its descriptors during the spawn; closing the
        // parent write ends lets the readability handlers observe EOF reliably.
        try? stdoutPipe.fileHandleForWriting.close()
        try? stderrPipe.fileHandleForWriting.close()

        guard spawnResult == 0 else {
            try? stdoutPipe.fileHandleForReading.close()
            try? stderrPipe.fileHandleForReading.close()
            let message = String(cString: strerror(spawnResult))
            throw ShellExecutionError.launchFailed(message)
        }

        return SpawnedProcess(
            group: ProcessGroup(pid: pid),
            stdoutPipe: stdoutPipe,
            stderrPipe: stderrPipe
        )
    }

    private func enrichedEnvironment(merging overrides: [String: String]) -> [String: String] {
        var environment = ProcessInfo.processInfo.environment
        for (key, value) in overrides {
            environment[key] = value
        }

        // An explicitly empty PATH must still fall back to the standard system
        // directories rather than yielding only Homebrew prefixes.
        let rawPath = environment["PATH"] ?? ""
        let basePath = rawPath.trimmingCharacters(in: .whitespaces).isEmpty
            ? Self.defaultPath
            : rawPath

        var pathComponents: [String] = []
        var seen = Set<String>()

        let candidates = ["/opt/homebrew/bin", "/usr/local/bin"]
            + basePath.split(separator: ":").map(String.init)

        for candidate in candidates {
            let component = candidate.trimmingCharacters(in: .whitespaces)
            guard !component.isEmpty, seen.insert(component).inserted else {
                continue
            }
            pathComponents.append(component)
        }

        environment["PATH"] = pathComponents.joined(separator: ":")
        return environment
    }
}

// MARK: - Process group supervision

private final class ProcessGroup: @unchecked Sendable {
    let pid: pid_t

    private let lock = NSLock()
    private var exitCode: Int32?
    private var continuation: CheckedContinuation<Int32, Never>?
    private var timedOut = false
    private var terminationRequested = false
    private var reaperStarted = false

    init(pid: pid_t) {
        self.pid = pid
    }

    func startReaper() {
        lock.lock()
        guard !reaperStarted else {
            lock.unlock()
            return
        }
        reaperStarted = true
        lock.unlock()

        ProcessShellExecutorReaper.reap(pid: pid) { [weak self] status in
            self?.resolveExit(Self.decodeExitStatus(status))
        }
    }

    func markTimedOut() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard exitCode == nil else {
            return false
        }
        timedOut = true
        return true
    }

    var didTimeOut: Bool {
        lock.lock()
        defer { lock.unlock() }
        return timedOut
    }

    func resolveExit(_ code: Int32) {
        lock.lock()
        guard exitCode == nil else {
            lock.unlock()
            return
        }
        exitCode = code
        let waiter = continuation
        continuation = nil
        lock.unlock()
        waiter?.resume(returning: code)
    }

    /// Terminates the entire process group: SIGTERM first, then SIGKILL after a
    /// short grace period so trapped/ignoring shells cannot linger.
    func terminateGroup() {
        lock.lock()
        if terminationRequested {
            lock.unlock()
            return
        }
        terminationRequested = true
        lock.unlock()

        kill(-pid, SIGTERM)

        // Retain `self` strongly: the shell may exit immediately on SIGTERM
        // while a spawned child (which can ignore SIGTERM) survives. The group
        // must outlive `execute` so the SIGKILL escalation still reaches it.
        ProcessShellExecutorEscalation.schedule(after: 0.5) {
            kill(-self.pid, SIGKILL)

            ProcessShellExecutorEscalation.schedule(after: 1.0) {
                let stillRunning: Bool
                self.lock.lock()
                stillRunning = self.exitCode == nil
                self.lock.unlock()
                if stillRunning {
                    // 128 + SIGKILL, matching conventional shell reporting.
                    self.resolveExit(137)
                }
            }
        }
    }

    func waitForExit() async -> Int32 {
        await withCheckedContinuation { continuation in
            lock.lock()
            if let exitCode {
                lock.unlock()
                continuation.resume(returning: exitCode)
                return
            }
            self.continuation = continuation
            lock.unlock()
        }
    }

    private static func decodeExitStatus(_ status: Int32) -> Int32 {
        let signal = status & 0x7f
        if signal == 0 {
            return (status >> 8) & 0xff
        }
        if signal != 0x7f {
            return 128 + signal
        }
        return -1
    }
}

private enum ProcessShellExecutorReaper {
    static func reap(pid: pid_t, completion: @escaping @Sendable (Int32) -> Void) {
        ProcessShellExecutorReaperQueue.shared.queue.async {
            var status: Int32 = 0
            while true {
                let result = waitpid(pid, &status, 0)
                if result == -1, errno == EINTR {
                    continue
                }
                break
            }
            completion(status)
        }
    }
}

private enum ProcessShellExecutorEscalation {
    static func schedule(after seconds: Double, _ work: @escaping @Sendable () -> Void) {
        ProcessShellExecutorReaperQueue.shared.escalation.asyncAfter(
            deadline: .now() + seconds,
            execute: work
        )
    }
}

private final class ProcessShellExecutorReaperQueue: @unchecked Sendable {
    static let shared = ProcessShellExecutorReaperQueue()

    let queue = DispatchQueue(
        label: "com.sighthook.shell.reaper",
        attributes: .concurrent
    )
    let escalation = DispatchQueue(
        label: "com.sighthook.shell.escalation",
        attributes: .concurrent
    )
}

// MARK: - Pipe capture

private final class PipeCapture: @unchecked Sendable {
    private let handle: FileHandle
    private let limit: Int
    private let lock = NSLock()
    private var storage = Data()
    private var truncated = false
    private var finished = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    init(pipe: Pipe, limit: Int) {
        self.handle = pipe.fileHandleForReading
        self.limit = limit
    }

    func start() {
        handle.readabilityHandler = { [weak self] readableHandle in
            self?.receive(readableHandle)
        }
    }

    func stop() {
        lock.lock()
        handle.readabilityHandler = nil
        if !finished {
            finished = true
            handle.closeFile()
        }
        let pendingWaiters = waiters
        waiters.removeAll()
        lock.unlock()

        for waiter in pendingWaiters {
            waiter.resume()
        }
    }

    func waitForFinish() async {
        await withCheckedContinuation { continuation in
            lock.lock()
            if finished {
                lock.unlock()
                continuation.resume()
                return
            }
            waiters.append(continuation)
            lock.unlock()
        }
    }

    func snapshot() -> (text: String, truncated: Bool) {
        lock.lock()
        defer { lock.unlock() }
        return (String(decoding: storage, as: UTF8.self), truncated)
    }

    /// The entire read body runs under the lock so `stop()` can never close the
    /// handle while `availableData` is being read, and the readability handler
    /// can never append after the stream was finalized.
    private func receive(_ readableHandle: FileHandle) {
        lock.lock()
        guard !finished else {
            lock.unlock()
            return
        }

        let data = readableHandle.availableData
        if data.isEmpty {
            readableHandle.readabilityHandler = nil
            readableHandle.closeFile()
            finished = true
            let pendingWaiters = waiters
            waiters.removeAll()
            lock.unlock()

            for waiter in pendingWaiters {
                waiter.resume()
            }
            return
        }

        appendLocked(data)
        lock.unlock()
    }

    private func appendLocked(_ data: Data) {
        let remaining = max(0, limit - storage.count)
        if remaining > 0 {
            storage.append(contentsOf: data.prefix(remaining))
        }
        if data.count > remaining {
            truncated = true
        }
    }
}
