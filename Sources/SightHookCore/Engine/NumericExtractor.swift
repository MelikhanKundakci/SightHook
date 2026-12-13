import Foundation

public struct NumericExtraction: Equatable, Sendable {
    public var value: Double
    public var matchedText: String
    public var range: NSRange

    public init(value: Double, matchedText: String, range: NSRange) {
        self.value = value
        self.matchedText = matchedText
        self.range = range
    }
}

public enum NumericExtractionError: Error, LocalizedError, Equatable, Sendable {
    case invalidPattern(String)

    public var errorDescription: String? {
        switch self {
        case .invalidPattern(let pattern):
            return "Invalid number pattern: \(pattern)"
        }
    }
}

public enum NumericExtractor {
    /// A single numeric token. Separator classes intentionally exclude the
    /// plain ASCII space so `"Error 404 500"` yields `404` rather than merging
    /// the two unrelated numbers. Only the non-breaking space is treated as a
    /// grouping separator.
    ///
    /// Alternation, in order:
    /// 1. A leading separator followed by digits: `.5`, `,5`.
    /// 2. An optional leading separator, a digit, then digits/separators, and a
    ///    trailing digit. This keeps the full token (`1,234.56`) together while
    ///    still ending on a real digit.
    /// 3. A single digit.
    private static let firstNumberPattern =
        "[+-]?(?:[.,]\\d+|[.,]?\\d[\\d.,\u{00A0}]*\\d|\\d)"

    public static func firstNumber(in text: String) -> NumericExtraction? {
        guard let regex = RegexCache.shared.regularExpression(
            for: firstNumberPattern,
            options: []
        ) else {
            return nil
        }

        let nsText = text as NSString
        let fullRange = NSRange(location: 0, length: nsText.length)
        guard let match = regex.firstMatch(in: text, options: [], range: fullRange) else {
            return nil
        }

        let range = match.range(at: 0)
        let candidate = nsText.substring(with: range)
        guard let value = parse(candidate) else {
            return nil
        }

        return NumericExtraction(value: value, matchedText: candidate, range: range)
    }

    public static func number(in text: String, matching pattern: String) throws -> NumericExtraction? {
        let trimmedPattern = pattern.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedPattern.isEmpty else {
            return firstNumber(in: text)
        }

        guard let regex = RegexCache.shared.regularExpression(
            for: trimmedPattern,
            options: []
        ) else {
            throw NumericExtractionError.invalidPattern(trimmedPattern)
        }

        let nsText = text as NSString
        let fullRange = NSRange(location: 0, length: nsText.length)
        guard let match = regex.firstMatch(in: text, options: [], range: fullRange) else {
            return nil
        }

        let captureRange = match.numberOfRanges > 1 ? match.range(at: 1) : match.range(at: 0)
        let range = captureRange.location != NSNotFound && captureRange.length > 0
            ? captureRange
            : match.range(at: 0)

        guard range.location != NSNotFound, range.length > 0 else {
            return nil
        }

        let candidate = nsText.substring(with: range)
        guard let value = parse(candidate) else {
            return nil
        }

        return NumericExtraction(value: value, matchedText: candidate, range: range)
    }

    /// Parses `42`, `-3.5`, `12,5`, `0,75`, `1,234.56`, `1.234,56`, `10,000`,
    /// and `1.000.000` into finite doubles.
    ///
    /// Single-comma values are disambiguated as follows: three digits after a
    /// single comma, with one to three non-zero-led digits before it, are a
    /// thousands separator (`"1,234"` → `1234`). Everything else is a European
    /// decimal (`"1,5"`, `"1,25"`, `"0,123"`).
    public static func parse(_ raw: String) -> Double? {
        var working = raw
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "\u{00A0}", with: "")
            .replacingOccurrences(of: " ", with: "")

        guard !working.isEmpty else {
            return nil
        }

        var sign = ""
        if working.hasPrefix("-") || working.hasPrefix("+") {
            sign = working.removeFirst() == "-" ? "-" : ""
        }

        guard !working.isEmpty,
              working.allSatisfy({
                  $0.isASCII && ($0.isNumber || $0 == "." || $0 == ",")
              }) else {
            return nil
        }

        let dotCount = working.reduce(0) { $1 == "." ? $0 + 1 : $0 }
        let commaCount = working.reduce(0) { $1 == "," ? $0 + 1 : $0 }

        let numeric: String?
        if dotCount > 0, commaCount > 0 {
            numeric = normalizeMixedSeparators(working)
        } else if dotCount > 1 {
            numeric = normalizeGrouped(working, separator: ".")
        } else if commaCount > 1 {
            numeric = normalizeGrouped(working, separator: ",")
        } else if dotCount == 1 {
            numeric = normalizeSingleSeparator(working, separator: ".")
        } else if commaCount == 1 {
            numeric = normalizeSingleComma(working)
        } else {
            numeric = working
        }

        guard let numeric, !numeric.isEmpty, numeric != "." else {
            return nil
        }
        guard numeric.filter({ $0 == "." }).count <= 1 else {
            return nil
        }

        guard let value = Double(sign + numeric), value.isFinite else {
            return nil
        }

        return value
    }

    /// Handles values that contain both `.` and `,`. The right-most separator is
    /// the decimal separator; the other one must be a valid three-digit grouping.
    private static func normalizeMixedSeparators(_ text: String) -> String? {
        guard let lastDot = text.lastIndex(of: "."),
              let lastComma = text.lastIndex(of: ",") else {
            return nil
        }

        let decimalIndex: String.Index
        let groupingSeparator: Character
        if lastDot > lastComma {
            decimalIndex = lastDot
            groupingSeparator = ","
        } else {
            decimalIndex = lastComma
            groupingSeparator = "."
        }

        let integerPart = String(text[text.startIndex..<decimalIndex])
        let fractionalPart = String(text[text.index(after: decimalIndex)...])

        guard !fractionalPart.isEmpty,
              fractionalPart.allSatisfy(\.isNumber) else {
            return nil
        }
        guard let integerDigits = normalizedGroupedDigits(
            integerPart,
            separator: groupingSeparator
        ) else {
            return nil
        }

        return integerDigits + "." + fractionalPart
    }

    /// Validates a strictly three-digit grouped integer such as `1.000.000`
    /// written with the supplied separator.
    private static func normalizeGrouped(_ text: String, separator: Character) -> String? {
        normalizedGroupedDigits(text, separator: separator)
    }

    private static func normalizedGroupedDigits(
        _ text: String,
        separator: Character
    ) -> String? {
        let pieces = text.split(separator: separator, omittingEmptySubsequences: false).map(String.init)
        guard !pieces.isEmpty,
              pieces.allSatisfy({ !$0.isEmpty && $0.allSatisfy(\.isNumber) }) else {
            return nil
        }

        guard pieces.count > 1 else {
            return pieces[0]
        }

        guard let first = pieces.first, (1...3).contains(first.count) else {
            return nil
        }
        for piece in pieces.dropFirst() where piece.count != 3 {
            return nil
        }

        return pieces.joined()
    }

    private static func normalizeSingleSeparator(_ text: String, separator: Character) -> String? {
        let pieces = text.split(separator: separator, omittingEmptySubsequences: false).map(String.init)
        guard pieces.count == 2 else {
            return nil
        }

        let integerPart = pieces[0]
        let fractionalPart = pieces[1]

        guard !fractionalPart.isEmpty,
              fractionalPart.allSatisfy(\.isNumber) else {
            return nil
        }
        if integerPart.isEmpty {
            return "0." + fractionalPart
        }
        guard integerPart.allSatisfy(\.isNumber) else {
            return nil
        }

        return integerPart + "." + fractionalPart
    }

    private static func normalizeSingleComma(_ text: String) -> String? {
        let pieces = text.split(separator: ",", omittingEmptySubsequences: false).map(String.init)
        guard pieces.count == 2 else {
            return nil
        }

        let integerPart = pieces[0]
        let fractionalPart = pieces[1]

        guard !fractionalPart.isEmpty,
              fractionalPart.allSatisfy(\.isNumber) else {
            return nil
        }
        if integerPart.isEmpty {
            return "0." + fractionalPart
        }
        guard integerPart.allSatisfy(\.isNumber) else {
            return nil
        }

        let isThousandsGrouping = fractionalPart.count == 3
            && (1...3).contains(integerPart.count)
            && integerPart.first != "0"

        if isThousandsGrouping {
            return integerPart + fractionalPart
        }

        return integerPart + "." + fractionalPart
    }
}
