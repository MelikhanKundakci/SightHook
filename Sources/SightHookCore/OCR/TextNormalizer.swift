import Foundation

public enum Levenshtein {
    /// Direct dynamic-programming distance is only cheap for modest strings.
    /// Beyond this length the computation falls back to a token-level diff so a
    /// huge terminal log can never freeze the CPU.
    private static let maximumDirectLength = 1000
    private static let maximumTokens = 1024

    public static func distance(_ lhs: String, _ rhs: String) -> Int {
        distance(Array(lhs), Array(rhs))
    }

    public static func distance(_ lhs: [Character], _ rhs: [Character]) -> Int {
        if lhs.count > maximumDirectLength || rhs.count > maximumDirectLength {
            return tokenDistance(lhs, rhs)
        }
        return directDistance(lhs, rhs)
    }

    private static func tokenDistance(_ lhs: [Character], _ rhs: [Character]) -> Int {
        directDistance(cappedTokens(lhs), cappedTokens(rhs))
    }

    private static func cappedTokens(_ characters: [Character]) -> [String] {
        var tokens: [String] = []
        var current = ""

        for character in characters {
            if character.isWhitespace {
                if !current.isEmpty {
                    tokens.append(current)
                    current.removeAll(keepingCapacity: true)
                    if tokens.count >= maximumTokens {
                        return tokens
                    }
                }
            } else {
                current.append(character)
            }
        }

        if !current.isEmpty, tokens.count < maximumTokens {
            tokens.append(current)
        }
        return tokens
    }

    private static func directDistance<T: Equatable>(_ lhs: [T], _ rhs: [T]) -> Int {
        if lhs.isEmpty {
            return rhs.count
        }
        if rhs.isEmpty {
            return lhs.count
        }

        var previous = Array(0...rhs.count)
        var current = [Int](repeating: 0, count: rhs.count + 1)

        for (lhsIndex, lhsElement) in lhs.enumerated() {
            current[0] = lhsIndex + 1

            for (rhsIndex, rhsElement) in rhs.enumerated() {
                let substitutionCost = lhsElement == rhsElement ? 0 : 1
                current[rhsIndex + 1] = min(
                    previous[rhsIndex + 1] + 1,
                    current[rhsIndex] + 1,
                    previous[rhsIndex] + substitutionCost
                )
            }

            swap(&previous, &current)
        }

        return previous[rhs.count]
    }
}

public enum TextNormalizer {
    public static func normalized(_ text: String, ignoringWhitespace: Bool) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return ignoringWhitespace ? collapsingWhitespace(trimmed) : trimmed
    }

    public static func collapsingWhitespace(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    public static func similarity(_ lhs: String, _ rhs: String) -> Double {
        if lhs == rhs {
            return 1
        }
        if lhs.isEmpty || rhs.isEmpty {
            return 0
        }

        let maximumLength = max(lhs.count, rhs.count)
        let distance = Levenshtein.distance(lhs, rhs)
        return max(0, 1 - Double(distance) / Double(maximumLength))
    }

    public static func changeRatio(_ previous: String, _ current: String) -> Double {
        guard previous != current else {
            return 0
        }
        guard !previous.isEmpty, !current.isEmpty else {
            return 1
        }

        return min(1, max(0, 1 - similarity(previous, current)))
    }

    public static func snippet(from text: String, maxLength: Int = 160) -> String {
        let cleaned = collapsingWhitespace(text)
        return truncate(cleaned, maxLength: maxLength)
    }

    public static func snippet(from text: String, around range: NSRange?, maxLength: Int = 160) -> String {
        let nsText = text as NSString
        guard maxLength > 0, nsText.length > 0 else {
            return ""
        }

        guard let range,
              range.location != NSNotFound,
              range.length > 0,
              range.location < nsText.length else {
            return snippet(from: text, maxLength: maxLength)
        }

        let boundedRange = NSIntersectionRange(range, NSRange(location: 0, length: nsText.length))
        guard boundedRange.length > 0 else {
            return snippet(from: text, maxLength: maxLength)
        }

        // Snap the match and its context to composed-character-sequence
        // boundaries so emoji (surrogate pairs) are never split.
        let matchRange = nsText.rangeOfComposedCharacterSequences(for: boundedRange)
        let rawMatch = nsText.substring(with: matchRange)
        let match = collapsingWhitespace(rawMatch)

        if match.count >= maxLength {
            return truncate(match, maxLength: maxLength)
        }

        let matchEnd = matchRange.location + matchRange.length
        let contextBudget = maxLength - match.count
        let preBudget = contextBudget / 2 + contextBudget % 2
        let postBudget = contextBudget - preBudget

        let preStart = max(0, matchRange.location - preBudget)
        let postEnd = min(nsText.length, matchEnd + postBudget)

        let hasLeadingEllipsis = matchRange.location > 0
        let hasTrailingEllipsis = matchEnd < nsText.length

        var prefix = hasLeadingEllipsis
            ? collapsingWhitespace(
                nsText.substring(
                    with: alignedRange(in: nsText, from: preStart, to: matchRange.location)
                )
            )
            : ""
        var suffix = hasTrailingEllipsis
            ? collapsingWhitespace(
                nsText.substring(
                    with: alignedRange(in: nsText, from: matchEnd, to: postEnd)
                )
            )
            : ""

        let reserved = (hasLeadingEllipsis ? 1 : 0) + (hasTrailingEllipsis ? 1 : 0)
        let budget = max(0, maxLength - match.count - reserved)

        if prefix.count + suffix.count > budget {
            let half = budget / 2
            if prefix.count > half {
                prefix = String(prefix.suffix(half))
            }
            let remaining = max(0, budget - prefix.count)
            if suffix.count > remaining {
                suffix = String(suffix.prefix(remaining))
            }
        }

        var result = ""
        if hasLeadingEllipsis {
            result += "…"
        }
        result += prefix
        result += match
        result += suffix
        if hasTrailingEllipsis {
            result += "…"
        }
        return result
    }

    private static func alignedRange(in nsText: NSString, from start: Int, to end: Int) -> NSRange {
        let clampedStart = max(0, min(start, nsText.length))
        let clampedEnd = max(clampedStart, min(end, nsText.length))
        guard clampedEnd > clampedStart else {
            return NSRange(location: clampedStart, length: 0)
        }
        return nsText.rangeOfComposedCharacterSequences(
            for: NSRange(location: clampedStart, length: clampedEnd - clampedStart)
        )
    }

    private static func truncate(_ text: String, maxLength: Int) -> String {
        guard maxLength > 0 else {
            return ""
        }
        guard text.count > maxLength else {
            return text
        }

        return String(text.prefix(max(0, maxLength - 1))) + "…"
    }
}
