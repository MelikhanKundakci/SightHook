import AppKit
import SightHookCore
import SwiftUI

struct InlineDiffView: View {
    let entry: OCRHistoryEntry?
    let fallbackText: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                legend(color: .systemGreen, text: "Added")
                legend(color: .systemRed, text: "Removed")

                Spacer()

                if let entry {
                    Text(entry.timestamp.formatted(date: .abbreviated, time: .standard))
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.tertiary)
                }
            }

            DiffTextView(
                attributedString: DiffTextFormatter.makeAttributedString(
                    entry: entry,
                    fallbackText: fallbackText
                )
            )
            .frame(minHeight: 150, idealHeight: 190, maxHeight: 240)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color(nsColor: .textBackgroundColor).opacity(0.7))
            )
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.07), lineWidth: 1)
            )

            if entry == nil || entry?.diff.hasChanges == false {
                Text("No line or word changes recorded in this sample.")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.tertiary)
            }
        }
    }

    private func legend(color: NSColor, text: String) -> some View {
        HStack(spacing: 4) {
            RoundedRectangle(cornerRadius: 2)
                .fill(Color(nsColor: color).opacity(0.6))
                .frame(width: 8, height: 8)
            Text(text)
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
        }
    }
}

private enum DiffTextFormatter {
    static func makeAttributedString(
        entry: OCRHistoryEntry?,
        fallbackText: String
    ) -> NSAttributedString {
        let baseText: String
        if let entry {
            baseText = entry.text
        } else {
            baseText = fallbackText
        }

        let font = NSFont.monospacedSystemFont(ofSize: 11.5, weight: .regular)
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 2
        paragraph.paragraphSpacing = 4
        let baseAttributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: NSColor.labelColor,
            .paragraphStyle: paragraph
        ]

        guard !baseText.isEmpty else {
            return NSAttributedString(
                string: "No OCR text captured yet.",
                attributes: [
                    .font: font,
                    .foregroundColor: NSColor.secondaryLabelColor,
                    .paragraphStyle: paragraph
                ]
            )
        }

        let attributed = NSMutableAttributedString(
            string: baseText,
            attributes: baseAttributes
        )

        guard let entry else {
            return attributed
        }

        let nsText = baseText as NSString
        let green = NSColor.systemGreen
        let greenBackground = NSColor.systemGreen.withAlphaComponent(0.15)

        for range in addedLineRanges(in: nsText, addedLines: entry.diff.addedLines) {
            attributed.addAttributes(
                [
                    .backgroundColor: greenBackground,
                    .foregroundColor: green
                ],
                range: range
            )
        }

        for word in entry.diff.addedWords where !word.isEmpty {
            for range in wordRanges(of: word, in: nsText) {
                attributed.addAttribute(
                    .backgroundColor,
                    value: NSColor.systemGreen.withAlphaComponent(0.22),
                    range: range
                )
            }
        }

        let removedLines = entry.diff.removedLines.filter { !$0.isEmpty }
        let removedWords = entry.diff.removedWords.filter { !$0.isEmpty }

        if !removedLines.isEmpty || !removedWords.isEmpty {
            let red = NSColor.systemRed
            let removedHeader = NSAttributedString(
                string: "\n\nRemoved\n",
                attributes: [
                    .font: NSFont.systemFont(ofSize: 10.5, weight: .semibold),
                    .foregroundColor: NSColor.secondaryLabelColor,
                    .paragraphStyle: paragraph
                ]
            )
            attributed.append(removedHeader)

            for line in removedLines {
                attributed.append(NSAttributedString(
                    string: "− \(line)\n",
                    attributes: [
                        .font: font,
                        .foregroundColor: red,
                        .strikethroughStyle: NSUnderlineStyle.single.rawValue,
                        .strikethroughColor: red,
                        .paragraphStyle: paragraph
                    ]
                ))
            }

            if !removedWords.isEmpty {
                let wordsPreview = removedWords.prefix(60).joined(separator: "  ")
                attributed.append(NSAttributedString(
                    string: "Words: \(wordsPreview)\n",
                    attributes: [
                        .font: NSFont.monospacedSystemFont(ofSize: 11, weight: .regular),
                        .foregroundColor: red,
                        .strikethroughStyle: NSUnderlineStyle.single.rawValue,
                        .strikethroughColor: red,
                        .paragraphStyle: paragraph
                    ]
                ))
            }
        }

        return attributed
    }

    /// Matches raw source lines by comparing their whitespace-normalized form
    /// against the normalized `addedLines` set, so indented or multi-space lines
    /// still highlight even though the differ stores collapsed text.
    private static func addedLineRanges(
        in text: NSString,
        addedLines: [String]
    ) -> [NSRange] {
        let normalizedAdded = Set(
            addedLines
                .map { TextNormalizer.collapsingWhitespace($0) }
                .filter { !$0.isEmpty }
        )
        guard !normalizedAdded.isEmpty, text.length > 0 else {
            return []
        }

        var results: [NSRange] = []
        var index = 0

        while index < text.length, results.count < 200 {
            var lineStart = 0
            var lineEnd = 0
            var contentsEnd = 0
            text.getLineStart(
                &lineStart,
                end: &lineEnd,
                contentsEnd: &contentsEnd,
                for: NSRange(location: index, length: 0)
            )

            let contentRange = NSRange(
                location: lineStart,
                length: max(0, contentsEnd - lineStart)
            )
            if contentRange.length > 0 {
                let line = text.substring(with: contentRange)
                let normalized = TextNormalizer.collapsingWhitespace(line)
                if !normalized.isEmpty, normalizedAdded.contains(normalized) {
                    results.append(contentRange)
                }
            }

            if lineEnd <= index {
                break
            }
            index = lineEnd
        }

        return results
    }

    /// Highlights only whole-word / token occurrences, never bare substrings
    /// (so `"a"` or `"1"` does not light up inside unrelated words).
    private static func wordRanges(of word: String, in text: NSString) -> [NSRange] {
        guard !word.isEmpty, text.length > 0 else {
            return []
        }

        let escaped = NSRegularExpression.escapedPattern(for: word)
        let pattern = "(?<![\\p{L}\\p{N}_])\(escaped)(?![\\p{L}\\p{N}_])"
        guard let regex = try? NSRegularExpression(pattern: pattern) else {
            return []
        }

        let fullRange = NSRange(location: 0, length: text.length)
        return regex
            .matches(in: text as String, options: [], range: fullRange)
            .prefix(100)
            .map(\.range)
    }
}

private struct DiffTextView: NSViewRepresentable {
    let attributedString: NSAttributedString

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = DiffTextScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder

        let initialWidth = max(1, scrollView.contentSize.width)
        let textView = NSTextView(
            frame: NSRect(x: 0, y: 0, width: initialWidth, height: 1)
        )
        textView.isEditable = false
        textView.isSelectable = true
        textView.drawsBackground = false
        textView.textContainerInset = NSSize(width: 10, height: 9)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.minSize = NSSize(width: 0, height: 0)
        textView.maxSize = NSSize(
            width: CGFloat.greatestFiniteMagnitude,
            height: CGFloat.greatestFiniteMagnitude
        )
        textView.textContainer?.widthTracksTextView = true
        textView.textContainer?.containerSize = NSSize(
            width: initialWidth,
            height: CGFloat.greatestFiniteMagnitude
        )

        scrollView.documentView = textView
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let textView = scrollView.documentView as? NSTextView else {
            return
        }

        scrollView.layoutSubtreeIfNeeded()
        DiffTextScrollView.syncTextViewWidth(in: scrollView, textView: textView)

        guard let storage = textView.textStorage else {
            return
        }
        storage.setAttributedString(attributedString)
    }
}

private final class DiffTextScrollView: NSScrollView {
    override func layout() {
        super.layout()
        guard let textView = documentView as? NSTextView else {
            return
        }
        Self.syncTextViewWidth(in: self, textView: textView)
    }

    @MainActor
    static func syncTextViewWidth(in scrollView: NSScrollView, textView: NSTextView) {
        let width = scrollView.contentSize.width
        guard width > 0 else {
            return
        }

        if abs(textView.frame.width - width) > 0.5 {
            textView.setFrameSize(
                NSSize(
                    width: width,
                    height: max(textView.frame.height, scrollView.contentSize.height)
                )
            )
        }

        if let container = textView.textContainer,
           abs(container.containerSize.width - width) > 0.5 {
            container.containerSize = NSSize(
                width: width,
                height: CGFloat.greatestFiniteMagnitude
            )
        }
    }
}
