import Foundation

/// A single condition evaluated against the latest OCR text.
public struct TriggerRule: Identifiable, Hashable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Sendable {
        case textChange = "text_change"
        case contains
        case notContains = "not_contains"
        case regex
        case numeric
        case inactivity

        public var displayName: String {
            switch self {
            case .textChange:
                return "Text Changed"
            case .contains:
                return "Contains Text"
            case .notContains:
                return "Does Not Contain"
            case .regex:
                return "Regex Match"
            case .numeric:
                return "Numeric Threshold"
            case .inactivity:
                return "Unchanged For"
            }
        }
    }

    public struct TextChangeCondition: Codable, Hashable, Sendable {
        public var ignoresWhitespace: Bool
        /// The minimum fraction of characters that must change, from `0` to `1`.
        public var minimumChangeRatio: Double

        public init(ignoresWhitespace: Bool = true, minimumChangeRatio: Double = 0) {
            self.ignoresWhitespace = ignoresWhitespace
            self.minimumChangeRatio = minimumChangeRatio
        }
    }

    public struct ContainsCondition: Codable, Hashable, Sendable {
        public var text: String
        public var isCaseSensitive: Bool
        public var ignoresWhitespace: Bool

        public init(text: String, isCaseSensitive: Bool = false, ignoresWhitespace: Bool = true) {
            self.text = text
            self.isCaseSensitive = isCaseSensitive
            self.ignoresWhitespace = ignoresWhitespace
        }
    }

    public struct RegexCondition: Codable, Hashable, Sendable {
        public var pattern: String
        public var isCaseSensitive: Bool
        public var ignoresWhitespace: Bool

        public init(pattern: String, isCaseSensitive: Bool = false, ignoresWhitespace: Bool = false) {
            self.pattern = pattern
            self.isCaseSensitive = isCaseSensitive
            self.ignoresWhitespace = ignoresWhitespace
        }
    }

    public struct NumericCondition: Codable, Hashable, Sendable {
        public var comparison: NumericComparison
        public var target: Double
        /// When present, the first capture group (or the whole match if the
        /// pattern has no group) is parsed instead of the first number in the text.
        public var numberPattern: String?

        public init(
            comparison: NumericComparison,
            target: Double,
            numberPattern: String? = nil
        ) {
            self.comparison = comparison
            self.target = target
            self.numberPattern = numberPattern
        }
    }

    public enum Condition: Hashable, Sendable {
        case textChange(TextChangeCondition)
        case contains(ContainsCondition)
        case notContains(ContainsCondition)
        case regex(RegexCondition)
        case numeric(NumericCondition)
        /// Fires when the recognized text has not changed for at least `seconds`.
        /// `seconds` is clamped to `>= 1` when constructed and when evaluated.
        case inactivity(seconds: Double, ignoresWhitespace: Bool = true)

        public var kind: Kind {
            switch self {
            case .textChange:
                return .textChange
            case .contains:
                return .contains
            case .notContains:
                return .notContains
            case .regex:
                return .regex
            case .numeric:
                return .numeric
            case .inactivity:
                return .inactivity
            }
        }

        fileprivate func clamped() -> Condition {
            switch self {
            case .inactivity(let seconds, let ignoresWhitespace):
                return .inactivity(
                    seconds: max(1, seconds),
                    ignoresWhitespace: ignoresWhitespace
                )
            case .textChange, .contains, .notContains, .regex, .numeric:
                return self
            }
        }
    }

    public var id: UUID
    public var isEnabled: Bool
    public var condition: Condition

    public init(id: UUID = UUID(), isEnabled: Bool = true, condition: Condition) {
        self.id = id
        self.isEnabled = isEnabled
        self.condition = condition.clamped()
    }

    public var kind: Kind {
        condition.kind
    }
}

public enum NumericComparison: String, Codable, CaseIterable, Sendable {
    case greaterThan = "greater_than"
    case greaterThanOrEqual = "greater_than_or_equal"
    case lessThan = "less_than"
    case lessThanOrEqual = "less_than_or_equal"
    case equal
    case notEqual = "not_equal"

    public var symbol: String {
        switch self {
        case .greaterThan:
            return ">"
        case .greaterThanOrEqual:
            return ">="
        case .lessThan:
            return "<"
        case .lessThanOrEqual:
            return "<="
        case .equal:
            return "=="
        case .notEqual:
            return "!="
        }
    }

    public var displayName: String {
        switch self {
        case .greaterThan:
            return "Greater than"
        case .greaterThanOrEqual:
            return "Greater than or equal"
        case .lessThan:
            return "Less than"
        case .lessThanOrEqual:
            return "Less than or equal"
        case .equal:
            return "Equal to"
        case .notEqual:
            return "Not equal to"
        }
    }

    public func evaluate(_ value: Double, against target: Double) -> Bool {
        let epsilon = max(1e-9, abs(target) * 1e-9)
        switch self {
        case .greaterThan:
            return value > target + epsilon
        case .greaterThanOrEqual:
            return value >= target - epsilon
        case .lessThan:
            return value < target - epsilon
        case .lessThanOrEqual:
            return value <= target + epsilon
        case .equal:
            return abs(value - target) <= epsilon
        case .notEqual:
            return abs(value - target) > epsilon
        }
    }
}

extension TriggerRule: Codable {
    private enum BasicCodingKeys: String, CodingKey {
        case id
        case isEnabled
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: BasicCodingKeys.self)
        self.id = try container.decode(UUID.self, forKey: .id)
        self.isEnabled = try container.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? true
        self.condition = try Condition(from: decoder)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: BasicCodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(isEnabled, forKey: .isEnabled)
        try condition.encode(to: encoder)
    }
}

extension TriggerRule.Condition: Codable {
    private enum CodingKeys: String, CodingKey {
        case type
        case textChange = "text_change"
        case contains
        case notContains = "not_contains"
        case regex
        case numeric
        case inactivity
    }

    private enum TypeKey: String, Codable {
        case textChange = "text_change"
        case contains
        case notContains = "not_contains"
        case regex
        case numeric
        case inactivity
    }

    private struct InactivityPayload: Codable {
        var seconds: Double
        var ignoresWhitespace: Bool
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        switch try container.decode(TypeKey.self, forKey: .type) {
        case .textChange:
            self = .textChange(try container.decode(TriggerRule.TextChangeCondition.self, forKey: .textChange))
        case .contains:
            self = .contains(try container.decode(TriggerRule.ContainsCondition.self, forKey: .contains))
        case .notContains:
            self = .notContains(try container.decode(TriggerRule.ContainsCondition.self, forKey: .notContains))
        case .regex:
            self = .regex(try container.decode(TriggerRule.RegexCondition.self, forKey: .regex))
        case .numeric:
            self = .numeric(try container.decode(TriggerRule.NumericCondition.self, forKey: .numeric))
        case .inactivity:
            let payload = try container.decode(InactivityPayload.self, forKey: .inactivity)
            self = .inactivity(
                seconds: max(1, payload.seconds),
                ignoresWhitespace: payload.ignoresWhitespace
            )
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .textChange(let condition):
            try container.encode(TypeKey.textChange, forKey: .type)
            try container.encode(condition, forKey: .textChange)
        case .contains(let condition):
            try container.encode(TypeKey.contains, forKey: .type)
            try container.encode(condition, forKey: .contains)
        case .notContains(let condition):
            try container.encode(TypeKey.notContains, forKey: .type)
            try container.encode(condition, forKey: .notContains)
        case .regex(let condition):
            try container.encode(TypeKey.regex, forKey: .type)
            try container.encode(condition, forKey: .regex)
        case .numeric(let condition):
            try container.encode(TypeKey.numeric, forKey: .type)
            try container.encode(condition, forKey: .numeric)
        case .inactivity(let seconds, let ignoresWhitespace):
            try container.encode(TypeKey.inactivity, forKey: .type)
            try container.encode(
                InactivityPayload(
                    seconds: seconds,
                    ignoresWhitespace: ignoresWhitespace
                ),
                forKey: .inactivity
            )
        }
    }
}
