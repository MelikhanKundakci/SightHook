import Foundation

public struct ShellAction: Sendable {
    public static let watcherNameKey = "SIGHTHOOK_WATCHER_NAME"
    public static let appNameKey = "SIGHTHOOK_APP_NAME"
    public static let windowTitleKey = "SIGHTHOOK_WINDOW_TITLE"
    public static let textKey = "SIGHTHOOK_TEXT"
    public static let previousTextKey = "SIGHTHOOK_PREV_TEXT"
    public static let matchKey = "SIGHTHOOK_MATCH"
    public static let timestampKey = "SIGHTHOOK_TIMESTAMP"
    /// Prefix for numbered regex capture variables: `SIGHTHOOK_MATCH_1`, …
    public static let matchGroupKeyPrefix = "SIGHTHOOK_MATCH_"

    private let executor: any ShellExecuting

    public init(executor: any ShellExecuting = ProcessShellExecutor()) {
        self.executor = executor
    }

    public func perform(
        actionID: UUID,
        configuration: ActionConfig.ShellConfiguration,
        context: ActionContext
    ) async -> ActionOutcome {
        let startedAt = Date()
        let request = ShellRequest(
            command: configuration.command,
            environment: Self.environment(for: context),
            timeout: configuration.timeout
        )

        do {
            let result = try await executor.execute(request)
            let succeeded = !result.timedOut && result.exitCode == 0
            let duration = Date().timeIntervalSince(startedAt)

            let detail: String
            if result.timedOut {
                detail = "Timed out after \(Self.format(seconds: configuration.timeout))s"
            } else if result.exitCode == 0 {
                detail = "Exit code 0"
            } else {
                detail = "Exit code \(result.exitCode)"
            }

            let errorMessage: String?
            if result.timedOut {
                errorMessage = "Command timed out after \(Self.format(seconds: configuration.timeout))s."
            } else if result.exitCode != 0, !result.standardError.isEmpty {
                errorMessage = ActionSupport.snippet(result.standardError, maxLength: 200)
            } else {
                errorMessage = nil
            }

            return ActionOutcome(
                actionID: actionID,
                kind: .shell,
                succeeded: succeeded,
                detail: detail,
                duration: duration,
                exitCode: result.exitCode,
                standardOutput: result.standardOutput,
                standardError: result.standardError,
                errorMessage: errorMessage,
                timedOut: result.timedOut,
                standardOutputTruncated: result.standardOutputTruncated,
                standardErrorTruncated: result.standardErrorTruncated
            )
        } catch {
            let message = ActionSupport.errorDescription(error)
            return ActionOutcome(
                actionID: actionID,
                kind: .shell,
                succeeded: false,
                detail: "Shell command failed",
                duration: Date().timeIntervalSince(startedAt),
                errorMessage: message
            )
        }
    }

    public static func environment(for context: ActionContext) -> [String: String] {
        var environment: [String: String] = [
            watcherNameKey: context.watcherName,
            appNameKey: context.applicationName,
            windowTitleKey: context.windowTitle,
            textKey: context.text,
            previousTextKey: context.previousText ?? "",
            matchKey: context.matchedText ?? "",
            timestampKey: ActionSupport.iso8601String(from: context.timestamp)
        ]

        for (index, group) in context.capturedGroups.enumerated() {
            environment["\(matchGroupKeyPrefix)\(index + 1)"] = group
        }

        return environment
    }

    private static func format(seconds: TimeInterval) -> String {
        if seconds.rounded() == seconds {
            return String(format: "%.0f", seconds)
        }
        return String(format: "%.1f", seconds)
    }
}
