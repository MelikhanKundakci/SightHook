import AppKit
import SightHookCore
import SwiftUI

struct RuleBuilderView: View {
    @ObservedObject var state: AppState
    @Binding var watcher: Watcher

    private var display: WatcherDisplayState {
        state.displayState(for: watcher.id)
    }

    private var hasSample: Bool {
        display.lastOCRAt != nil
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                header
                    .padding(.horizontal, 2)

                if watcher.rules.isEmpty {
                    emptyRules
                } else {
                    ForEach($watcher.rules) { $rule in
                        RuleEditorCard(
                            rule: $rule,
                            liveText: display.lastText,
                            previousText: display.previousText,
                            unchangedDuration: display.unchangedDuration,
                            hasSample: hasSample,
                            onDelete: {
                                deleteRule(rule.id)
                            }
                        )
                    }
                }

                triggerBehaviorCard
            }
            .padding(18)
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Rules")
                    .font(.system(size: 15, weight: .semibold))
                Text("All enabled conditions are evaluated against the latest OCR text.")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Menu {
                ForEach(TriggerRule.Kind.allCases, id: \.self) { kind in
                    Button {
                        addRule(kind)
                    } label: {
                        Label(kind.displayName, systemImage: kind.symbolName)
                    }
                }
            } label: {
                Label("Add Rule", systemImage: "plus")
            }
            .menuStyle(.borderlessButton)
            .fixedSize()

            Menu {
                ForEach(RulePreset.allCases) { preset in
                    Button(preset.title) {
                        applyPreset(preset)
                    }
                }
            } label: {
                Label("Developer Presets", systemImage: "wand.and.stars")
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
        }
    }

    private var emptyRules: some View {
        VStack(spacing: 9) {
            Image(systemName: "text.magnifyingglass")
                .font(.system(size: 26, weight: .light))
                .foregroundStyle(.tertiary)
            Text("No rules yet")
                .font(.system(size: 13, weight: .semibold))
            Text("Add a condition or apply a developer preset to make this watcher react to recognized text.")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 390)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 30)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.primary.opacity(0.025))
        )
    }

    private var triggerBehaviorCard: some View {
        InspectorCard(title: "Trigger Behavior", systemImage: "slider.horizontal.3") {
            VStack(alignment: .leading, spacing: 12) {
                LabeledContent("Match mode") {
                    Picker("Match mode", selection: $watcher.matchMode) {
                        ForEach(RuleMatchMode.allCases, id: \.self) { mode in
                            Text(mode.displayName).tag(mode)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .frame(width: 220)
                }

                LabeledContent("Debounce") {
                    HStack(spacing: 8) {
                        Stepper(
                            "\(watcher.requiredConsecutiveMatches)",
                            value: consecutiveMatchesBinding,
                            in: 1...20
                        )
                        .labelsHidden()
                        Text("\(watcher.requiredConsecutiveMatches) consecutive match\(watcher.requiredConsecutiveMatches == 1 ? "" : "es")")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                }

                LabeledContent("Cooldown") {
                    HStack(spacing: 7) {
                        TextField(
                            "60",
                            value: cooldownSecondsBinding,
                            format: .number
                        )
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 76)
                        Text("seconds")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                }

                Toggle("One-shot: auto-pause after firing", isOn: $watcher.cooldown.isOneShot)
                    .toggleStyle(.switch)
                    .controlSize(.small)

                VStack(alignment: .leading, spacing: 3) {
                    Toggle(
                        "Mute while target window is frontmost",
                        isOn: $watcher.suppressWhenFrontmost
                    )
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .disabled(watcher.target.mode != .window)

                    Text(
                        watcher.target.mode == .window
                            ? "Skip alerts when you are already looking at the watched window."
                            : "Applies to Window-Locked watchers."
                    )
                    .font(.system(size: 10))
                    .foregroundStyle(.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
                }

                Text("Cooldown is measured from the last trigger. Debounce requires the condition to remain true across consecutive polls.")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var consecutiveMatchesBinding: Binding<Int> {
        Binding(
            get: { min(max(watcher.requiredConsecutiveMatches, 1), 20) },
            set: { watcher.requiredConsecutiveMatches = min(max($0, 1), 20) }
        )
    }

    private var cooldownSecondsBinding: Binding<Double> {
        Binding(
            get: { max(watcher.cooldown.seconds, 0) },
            set: { watcher.cooldown.seconds = max($0, 0) }
        )
    }

    private func addRule(_ kind: TriggerRule.Kind) {
        var updated = watcher
        updated.rules.append(
            TriggerRule(condition: TriggerRule.Condition.defaultCondition(for: kind))
        )
        watcher = updated
    }

    private func deleteRule(_ ruleID: UUID) {
        var updated = watcher
        updated.rules.removeAll(where: { $0.id == ruleID })
        watcher = updated
    }

    private func applyPreset(_ preset: RulePreset) {
        var updated = watcher
        updated.rules = preset.makeRules()
        updated.matchMode = .any
        watcher = updated
    }
}

private enum RulePreset: String, CaseIterable, Identifiable {
    case buildFinishedOrError
    case downloadComplete
    case queuePosition
    case textChanged
    case buildStreamStalled

    var id: String {
        rawValue
    }

    var title: String {
        switch self {
        case .buildFinishedOrError:
            return "Terminal — Build Finished / Error"
        case .downloadComplete:
            return "Download — 100%"
        case .queuePosition:
            return "Queue — Position Below 10"
        case .textChanged:
            return "Any Text Change"
        case .buildStreamStalled:
            return "Build / Stream Stalled (60s)"
        }
    }

    func makeRules() -> [TriggerRule] {
        switch self {
        case .buildFinishedOrError:
            return [
                TriggerRule(condition: .contains(.init(
                    text: "BUILD SUCCEEDED",
                    isCaseSensitive: false,
                    ignoresWhitespace: true
                ))),
                TriggerRule(condition: .regex(.init(
                    pattern: "BUILD FAILED|fatal error|error:",
                    isCaseSensitive: false,
                    ignoresWhitespace: false
                )))
            ]
        case .downloadComplete:
            return [
                TriggerRule(condition: .numeric(.init(
                    comparison: .greaterThanOrEqual,
                    target: 100,
                    numberPattern: "([0-9]+(?:[.,][0-9]+)?)\\s*%"
                )))
            ]
        case .queuePosition:
            return [
                TriggerRule(condition: .numeric(.init(
                    comparison: .lessThan,
                    target: 10,
                    numberPattern: "(?i)(?:queue\\s+position|position|queue)[:\\s]+([0-9]+)"
                )))
            ]
        case .textChanged:
            return [
                TriggerRule(condition: .textChange(.init(
                    ignoresWhitespace: true,
                    minimumChangeRatio: 0.01
                )))
            ]
        case .buildStreamStalled:
            return [
                TriggerRule(condition: .inactivity(
                    seconds: 60,
                    ignoresWhitespace: true
                ))
            ]
        }
    }
}

private struct RuleEditorCard: View {
    @Binding var rule: TriggerRule
    let liveText: String
    let previousText: String?
    let unchangedDuration: TimeInterval
    let hasSample: Bool
    let onDelete: () -> Void

    private var liveEvaluation: RuleEvaluation {
        RuleEvaluator().evaluate(
            rule: rule,
            currentText: liveText,
            previousText: previousText,
            unchangedDuration: unchangedDuration
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Toggle("", isOn: $rule.isEnabled)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.mini)

                Picker("Rule type", selection: kindBinding) {
                    ForEach(TriggerRule.Kind.allCases, id: \.self) { kind in
                        Text(kind.displayName).tag(kind)
                    }
                }
                .labelsHidden()
                .frame(width: 150)

                LiveRuleBadge(
                    evaluation: liveEvaluation,
                    hasSample: hasSample,
                    isEnabled: rule.isEnabled
                )

                Spacer()

                Button(role: .destructive, action: onDelete) {
                    Image(systemName: "trash")
                        .font(.system(size: 11))
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .help("Delete rule")
            }

            conditionEditor

            if let failureReason = liveEvaluation.failureReason,
               liveEvaluation.isMatch == false,
               hasSample {
                Text(failureReason)
                    .font(.system(size: 10))
                    .foregroundStyle(.tertiary)
                    .lineLimit(2)
            }
        }
        .padding(13)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(rule.isEnabled ? 0.46 : 0.25))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.065), lineWidth: 1)
        )
        .opacity(rule.isEnabled ? 1 : 0.68)
    }

    private var kindBinding: Binding<TriggerRule.Kind> {
        Binding(
            get: { rule.kind },
            set: { newKind in
                guard newKind != rule.kind else {
                    return
                }
                rule.condition = TriggerRule.Condition.defaultCondition(for: newKind)
            }
        )
    }

    @ViewBuilder
    private var conditionEditor: some View {
        switch rule.condition {
        case .textChange(let initial):
            TextChangeEditor(condition: Binding(
                get: {
                    if case .textChange(let condition) = rule.condition {
                        return condition
                    }
                    return initial
                },
                set: { rule.condition = .textChange($0) }
            ))

        case .contains(let initial):
            ContainsEditor(
                condition: Binding(
                    get: {
                        if case .contains(let condition) = rule.condition {
                            return condition
                        }
                        return initial
                    },
                    set: { rule.condition = .contains($0) }
                ),
                positive: true
            )

        case .notContains(let initial):
            ContainsEditor(
                condition: Binding(
                    get: {
                        if case .notContains(let condition) = rule.condition {
                            return condition
                        }
                        return initial
                    },
                    set: { rule.condition = .notContains($0) }
                ),
                positive: false
            )

        case .regex(let initial):
            RegexEditor(
                condition: Binding(
                    get: {
                        if case .regex(let condition) = rule.condition {
                            return condition
                        }
                        return initial
                    },
                    set: { rule.condition = .regex($0) }
                ),
                capturedGroups: liveEvaluation.capturedGroups
            )

        case .numeric(let initial):
            NumericEditor(condition: Binding(
                get: {
                    if case .numeric(let condition) = rule.condition {
                        return condition
                    }
                    return initial
                },
                set: { rule.condition = .numeric($0) }
            ))

        case .inactivity(let initialSeconds, let initialIgnoresWhitespace):
            InactivityEditor(
                seconds: Binding(
                    get: {
                        if case .inactivity(let seconds, _) = rule.condition {
                            return seconds
                        }
                        return initialSeconds
                    },
                    set: { seconds in
                        rule.condition = .inactivity(
                            seconds: max(1, seconds),
                            ignoresWhitespace: currentInactivityIgnoresWhitespace
                        )
                    }
                ),
                ignoresWhitespace: Binding(
                    get: {
                        if case .inactivity(_, let ignoresWhitespace) = rule.condition {
                            return ignoresWhitespace
                        }
                        return initialIgnoresWhitespace
                    },
                    set: { ignoresWhitespace in
                        rule.condition = .inactivity(
                            seconds: currentInactivitySeconds,
                            ignoresWhitespace: ignoresWhitespace
                        )
                    }
                ),
                unchangedDuration: unchangedDuration
            )
        }
    }

    private var currentInactivitySeconds: Double {
        if case .inactivity(let seconds, _) = rule.condition {
            return seconds
        }
        return 60
    }

    private var currentInactivityIgnoresWhitespace: Bool {
        if case .inactivity(_, let ignoresWhitespace) = rule.condition {
            return ignoresWhitespace
        }
        return true
    }
}

private struct LiveRuleBadge: View {
    let evaluation: RuleEvaluation
    let hasSample: Bool
    let isEnabled: Bool

    var body: some View {
        let label: String
        let color: Color
        let symbol: String

        if !isEnabled {
            label = "Disabled"
            color = .secondary
            symbol = "pause.circle"
        } else if !hasSample {
            label = "No sample"
            color = .secondary
            symbol = "clock"
        } else if evaluation.isMatch {
            label = "Matches"
            color = AppTheme.active
            symbol = "checkmark.circle.fill"
        } else {
            label = "No match"
            color = .secondary
            symbol = "xmark.circle"
        }

        return Label(label, systemImage: symbol)
            .font(.system(size: 9.5, weight: .medium))
            .foregroundStyle(color)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(Capsule().fill(color.opacity(0.1)))
            .help(helpText)
    }

    private var helpText: String {
        if !isEnabled {
            return "This rule is disabled. Turn it on to evaluate it."
        }
        if !hasSample {
            return "Run a force check to test this rule against OCR text."
        }
        if evaluation.isMatch {
            return "This rule matches the current OCR text."
        }
        return evaluation.failureReason ?? "This rule does not match the current OCR text."
    }
}

private struct TextChangeEditor: View {
    @Binding var condition: TriggerRule.TextChangeCondition

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Toggle("Ignore whitespace and line wrapping", isOn: $condition.ignoresWhitespace)
                .toggleStyle(.switch)
                .controlSize(.small)

            HStack(spacing: 10) {
                Text("Minimum change")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                Slider(value: $condition.minimumChangeRatio, in: 0...1)
                Text("\(Int((condition.minimumChangeRatio * 100).rounded()))%")
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .frame(width: 38, alignment: .trailing)
            }

            Text("Raise the threshold to ignore flickering spinners, timestamps, or minor redraws.")
                .font(.system(size: 10))
                .foregroundStyle(.tertiary)
        }
    }
}

private struct ContainsEditor: View {
    @Binding var condition: TriggerRule.ContainsCondition
    let positive: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            TextField(
                positive ? "Text that must appear" : "Text that must be absent",
                text: $condition.text
            )
            .textFieldStyle(.roundedBorder)

            HStack(spacing: 18) {
                Toggle("Case sensitive", isOn: $condition.isCaseSensitive)
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                Toggle("Ignore whitespace", isOn: $condition.ignoresWhitespace)
                    .toggleStyle(.switch)
                    .controlSize(.mini)
            }
            .font(.system(size: 11))
        }
    }
}

private struct RegexEditor: View {
    @Binding var condition: TriggerRule.RegexCondition
    let capturedGroups: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            TextField("Regular expression", text: $condition.pattern)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 11.5, design: .monospaced))

            HStack(spacing: 18) {
                Toggle("Case sensitive", isOn: $condition.isCaseSensitive)
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                Toggle("Ignore whitespace", isOn: $condition.ignoresWhitespace)
                    .toggleStyle(.switch)
                    .controlSize(.mini)
            }
            .font(.system(size: 11))

            if !capturedGroups.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Capture preview")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.secondary)
                    HStack(spacing: 5) {
                        ForEach(Array(capturedGroups.enumerated()), id: \.offset) { index, value in
                            Text("$\(index + 1) = \(value)")
                                .font(.system(size: 10, design: .monospaced))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 3)
                                .background(
                                    RoundedRectangle(cornerRadius: 4)
                                        .fill(AppTheme.accent.opacity(0.1))
                                )
                        }
                    }
                }
            }
        }
    }
}

private struct NumericEditor: View {
    @Binding var condition: TriggerRule.NumericCondition

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 9) {
                Picker("Comparison", selection: $condition.comparison) {
                    ForEach(NumericComparison.allCases, id: \.self) { comparison in
                        Text("\(comparison.displayName) (\(comparison.symbol))")
                            .tag(comparison)
                    }
                }
                .labelsHidden()
                .frame(width: 190)

                Text("Target")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)

                TextField("10", value: $condition.target, format: .number)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 86)
            }

            TextField(
                "Optional number regex, e.g. Queue: ([0-9]+)",
                text: Binding(
                    get: { condition.numberPattern ?? "" },
                    set: {
                        condition.numberPattern = $0.isEmpty ? nil : $0
                    }
                )
            )
            .textFieldStyle(.roundedBorder)
            .font(.system(size: 11.5, design: .monospaced))

            Text("Leave the pattern empty to compare the first number found in the OCR text.")
                .font(.system(size: 10))
                .foregroundStyle(.tertiary)
        }
    }
}

private struct InactivityEditor: View {
    @Binding var seconds: Double
    @Binding var ignoresWhitespace: Bool
    let unchangedDuration: TimeInterval

    private let quickValues: [Double] = [30, 60, 300]

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 8) {
                Text("Unchanged for")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)

                TextField("60", value: $seconds, format: .number)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 76)

                Text("seconds")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)

                ForEach(quickValues, id: \.self) { value in
                    Button("\(Int(value))s") {
                        seconds = value
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                }
            }

            Toggle("Ignore whitespace and line wrapping", isOn: $ignoresWhitespace)
                .toggleStyle(.switch)
                .controlSize(.mini)

            HStack(spacing: 5) {
                Image(systemName: "timer")
                    .font(.system(size: 9.5))
                Text("Currently unchanged for \(formatDuration(unchangedDuration))s")
                    .font(.system(size: 10, design: .monospaced))
            }
            .foregroundStyle(.tertiary)

            Text("Fires when the recognized text stays identical for at least this long. Useful for catching a stalled build, frozen stream, or stuck queue.")
                .font(.system(size: 10))
                .foregroundStyle(.tertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func formatDuration(_ value: TimeInterval) -> String {
        String(format: "%.0f", max(0, value))
    }
}

private extension TriggerRule.Condition {
    static func defaultCondition(for kind: TriggerRule.Kind) -> TriggerRule.Condition {
        switch kind {
        case .textChange:
            return .textChange(.init())
        case .contains:
            return .contains(.init(text: ""))
        case .notContains:
            return .notContains(.init(text: ""))
        case .regex:
            return .regex(.init(pattern: ""))
        case .numeric:
            return .numeric(.init(comparison: .lessThan, target: 10))
        case .inactivity:
            return .inactivity(seconds: 60, ignoresWhitespace: true)
        }
    }
}
