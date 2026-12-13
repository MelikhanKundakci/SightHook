import Foundation

public struct ActionContext: Hashable, Sendable {
    public var watcherID: UUID
    public var watcherName: String
    public var applicationName: String
    public var windowTitle: String
    public var text: String
    public var previousText: String?
    public var matchedText: String?
    public var capturedGroups: [String]
    public var timestamp: Date
    public var targetBundleIdentifier: String?
    public var targetProcessIdentifier: pid_t?

    public init(
        watcherID: UUID,
        watcherName: String,
        applicationName: String,
        windowTitle: String,
        text: String,
        previousText: String? = nil,
        matchedText: String? = nil,
        capturedGroups: [String] = [],
        timestamp: Date = Date(),
        targetBundleIdentifier: String? = nil,
        targetProcessIdentifier: pid_t? = nil
    ) {
        self.watcherID = watcherID
        self.watcherName = watcherName
        self.applicationName = applicationName
        self.windowTitle = windowTitle
        self.text = text
        self.previousText = previousText
        self.matchedText = matchedText
        self.capturedGroups = capturedGroups
        self.timestamp = timestamp
        self.targetBundleIdentifier = targetBundleIdentifier
        self.targetProcessIdentifier = targetProcessIdentifier
    }
}

public protocol ActionDispatching: Sendable {
    func dispatch(actions: [ActionConfig], context: ActionContext) async -> [ActionOutcome]
}

enum ActionSupport {
    static func iso8601String(from date: Date) -> String {
        ISO8601DateFormatter().string(from: date)
    }

    static func errorDescription(_ error: Error) -> String {
        if let localizedError = error as? LocalizedError,
           let description = localizedError.errorDescription {
            return description
        }
        return error.localizedDescription
    }

    static func snippet(_ text: String, maxLength: Int = 220) -> String {
        TextNormalizer.snippet(from: text, maxLength: maxLength)
    }
}
