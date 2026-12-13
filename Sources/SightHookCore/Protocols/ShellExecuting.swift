import Foundation

public struct ShellRequest: Hashable, Sendable {
    public var command: String
    public var environment: [String: String]
    public var timeout: TimeInterval
    public var workingDirectory: String?

    public init(
        command: String,
        environment: [String: String] = [:],
        timeout: TimeInterval = 15,
        workingDirectory: String? = nil
    ) {
        self.command = command
        self.environment = environment
        self.timeout = timeout
        self.workingDirectory = workingDirectory
    }
}

public struct ShellExecutionResult: Codable, Hashable, Sendable {
    public var exitCode: Int32
    public var standardOutput: String
    public var standardError: String
    public var duration: TimeInterval
    public var timedOut: Bool
    public var standardOutputTruncated: Bool
    public var standardErrorTruncated: Bool

    public init(
        exitCode: Int32,
        standardOutput: String,
        standardError: String,
        duration: TimeInterval,
        timedOut: Bool,
        standardOutputTruncated: Bool = false,
        standardErrorTruncated: Bool = false
    ) {
        self.exitCode = exitCode
        self.standardOutput = standardOutput
        self.standardError = standardError
        self.duration = duration
        self.timedOut = timedOut
        self.standardOutputTruncated = standardOutputTruncated
        self.standardErrorTruncated = standardErrorTruncated
    }
}

public enum ShellExecutionError: Error, LocalizedError, Equatable, Sendable {
    case emptyCommand
    case invalidWorkingDirectory(String)
    case launchFailed(String)

    public var errorDescription: String? {
        switch self {
        case .emptyCommand:
            return "The shell command is empty."
        case .invalidWorkingDirectory(let path):
            return "The working directory does not exist: \(path)"
        case .launchFailed(let reason):
            return "The shell command could not be launched: \(reason)"
        }
    }
}

public protocol ShellExecuting: Sendable {
    func execute(_ request: ShellRequest) async throws -> ShellExecutionResult
}
