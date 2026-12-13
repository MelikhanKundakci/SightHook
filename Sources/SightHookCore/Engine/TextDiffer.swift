import Foundation

public enum TextDiffer {
    public static func summary(previous: String?, current: String) -> TextDiffSummary {
        let previousText = previous ?? ""
        let previousLines = meaningfulLines(in: previousText)
        let currentLines = meaningfulLines(in: current)
        let previousWords = words(in: previousText)
        let currentWords = words(in: current)

        let lineDifference = currentLines.difference(from: previousLines)
        let wordDifference = currentWords.difference(from: previousWords)

        return TextDiffSummary(
            addedLines: insertedElements(from: lineDifference),
            removedLines: removedElements(from: lineDifference),
            addedWords: insertedElements(from: wordDifference),
            removedWords: removedElements(from: wordDifference)
        )
    }

    private static func meaningfulLines(in text: String) -> [String] {
        text.components(separatedBy: .newlines)
            .map { TextNormalizer.collapsingWhitespace($0.trimmingCharacters(in: .whitespaces)) }
            .filter { !$0.isEmpty }
    }

    private static func words(in text: String) -> [String] {
        text.split(whereSeparator: \.isWhitespace).map(String.init)
    }

    private static func insertedElements(from difference: CollectionDifference<String>) -> [String] {
        difference.compactMap { change in
            if case .insert(_, let element, _) = change {
                return element
            }
            return nil
        }
    }

    private static func removedElements(from difference: CollectionDifference<String>) -> [String] {
        difference.compactMap { change in
            if case .remove(_, let element, _) = change {
                return element
            }
            return nil
        }
    }
}
