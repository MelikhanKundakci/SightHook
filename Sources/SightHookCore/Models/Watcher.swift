import Foundation

public struct Watcher: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var isEnabled: Bool
    public var target: WatcherTarget
    public var pollingInterval: PollingInterval
    public var ocrOptions: OCRRequestOptions
    public var rules: [TriggerRule]
    public var matchMode: RuleMatchMode
    public var requiredConsecutiveMatches: Int
    public var cooldown: CooldownPolicy
    public var actions: [ActionConfig]
    public var createdAt: Date
    public var updatedAt: Date
    public var lastTriggeredAt: Date?
    /// Set when a one-shot watcher fires and pauses itself. Persisted so the
    /// paused state survives relaunches until the user explicitly resumes.
    public var isAutoPaused: Bool
    /// When set, polling is quiescent until the given instant, then resumes
    /// automatically. Persisted so a snooze survives relaunches.
    public var snoozedUntil: Date?
    /// When true, the watcher stays silent while its target window is the
    /// frontmost (active) window, since the user is already looking at it.
    public var suppressWhenFrontmost: Bool = true

    public init(
        id: UUID = UUID(),
        name: String,
        isEnabled: Bool = true,
        target: WatcherTarget,
        pollingInterval: PollingInterval = .twoSeconds,
        ocrOptions: OCRRequestOptions = OCRRequestOptions(),
        rules: [TriggerRule] = [],
        matchMode: RuleMatchMode = .any,
        requiredConsecutiveMatches: Int = 1,
        cooldown: CooldownPolicy = CooldownPolicy(),
        actions: [ActionConfig] = [],
        createdAt: Date = Date(),
        updatedAt: Date = Date(),
        lastTriggeredAt: Date? = nil,
        isAutoPaused: Bool = false,
        snoozedUntil: Date? = nil,
        suppressWhenFrontmost: Bool = true
    ) {
        self.id = id
        self.name = name
        self.isEnabled = isEnabled
        self.target = target
        self.pollingInterval = pollingInterval
        self.ocrOptions = ocrOptions
        self.rules = rules
        self.matchMode = matchMode
        self.requiredConsecutiveMatches = max(1, requiredConsecutiveMatches)
        self.cooldown = cooldown
        self.actions = actions
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.lastTriggeredAt = lastTriggeredAt
        self.isAutoPaused = isAutoPaused
        self.snoozedUntil = snoozedUntil
        self.suppressWhenFrontmost = suppressWhenFrontmost
    }
}

extension Watcher {
    /// `true` while the snooze window is still open. Once the current date
    /// reaches `snoozedUntil`, normal polling resumes automatically.
    public func isSnoozed(at date: Date = Date()) -> Bool {
        guard let snoozedUntil else {
            return false
        }
        return date < snoozedUntil
    }

    /// Copies this watcher with a fresh identity and a unique name, clearing
    /// run-state (auto-pause, last trigger, snooze). Pass the names already in
    /// use so the copy never collides with an existing watcher.
    public func duplicated(existingNames: Set<String> = [], now: Date = Date()) -> Watcher {
        var candidate = "\(name) Copy"
        if existingNames.contains(candidate) {
            var index = 2
            repeat {
                candidate = "\(name) Copy \(index)"
                index += 1
            } while existingNames.contains(candidate)
        }

        var copy = self
        copy.id = UUID()
        copy.name = candidate
        copy.isAutoPaused = false
        copy.lastTriggeredAt = nil
        copy.snoozedUntil = nil
        copy.createdAt = now
        copy.updatedAt = now
        return copy
    }
}

extension Watcher {
    private enum CodingKeys: String, CodingKey {
        case id
        case name
        case isEnabled
        case target
        case pollingInterval
        case ocrOptions
        case rules
        case matchMode
        case requiredConsecutiveMatches
        case cooldown
        case actions
        case createdAt
        case updatedAt
        case lastTriggeredAt
        case isAutoPaused
        case snoozedUntil
        case suppressWhenFrontmost
    }

    /// Decodes defensively so watcher files written by earlier versions (which
    /// lack `isAutoPaused` and may omit optional fields) keep loading.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let createdAt = try container.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        self.init(
            id: try container.decode(UUID.self, forKey: .id),
            name: try container.decode(String.self, forKey: .name),
            isEnabled: try container.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? true,
            target: try container.decode(WatcherTarget.self, forKey: .target),
            pollingInterval: try container.decodeIfPresent(PollingInterval.self, forKey: .pollingInterval) ?? .twoSeconds,
            ocrOptions: try container.decodeIfPresent(OCRRequestOptions.self, forKey: .ocrOptions) ?? OCRRequestOptions(),
            rules: try container.decodeIfPresent([TriggerRule].self, forKey: .rules) ?? [],
            matchMode: try container.decodeIfPresent(RuleMatchMode.self, forKey: .matchMode) ?? .any,
            requiredConsecutiveMatches: try container.decodeIfPresent(Int.self, forKey: .requiredConsecutiveMatches) ?? 1,
            cooldown: try container.decodeIfPresent(CooldownPolicy.self, forKey: .cooldown) ?? CooldownPolicy(),
            actions: try container.decodeIfPresent([ActionConfig].self, forKey: .actions) ?? [],
            createdAt: createdAt,
            updatedAt: try container.decodeIfPresent(Date.self, forKey: .updatedAt) ?? createdAt,
            lastTriggeredAt: try container.decodeIfPresent(Date.self, forKey: .lastTriggeredAt),
            isAutoPaused: try container.decodeIfPresent(Bool.self, forKey: .isAutoPaused) ?? false,
            snoozedUntil: try container.decodeIfPresent(Date.self, forKey: .snoozedUntil),
            suppressWhenFrontmost: try container.decodeIfPresent(
                Bool.self,
                forKey: .suppressWhenFrontmost
            ) ?? true
        )
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(name, forKey: .name)
        try container.encode(isEnabled, forKey: .isEnabled)
        try container.encode(target, forKey: .target)
        try container.encode(pollingInterval, forKey: .pollingInterval)
        try container.encode(ocrOptions, forKey: .ocrOptions)
        try container.encode(rules, forKey: .rules)
        try container.encode(matchMode, forKey: .matchMode)
        try container.encode(requiredConsecutiveMatches, forKey: .requiredConsecutiveMatches)
        try container.encode(cooldown, forKey: .cooldown)
        try container.encode(actions, forKey: .actions)
        try container.encode(createdAt, forKey: .createdAt)
        try container.encode(updatedAt, forKey: .updatedAt)
        if let lastTriggeredAt {
            try container.encode(lastTriggeredAt, forKey: .lastTriggeredAt)
        } else {
            try container.encodeNil(forKey: .lastTriggeredAt)
        }
        try container.encode(isAutoPaused, forKey: .isAutoPaused)
        if let snoozedUntil {
            try container.encode(snoozedUntil, forKey: .snoozedUntil)
        } else {
            try container.encodeNil(forKey: .snoozedUntil)
        }
        try container.encode(suppressWhenFrontmost, forKey: .suppressWhenFrontmost)
    }
}

public enum RuleMatchMode: String, Codable, CaseIterable, Sendable {
    case any
    case all

    public var displayName: String {
        switch self {
        case .any:
            return "Any condition"
        case .all:
            return "All conditions"
        }
    }
}

public enum PollingInterval: Double, Codable, CaseIterable, Identifiable, Sendable {
    case oneSecond = 1
    case twoSeconds = 2
    case fiveSeconds = 5
    case tenSeconds = 10
    case thirtySeconds = 30
    case sixtySeconds = 60

    public var id: Double {
        rawValue
    }

    public var seconds: TimeInterval {
        rawValue
    }

    public var displayName: String {
        "\(Int(rawValue))s"
    }
}

public struct CooldownPolicy: Codable, Hashable, Sendable {
    public var seconds: TimeInterval
    public var isOneShot: Bool

    public init(seconds: TimeInterval = 60, isOneShot: Bool = false) {
        self.seconds = seconds
        self.isOneShot = isOneShot
    }
}
