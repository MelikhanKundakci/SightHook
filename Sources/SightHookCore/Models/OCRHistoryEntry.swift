import Foundation

public struct TextDiffSummary: Codable, Hashable, Sendable {
    public var addedLines: [String]
    public var removedLines: [String]
    public var addedWords: [String]
    public var removedWords: [String]

    public init(
        addedLines: [String] = [],
        removedLines: [String] = [],
        addedWords: [String] = [],
        removedWords: [String] = []
    ) {
        self.addedLines = addedLines
        self.removedLines = removedLines
        self.addedWords = addedWords
        self.removedWords = removedWords
    }

    public var hasChanges: Bool {
        !addedLines.isEmpty
            || !removedLines.isEmpty
            || !addedWords.isEmpty
            || !removedWords.isEmpty
    }
}

/// One entry in a watcher's rolling OCR change history.
public struct OCRHistoryEntry: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var watcherID: UUID
    public var timestamp: Date
    public var text: String
    public var previousText: String?
    public var diff: TextDiffSummary
    public var confidence: Float
    public var isTriggered: Bool
    public var matchedRuleIDs: [UUID]
    public var match: String?
    public var snippet: String?

    public init(
        id: UUID = UUID(),
        watcherID: UUID,
        timestamp: Date = Date(),
        text: String,
        previousText: String? = nil,
        diff: TextDiffSummary = TextDiffSummary(),
        confidence: Float = 0,
        isTriggered: Bool = false,
        matchedRuleIDs: [UUID] = [],
        match: String? = nil,
        snippet: String? = nil
    ) {
        self.id = id
        self.watcherID = watcherID
        self.timestamp = timestamp
        self.text = text
        self.previousText = previousText
        self.diff = diff
        self.confidence = confidence
        self.isTriggered = isTriggered
        self.matchedRuleIDs = matchedRuleIDs
        self.match = match
        self.snippet = snippet
    }
}
