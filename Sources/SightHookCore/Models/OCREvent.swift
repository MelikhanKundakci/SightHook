import Foundation

public struct ActionOutcome: Codable, Hashable, Sendable {
    public var actionID: UUID
    public var kind: ActionConfig.Kind
    public var succeeded: Bool
    public var detail: String
    public var duration: TimeInterval?
    public var exitCode: Int32?
    public var standardOutput: String?
    public var standardError: String?
    public var httpStatusCode: Int?
    public var responseBody: String?
    public var errorMessage: String?
    public var timedOut: Bool?
    public var standardOutputTruncated: Bool?
    public var standardErrorTruncated: Bool?

    public init(
        actionID: UUID,
        kind: ActionConfig.Kind,
        succeeded: Bool,
        detail: String,
        duration: TimeInterval? = nil,
        exitCode: Int32? = nil,
        standardOutput: String? = nil,
        standardError: String? = nil,
        httpStatusCode: Int? = nil,
        responseBody: String? = nil,
        errorMessage: String? = nil,
        timedOut: Bool? = nil,
        standardOutputTruncated: Bool? = nil,
        standardErrorTruncated: Bool? = nil
    ) {
        self.actionID = actionID
        self.kind = kind
        self.succeeded = succeeded
        self.detail = detail
        self.duration = duration
        self.exitCode = exitCode
        self.standardOutput = standardOutput
        self.standardError = standardError
        self.httpStatusCode = httpStatusCode
        self.responseBody = responseBody
        self.errorMessage = errorMessage
        self.timedOut = timedOut
        self.standardOutputTruncated = standardOutputTruncated
        self.standardErrorTruncated = standardErrorTruncated
    }
}

/// A recorded OCR observation. The coordinator keeps the latest entries per
/// watcher for the inspector's history and trigger log.
public struct OCREvent: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var watcherID: UUID
    public var timestamp: Date
    public var text: String
    public var previousText: String?
    public var isTriggered: Bool
    public var matchedRuleIDs: [UUID]
    public var match: String?
    public var snippet: String?
    public var actionOutcomes: [ActionOutcome]

    public init(
        id: UUID = UUID(),
        watcherID: UUID,
        timestamp: Date = Date(),
        text: String,
        previousText: String? = nil,
        isTriggered: Bool = false,
        matchedRuleIDs: [UUID] = [],
        match: String? = nil,
        snippet: String? = nil,
        actionOutcomes: [ActionOutcome] = []
    ) {
        self.id = id
        self.watcherID = watcherID
        self.timestamp = timestamp
        self.text = text
        self.previousText = previousText
        self.isTriggered = isTriggered
        self.matchedRuleIDs = matchedRuleIDs
        self.match = match
        self.snippet = snippet
        self.actionOutcomes = actionOutcomes
    }
}

/// The result of a trigger, including manual dry-runs from the inspector.
public struct TriggerEvent: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var watcherID: UUID
    public var timestamp: Date
    public var text: String
    public var previousText: String?
    public var matchedText: String?
    public var capturedGroups: [String]
    public var actionOutcomes: [ActionOutcome]
    /// `true` for a "Test Actions" dry-run that must not affect cooldown,
    /// one-shot, consecutive-match, or history state.
    public var isTestRun: Bool

    public init(
        id: UUID = UUID(),
        watcherID: UUID,
        timestamp: Date = Date(),
        text: String,
        previousText: String? = nil,
        matchedText: String? = nil,
        capturedGroups: [String] = [],
        isTestRun: Bool = false,
        actionOutcomes: [ActionOutcome] = []
    ) {
        self.id = id
        self.watcherID = watcherID
        self.timestamp = timestamp
        self.text = text
        self.previousText = previousText
        self.matchedText = matchedText
        self.capturedGroups = capturedGroups
        self.isTestRun = isTestRun
        self.actionOutcomes = actionOutcomes
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case watcherID
        case timestamp
        case text
        case previousText
        case matchedText
        case capturedGroups
        case actionOutcomes
        case isTestRun
    }

    /// Decodes legacy payloads (which predate `isTestRun`) with a safe default.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        self.watcherID = try container.decode(UUID.self, forKey: .watcherID)
        self.timestamp = try container.decode(Date.self, forKey: .timestamp)
        self.text = try container.decode(String.self, forKey: .text)
        self.previousText = try container.decodeIfPresent(String.self, forKey: .previousText)
        self.matchedText = try container.decodeIfPresent(String.self, forKey: .matchedText)
        self.capturedGroups = try container.decodeIfPresent(
            [String].self,
            forKey: .capturedGroups
        ) ?? []
        self.actionOutcomes = try container.decodeIfPresent(
            [ActionOutcome].self,
            forKey: .actionOutcomes
        ) ?? []
        self.isTestRun = try container.decodeIfPresent(Bool.self, forKey: .isTestRun) ?? false
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(watcherID, forKey: .watcherID)
        try container.encode(timestamp, forKey: .timestamp)
        try container.encode(text, forKey: .text)
        try container.encodeIfPresent(previousText, forKey: .previousText)
        try container.encodeIfPresent(matchedText, forKey: .matchedText)
        try container.encode(capturedGroups, forKey: .capturedGroups)
        try container.encode(actionOutcomes, forKey: .actionOutcomes)
        try container.encode(isTestRun, forKey: .isTestRun)
    }
}
