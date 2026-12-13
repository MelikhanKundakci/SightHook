import AppKit
import SightHookCore
import SwiftUI

struct EventLogView: View {
    let events: [TriggerLogEntry]
    let onClear: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            if !events.isEmpty {
                HStack(spacing: 8) {
                    Text(events.count == 1 ? "1 trigger" : "\(events.count) triggers")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)

                    Spacer()

                    Button {
                        onClear()
                    } label: {
                        Label("Clear Events", systemImage: "trash")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
                .padding(.horizontal, 18)
                .padding(.top, 14)
                .padding(.bottom, 8)

                Divider()
            }

            ScrollView {
                if events.isEmpty {
                    emptyState
                        .padding(24)
                } else {
                    LazyVStack(spacing: 10) {
                        ForEach(events) { event in
                            EventLogCard(event: event)
                        }
                    }
                    .padding(18)
                }
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 9) {
            Image(systemName: "bolt.slash")
                .font(.system(size: 28, weight: .light))
                .foregroundStyle(.tertiary)
            Text("No triggers yet")
                .font(.system(size: 13, weight: .semibold))
            Text("When this watcher fires, matched text and every action result will appear here.")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 40)
    }
}

private struct EventLogCard: View {
    let event: TriggerLogEntry
    @State private var isExpanded = false

    private var failureCount: Int {
        event.actionOutcomes.filter { !$0.succeeded }.count
    }

    private var actionBadgeText: String {
        if failureCount == 0 {
            return event.actionOutcomes.count == 1
                ? "1 action"
                : "\(event.actionOutcomes.count) actions"
        }
        return failureCount == 1 ? "1 failed" : "\(failureCount) failed"
    }

    private var actionBadgeColor: Color {
        failureCount == 0 ? .secondary : .red
    }

    private var actionBadgeBackground: Color {
        failureCount == 0
            ? Color.secondary.opacity(0.08)
            : Color.red.opacity(0.1)
    }

    var body: some View {
        DisclosureGroup(isExpanded: $isExpanded) {
            VStack(alignment: .leading, spacing: 10) {
                if let match = event.match, !match.isEmpty {
                    detailRow(title: "Matched", value: TextNormalizer.snippet(from: match, maxLength: 500))
                }

                if let snippet = event.snippet, !snippet.isEmpty {
                    detailRow(title: "Context", value: snippet)
                }

                if event.actionOutcomes.isEmpty {
                    Text("No actions were configured.")
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                } else {
                    ForEach(event.actionOutcomes, id: \.actionID) { outcome in
                        ActionOutcomeRow(outcome: outcome)
                    }
                }
            }
            .padding(.top, 10)
            .padding(.leading, 4)
        } label: {
            HStack(spacing: 9) {
                Image(systemName: event.isTestRun ? "flask.fill" : "bolt.fill")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(event.isTestRun ? AppTheme.accent : AppTheme.triggered)
                    .frame(width: 18, height: 18)
                    .background(
                        Circle().fill(
                            (event.isTestRun ? AppTheme.accent : AppTheme.triggered)
                                .opacity(0.12)
                        )
                    )

                VStack(alignment: .leading, spacing: 2) {
                    Text(event.timestamp.formatted(date: .abbreviated, time: .standard))
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(.secondary)

                    Text(eventSummary)
                        .font(.system(size: 11.5, design: .monospaced))
                        .lineLimit(2)
                        .textSelection(.enabled)
                }

                Spacer(minLength: 4)

                if event.isTestRun {
                    Text("Test Run")
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(AppTheme.accent)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(AppTheme.accent.opacity(0.12)))
                        .help("Manual test run — no rules, cooldown, or history were affected.")
                }

                if !event.actionOutcomes.isEmpty {
                    Text(actionBadgeText)
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(actionBadgeColor)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(
                            Capsule().fill(actionBadgeBackground)
                        )
                }
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.45))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.065), lineWidth: 1)
        )
    }

    private var eventSummary: String {
        let source = event.match ?? event.snippet ?? event.text
        let snippet = TextNormalizer.snippet(from: source, maxLength: 220)
        return snippet.isEmpty ? "Trigger fired" : snippet
    }

    private func detailRow(title: String, value: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(title)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: 58, alignment: .leading)
            Text(value)
                .font(.system(size: 11, design: .monospaced))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct ActionOutcomeRow: View {
    let outcome: ActionOutcome
    @State private var isExpanded = false

    private var errorMessage: String? {
        nonEmpty(outcome.errorMessage)
    }

    private var standardOutput: String? {
        nonEmpty(outcome.standardOutput)
    }

    private var standardError: String? {
        nonEmpty(outcome.standardError)
    }

    private var responseBody: String? {
        nonEmpty(outcome.responseBody)
    }

    private var hasOutput: Bool {
        errorMessage != nil
            || standardOutput != nil
            || standardError != nil
            || responseBody != nil
    }

    var body: some View {
        DisclosureGroup(isExpanded: $isExpanded) {
            VStack(alignment: .leading, spacing: 8) {
                if let errorMessage {
                    Text(errorMessage)
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(.red)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if let standardOutput {
                    outputBlock(title: "stdout", text: standardOutput)
                }

                if let standardError {
                    outputBlock(title: "stderr", text: standardError)
                }

                if let responseBody {
                    outputBlock(title: "response", text: responseBody)
                }

                if !hasOutput,
                   outcome.exitCode == nil,
                   outcome.httpStatusCode == nil {
                    Text("No additional output.")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.tertiary)
                }
            }
            .padding(.top, 7)
            .padding(.leading, 4)
        } label: {
            HStack(spacing: 8) {
                Image(systemName: outcome.succeeded ? "checkmark.circle.fill" : "xmark.octagon.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(outcome.succeeded ? AppTheme.active : .red)

                Image(systemName: outcome.kind.symbolName)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .frame(width: 14)

                Text(outcome.kind.displayName)
                    .font(.system(size: 11, weight: .medium))

                Text(outcome.detail)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)

                Spacer(minLength: 4)

                badges

                if let duration = outcome.duration {
                    Text(String(format: "%.2fs", duration))
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundStyle(.tertiary)
                }
            }
            .padding(8)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.primary.opacity(0.025))
            )
        }
        .font(.system(size: 11))
    }

    @ViewBuilder
    private var badges: some View {
        if outcome.timedOut == true {
            badge("timeout", color: AppTheme.triggered)
        }

        if let exitCode = outcome.exitCode {
            badge(
                "exit \(exitCode)",
                color: exitCode == 0 ? AppTheme.active : .red
            )
        }

        if let statusCode = outcome.httpStatusCode {
            badge(
                "HTTP \(statusCode)",
                color: (200..<300).contains(statusCode) ? AppTheme.active : .red
            )
        }

        if outcome.standardOutputTruncated == true {
            badge("stdout truncated", color: .secondary)
        }

        if outcome.standardErrorTruncated == true {
            badge("stderr truncated", color: .secondary)
        }
    }

    private func badge(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.system(size: 8.8, weight: .medium, design: .monospaced))
            .foregroundStyle(color)
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .background(Capsule().fill(color.opacity(0.1)))
    }

    private func outputBlock(title: String, text: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                .foregroundStyle(.secondary)
            ScrollView {
                Text(text)
                    .font(.system(size: 10.2, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(7)
            }
            .frame(maxHeight: 150)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color(nsColor: .textBackgroundColor).opacity(0.65))
            )
        }
    }

    private func nonEmpty(_ value: String?) -> String? {
        guard let value,
              !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }
        return value
    }
}
