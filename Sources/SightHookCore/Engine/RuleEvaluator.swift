import Foundation

public struct RuleEvaluation: Identifiable, Equatable, Sendable {
    public var id: UUID {
        ruleID
    }

    public var ruleID: UUID
    public var conditionKind: TriggerRule.Kind
    public var isMatch: Bool
    public var matchedText: String?
    public var snippet: String?
    public var capturedGroups: [String]
    public var numericValue: Double?
    public var failureReason: String?

    public init(
        ruleID: UUID,
        conditionKind: TriggerRule.Kind,
        isMatch: Bool,
        matchedText: String? = nil,
        snippet: String? = nil,
        capturedGroups: [String] = [],
        numericValue: Double? = nil,
        failureReason: String? = nil
    ) {
        self.ruleID = ruleID
        self.conditionKind = conditionKind
        self.isMatch = isMatch
        self.matchedText = matchedText
        self.snippet = snippet
        self.capturedGroups = capturedGroups
        self.numericValue = numericValue
        self.failureReason = failureReason
    }
}

public struct RuleEvaluationOutcome: Equatable, Sendable {
    public var isMatch: Bool
    public var evaluations: [RuleEvaluation]
    /// Capture groups from the matching rule's regex evaluation, propagated to
    /// actions so they can expose `$1`, `$2`, … as `SIGHTHOOK_MATCH_n`.
    public let capturedGroups: [String]

    public init(
        isMatch: Bool,
        evaluations: [RuleEvaluation],
        capturedGroups: [String] = []
    ) {
        self.isMatch = isMatch
        self.evaluations = evaluations
        self.capturedGroups = capturedGroups
    }

    public var primaryMatch: RuleEvaluation? {
        evaluations.first(where: \.isMatch)
    }

    public var matchedRuleIDs: [UUID] {
        evaluations.filter(\.isMatch).map(\.ruleID)
    }

    public var snippet: String? {
        primaryMatch?.snippet
    }

    public var matchedText: String? {
        primaryMatch?.matchedText
    }
}

public struct RuleEvaluator: Sendable {
    public init() {}

    public func evaluate(
        rules: [TriggerRule],
        matchMode: RuleMatchMode,
        currentText: String,
        previousText: String?,
        unchangedDuration: TimeInterval = 0,
        hasBaselineText: Bool = true
    ) -> RuleEvaluationOutcome {
        let enabledRules = rules.filter(\.isEnabled)
        guard !enabledRules.isEmpty else {
            return RuleEvaluationOutcome(isMatch: false, evaluations: [])
        }

        let evaluations = enabledRules.map {
            evaluate(
                rule: $0,
                currentText: currentText,
                previousText: previousText,
                unchangedDuration: unchangedDuration,
                hasBaselineText: hasBaselineText
            )
        }

        let isMatch: Bool
        switch matchMode {
        case .any:
            isMatch = evaluations.contains(where: \.isMatch)
        case .all:
            isMatch = evaluations.allSatisfy(\.isMatch)
        }

        let capturedGroups = evaluations.first(where: \.isMatch)?.capturedGroups ?? []
        return RuleEvaluationOutcome(
            isMatch: isMatch,
            evaluations: evaluations,
            capturedGroups: capturedGroups
        )
    }

    public func evaluate(
        rule: TriggerRule,
        currentText: String,
        previousText: String?,
        unchangedDuration: TimeInterval = 0,
        hasBaselineText: Bool = true
    ) -> RuleEvaluation {
        switch rule.condition {
        case .textChange(let condition):
            return evaluateTextChange(rule: rule, condition: condition, currentText: currentText, previousText: previousText)
        case .contains(let condition):
            return evaluateContains(rule: rule, condition: condition, text: currentText)
        case .notContains(let condition):
            return evaluateNotContains(rule: rule, condition: condition, text: currentText)
        case .regex(let condition):
            return evaluateRegex(rule: rule, condition: condition, text: currentText)
        case .numeric(let condition):
            return evaluateNumeric(rule: rule, condition: condition, text: currentText)
        case .inactivity(let seconds, _):
            return evaluateInactivity(
                rule: rule,
                seconds: seconds,
                unchangedDuration: unchangedDuration,
                hasBaselineText: hasBaselineText
            )
        }
    }

    private func evaluateTextChange(
        rule: TriggerRule,
        condition: TriggerRule.TextChangeCondition,
        currentText: String,
        previousText: String?
    ) -> RuleEvaluation {
        let current = TextNormalizer.normalized(currentText, ignoringWhitespace: condition.ignoresWhitespace)
        guard let previousText else {
            return failure(rule, reason: "Waiting for a previous sample")
        }

        let previous = TextNormalizer.normalized(previousText, ignoringWhitespace: condition.ignoresWhitespace)
        guard current != previous else {
            return failure(rule, reason: "Text has not changed")
        }

        let changeRatio = TextNormalizer.changeRatio(previous, current)
        let threshold = min(max(condition.minimumChangeRatio, 0), 1)
        guard changeRatio >= threshold else {
            return failure(
                rule,
                reason: "Change ratio \(Self.format(changeRatio)) is below \(Self.format(threshold))"
            )
        }

        return RuleEvaluation(
            ruleID: rule.id,
            conditionKind: rule.kind,
            isMatch: true,
            snippet: TextNormalizer.snippet(from: current)
        )
    }

    private func evaluateContains(
        rule: TriggerRule,
        condition: TriggerRule.ContainsCondition,
        text: String
    ) -> RuleEvaluation {
        let needle = TextNormalizer.normalized(condition.text, ignoringWhitespace: condition.ignoresWhitespace)
        guard !needle.isEmpty else {
            return failure(rule, reason: "Condition text is empty")
        }

        let haystack = TextNormalizer.normalized(text, ignoringWhitespace: condition.ignoresWhitespace)
        let range = (haystack as NSString).range(
            of: needle,
            options: condition.isCaseSensitive ? [] : [.caseInsensitive]
        )

        guard range.location != NSNotFound else {
            return failure(rule, reason: "Text does not contain “\(TextNormalizer.snippet(from: needle, maxLength: 60))”")
        }

        let matchedText = (haystack as NSString).substring(with: range)
        return RuleEvaluation(
            ruleID: rule.id,
            conditionKind: rule.kind,
            isMatch: true,
            matchedText: matchedText,
            snippet: TextNormalizer.snippet(from: haystack, around: range)
        )
    }

    private func evaluateNotContains(
        rule: TriggerRule,
        condition: TriggerRule.ContainsCondition,
        text: String
    ) -> RuleEvaluation {
        let needle = TextNormalizer.normalized(condition.text, ignoringWhitespace: condition.ignoresWhitespace)
        guard !needle.isEmpty else {
            return failure(rule, reason: "Condition text is empty")
        }

        let haystack = TextNormalizer.normalized(text, ignoringWhitespace: condition.ignoresWhitespace)
        let range = (haystack as NSString).range(
            of: needle,
            options: condition.isCaseSensitive ? [] : [.caseInsensitive]
        )

        if range.location != NSNotFound {
            return RuleEvaluation(
                ruleID: rule.id,
                conditionKind: rule.kind,
                isMatch: false,
                snippet: TextNormalizer.snippet(from: haystack, around: range),
                failureReason: "Text still contains “\(TextNormalizer.snippet(from: needle, maxLength: 60))”"
            )
        }

        return RuleEvaluation(
            ruleID: rule.id,
            conditionKind: rule.kind,
            isMatch: true,
            snippet: TextNormalizer.snippet(from: haystack)
        )
    }

    private func evaluateRegex(
        rule: TriggerRule,
        condition: TriggerRule.RegexCondition,
        text: String
    ) -> RuleEvaluation {
        let pattern = condition.pattern
        guard !pattern.isEmpty else {
            return failure(rule, reason: "Regex pattern is empty")
        }

        guard let regex = try? RegexCache.shared.compiled(
            for: pattern,
            options: condition.isCaseSensitive ? [] : [.caseInsensitive]
        ) else {
            return failure(rule, reason: invalidRegexReason(for: pattern, condition: condition))
        }

        let haystack = TextNormalizer.normalized(text, ignoringWhitespace: condition.ignoresWhitespace)
        let nsText = haystack as NSString
        let fullRange = NSRange(location: 0, length: nsText.length)

        guard let match = regex.firstMatch(in: haystack, options: [], range: fullRange) else {
            return failure(rule, reason: "No regular expression match")
        }

        let wholeRange = match.range(at: 0)
        let matchedText = wholeRange.location != NSNotFound
            ? nsText.substring(with: wholeRange)
            : ""

        var capturedGroups: [String] = []
        if match.numberOfRanges > 1 {
            for index in 1..<match.numberOfRanges {
                let groupRange = match.range(at: index)
                let value = groupRange.location != NSNotFound
                    ? nsText.substring(with: groupRange)
                    : ""
                capturedGroups.append(value)
            }
        }

        return RuleEvaluation(
            ruleID: rule.id,
            conditionKind: rule.kind,
            isMatch: true,
            matchedText: matchedText,
            snippet: TextNormalizer.snippet(from: haystack, around: wholeRange),
            capturedGroups: capturedGroups
        )
    }

    private func evaluateNumeric(
        rule: TriggerRule,
        condition: TriggerRule.NumericCondition,
        text: String
    ) -> RuleEvaluation {
        let extraction: NumericExtraction
        do {
            if let pattern = condition.numberPattern, !pattern.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                guard let found = try NumericExtractor.number(in: text, matching: pattern) else {
                    return failure(rule, reason: "Number pattern did not match")
                }
                extraction = found
            } else {
                guard let found = NumericExtractor.firstNumber(in: text) else {
                    return failure(rule, reason: "No numeric value found")
                }
                extraction = found
            }
        } catch {
            return failure(rule, reason: error.localizedDescription)
        }

        let snippet = TextNormalizer.snippet(from: text, around: extraction.range)
        guard condition.comparison.evaluate(extraction.value, against: condition.target) else {
            return RuleEvaluation(
                ruleID: rule.id,
                conditionKind: rule.kind,
                isMatch: false,
                matchedText: extraction.matchedText,
                snippet: snippet,
                numericValue: extraction.value,
                failureReason: "Found \(Self.format(extraction.value)), requires \(condition.comparison.symbol) \(Self.format(condition.target))"
            )
        }

        return RuleEvaluation(
            ruleID: rule.id,
            conditionKind: rule.kind,
            isMatch: true,
            matchedText: extraction.matchedText,
            snippet: snippet,
            numericValue: extraction.value
        )
    }

    private func evaluateInactivity(
        rule: TriggerRule,
        seconds: Double,
        unchangedDuration: TimeInterval,
        hasBaselineText: Bool
    ) -> RuleEvaluation {
        guard hasBaselineText else {
            return failure(rule, reason: "Waiting for a baseline sample")
        }

        let threshold = max(1, seconds)
        let duration = max(0, unchangedDuration)

        guard duration >= threshold else {
            return failure(
                rule,
                reason: "Unchanged for \(Self.format(duration))s (< \(Self.format(threshold))s)"
            )
        }

        let matchedText = "Unchanged for \(Self.format(duration))s (>= \(Self.format(threshold))s)"
        return RuleEvaluation(
            ruleID: rule.id,
            conditionKind: rule.kind,
            isMatch: true,
            matchedText: matchedText,
            snippet: matchedText
        )
    }

    private func failure(_ rule: TriggerRule, reason: String) -> RuleEvaluation {
        RuleEvaluation(
            ruleID: rule.id,
            conditionKind: rule.kind,
            isMatch: false,
            failureReason: reason
        )
    }

    private func invalidRegexReason(
        for pattern: String,
        condition: TriggerRule.RegexCondition
    ) -> String {
        do {
            _ = try NSRegularExpression(
                pattern: pattern,
                options: condition.isCaseSensitive ? [] : [.caseInsensitive]
            )
            return "Invalid regular expression"
        } catch {
            return "Invalid regular expression: \(error.localizedDescription)"
        }
    }

    private static func format(_ value: Double) -> String {
        if value.rounded() == value {
            return String(format: "%.0f", value)
        }
        return String(format: "%.4g", value)
    }
}
