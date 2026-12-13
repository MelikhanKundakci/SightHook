import Foundation

public enum WatcherStatus: String, Codable, CaseIterable, Sendable {
    case idle
    case watching
    case triggered
    case warning
    case paused

    public var displayName: String {
        switch self {
        case .idle:
            return "Idle"
        case .watching:
            return "Watching"
        case .triggered:
            return "Triggered"
        case .warning:
            return "Needs Attention"
        case .paused:
            return "Paused"
        }
    }
}

public enum WatcherWarning: Hashable, Sendable {
    case screenRecordingPermissionDenied
    case windowMissing
    case windowUnavailable(String)
    case displayMissing(UInt32)
    case invalidRegion
    case captureFailed(String)
    case ocrFailed(String)

    public var message: String {
        switch self {
        case .screenRecordingPermissionDenied:
            return "Screen Recording permission is required. Grant access in System Settings → Privacy & Security → Screen Recording."
        case .windowMissing:
            return "The target window is closed. SightHook will re-attach when a matching window appears."
        case .windowUnavailable(let reason):
            return reason.isEmpty
                ? "The target window is minimized, hidden, or parked in Stage Manager."
                : reason
        case .displayMissing(let displayID):
            return "The display (\(displayID)) is no longer available."
        case .invalidRegion:
            return "The selected capture region is not valid for this window or display."
        case .captureFailed(let reason):
            return "Screen capture failed: \(reason)"
        case .ocrFailed(let reason):
            return "Text recognition failed: \(reason)"
        }
    }

    public var isPermissionIssue: Bool {
        if case .screenRecordingPermissionDenied = self {
            return true
        }
        return false
    }
}

public struct WatcherRuntimeSnapshot: Equatable, Sendable {
    public var watcherID: UUID
    public var status: WatcherStatus
    public var warning: WatcherWarning?
    public var isAutoPaused: Bool
    public var isPolling: Bool
    public var lastText: String?
    public var lastOCRAt: Date?
    public var lastTriggeredAt: Date?
    public var consecutiveMatches: Int
    public var resolvedWindow: WindowDescriptor?
    public var historyCount: Int

    public init(
        watcherID: UUID,
        status: WatcherStatus,
        warning: WatcherWarning? = nil,
        isAutoPaused: Bool = false,
        isPolling: Bool = false,
        lastText: String? = nil,
        lastOCRAt: Date? = nil,
        lastTriggeredAt: Date? = nil,
        consecutiveMatches: Int = 0,
        resolvedWindow: WindowDescriptor? = nil,
        historyCount: Int = 0
    ) {
        self.watcherID = watcherID
        self.status = status
        self.warning = warning
        self.isAutoPaused = isAutoPaused
        self.isPolling = isPolling
        self.lastText = lastText
        self.lastOCRAt = lastOCRAt
        self.lastTriggeredAt = lastTriggeredAt
        self.consecutiveMatches = consecutiveMatches
        self.resolvedWindow = resolvedWindow
        self.historyCount = historyCount
    }
}

public struct WatcherPollResult: Sendable {
    public var watcherID: UUID
    public var timestamp: Date
    public var status: WatcherStatus
    public var warning: WatcherWarning?
    public var isAutoPaused: Bool
    public var didCapture: Bool
    public var didRunOCR: Bool
    public var skippedOCRDueToUnchangedPixels: Bool
    public var didTextChange: Bool
    public var text: String?
    public var previousText: String?
    public var evaluation: RuleEvaluationOutcome?
    public var triggered: Bool
    public var consecutiveMatches: Int
    public var lastTriggeredAt: Date?
    public var resolvedWindow: WindowDescriptor?
    public var latestFrame: CapturedFrame?
    public var historyEntry: OCRHistoryEntry?
    public var actionOutcomes: [ActionOutcome]
    public var event: OCREvent?
    /// Seconds since the recognized text last changed, exposed so the UI can
    /// show a live stall duration for `.inactivity` rules.
    public var unchangedDuration: TimeInterval
    public var isSnoozed: Bool
    /// Per-line OCR boxes from the latest OCR run, preserved across polls that
    /// skip OCR because the pixels did not change.
    public var ocrLines: [OCRLine]
    /// True when a matching rule was ready to fire but was muted because the
    /// watched window itself is the frontmost window.
    public var suppressedBecauseFrontmost: Bool = false

    public init(
        watcherID: UUID,
        timestamp: Date,
        status: WatcherStatus,
        warning: WatcherWarning? = nil,
        isAutoPaused: Bool = false,
        didCapture: Bool = false,
        didRunOCR: Bool = false,
        skippedOCRDueToUnchangedPixels: Bool = false,
        didTextChange: Bool = false,
        text: String? = nil,
        previousText: String? = nil,
        evaluation: RuleEvaluationOutcome? = nil,
        triggered: Bool = false,
        consecutiveMatches: Int = 0,
        lastTriggeredAt: Date? = nil,
        resolvedWindow: WindowDescriptor? = nil,
        latestFrame: CapturedFrame? = nil,
        historyEntry: OCRHistoryEntry? = nil,
        actionOutcomes: [ActionOutcome] = [],
        event: OCREvent? = nil,
        unchangedDuration: TimeInterval = 0,
        isSnoozed: Bool = false,
        ocrLines: [OCRLine] = [],
        suppressedBecauseFrontmost: Bool = false
    ) {
        self.watcherID = watcherID
        self.timestamp = timestamp
        self.status = status
        self.warning = warning
        self.isAutoPaused = isAutoPaused
        self.didCapture = didCapture
        self.didRunOCR = didRunOCR
        self.skippedOCRDueToUnchangedPixels = skippedOCRDueToUnchangedPixels
        self.didTextChange = didTextChange
        self.text = text
        self.previousText = previousText
        self.evaluation = evaluation
        self.triggered = triggered
        self.consecutiveMatches = consecutiveMatches
        self.lastTriggeredAt = lastTriggeredAt
        self.resolvedWindow = resolvedWindow
        self.latestFrame = latestFrame
        self.historyEntry = historyEntry
        self.actionOutcomes = actionOutcomes
        self.event = event
        self.unchangedDuration = unchangedDuration
        self.isSnoozed = isSnoozed
        self.ocrLines = ocrLines
        self.suppressedBecauseFrontmost = suppressedBecauseFrontmost
    }

    public var warningMessage: String? {
        warning?.message
    }

    public var matchedRuleIDs: [UUID] {
        evaluation?.matchedRuleIDs ?? []
    }
}
