import AppKit
import SightHookCore
import SwiftUI

struct ActionsEditorView: View {
    @Binding var watcher: Watcher
    var isTestingActions = false
    var testActionsMessage: String?
    var onTestActions: (() -> Void)?
    var notificationPermissionStatus: NotificationPermissionStatus = .authorized
    var onAllowNotifications: (() -> Void)?
    var onOpenNotificationSettings: (() -> Void)?
    var onRecheckNotifications: (() -> Void)?

    @State private var copiedVariable: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                header
                notificationCard
                soundCard
                shellCard
                webhookCard
            }
            .padding(18)
        }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Actions")
                    .font(.system(size: 15, weight: .semibold))
                Text("All enabled actions run concurrently when the trigger fires. One failure does not stop the others.")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 8)

            if let testActionsMessage {
                Text(testActionsMessage)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .transition(.opacity)
            }

            Button {
                onTestActions?()
            } label: {
                if isTestingActions {
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.mini)
                        Text("Testing…")
                    }
                } else {
                    Label("Test Actions", systemImage: "flask")
                }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(onTestActions == nil || isTestingActions)
            .help("Run every enabled action once with the latest OCR text. Cooldown and trigger history are untouched.")
        }
        .padding(.horizontal, 2)
        .animation(.easeInOut(duration: 0.15), value: isTestingActions)
    }

    private var notificationCard: some View {
        InspectorCard(title: "Notification", systemImage: "bell.badge") {
            Toggle(
                "Show a native macOS notification",
                isOn: enabledBinding(for: .notification)
            )
            .toggleStyle(.switch)
            .controlSize(.small)

            if actionEnabled(.notification) {
                Text("Displays the watcher name and matched text. Clicking the notification activates the target application when its bundle ID or process is available.")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                notificationPermissionBanner
            }
        }
    }

    @ViewBuilder
    private var notificationPermissionBanner: some View {
        switch notificationPermissionStatus {
        case .notDetermined:
            permissionBanner(
                message: "Notifications have not been allowed yet. macOS asks for permission the first time an alert fires."
            ) {
                Button("Allow Notifications") {
                    onAllowNotifications?()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

        case .denied:
            permissionBanner(
                message: "Notifications are disabled for SightHook in System Settings → Notifications."
            ) {
                Button("Open Notification Settings") {
                    onOpenNotificationSettings?()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button("Recheck") {
                    onRecheckNotifications?()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

        case .authorized, .unavailable:
            EmptyView()
        }
    }

    private func permissionBanner<Actions: View>(
        message: String,
        @ViewBuilder actions: () -> Actions
    ) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(AppTheme.warning)
                .font(.system(size: 11))

            Text(message)
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 4)

            HStack(spacing: 6) {
                actions()
            }
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(AppTheme.warning.opacity(0.11))
        )
    }

    private var soundCard: some View {
        InspectorCard(title: "System Sound", systemImage: "speaker.wave.2") {
            Toggle(
                "Play a system sound",
                isOn: enabledBinding(for: .sound)
            )
            .toggleStyle(.switch)
            .controlSize(.small)

            if actionEnabled(.sound) {
                HStack(spacing: 10) {
                    Picker("Sound", selection: soundNameBinding) {
                        ForEach(SystemSoundCatalog.names, id: \.self) { name in
                            Text(name).tag(name)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 180)

                    Button {
                        previewSound()
                    } label: {
                        Label("Preview", systemImage: "play.circle")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }
        }
    }

    private var shellCard: some View {
        InspectorCard(title: "Shell Command", systemImage: "terminal") {
            Toggle(
                "Run a local command",
                isOn: enabledBinding(for: .shell)
            )
            .toggleStyle(.switch)
            .controlSize(.small)

            if actionEnabled(.shell) {
                VStack(alignment: .leading, spacing: 9) {
                    ShellCommandEditor(text: shellCommandBinding)
                        .frame(minHeight: 104, maxHeight: 150)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(Color(nsColor: .textBackgroundColor).opacity(0.7))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
                        )

                    HStack(spacing: 8) {
                        Text("Timeout")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                        TextField(
                            "15",
                            value: shellTimeoutBinding,
                            format: .number
                        )
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 70)
                        Text("seconds (1–600; SIGTERM, then SIGKILL)")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.tertiary)
                    }

                    DisclosureGroup("SIGHTHOOK_* environment variables") {
                        environmentReference
                    }
                    .font(.system(size: 11))

                    Text("Executed as /bin/zsh -c with an enriched PATH. OCR text and match data are passed only through environment variables, never inserted into the command.")
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private var webhookCard: some View {
        InspectorCard(title: "HTTP Webhook", systemImage: "network") {
            Toggle(
                "Send a JSON POST",
                isOn: enabledBinding(for: .webhook)
            )
            .toggleStyle(.switch)
            .controlSize(.small)

            if actionEnabled(.webhook) {
                VStack(alignment: .leading, spacing: 9) {
                    HStack(spacing: 8) {
                        TextField(
                            "https://example.com/hook",
                            text: webhookURLBinding
                        )
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 11.5, design: .monospaced))

                        if !webhookURLText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            Image(
                                systemName: webhookURLIsValid
                                    ? "checkmark.circle.fill"
                                    : "exclamationmark.triangle.fill"
                            )
                            .foregroundStyle(webhookURLIsValid ? AppTheme.active : .red)
                            .help(
                                webhookURLIsValid
                                    ? "Valid webhook URL"
                                    : "The URL must start with http:// or https:// and include a host."
                            )
                        }
                    }

                    if !webhookURLText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                       !webhookURLIsValid {
                        Text("Enter a full http:// or https:// URL with a host.")
                            .font(.system(size: 10))
                            .foregroundStyle(.red)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    HStack(spacing: 8) {
                        Text("Timeout")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                        TextField(
                            "15",
                            value: webhookTimeoutBinding,
                            format: .number
                        )
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 70)
                        Text("seconds (1–600)")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.tertiary)
                    }

                    HStack(spacing: 8) {
                        Text("Payload Format")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                        Picker("Payload Format", selection: webhookPayloadFormatBinding) {
                            ForEach(WebhookPayloadFormat.allCases, id: \.self) { format in
                                Text(format.displayName).tag(format)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 150)
                        Spacer(minLength: 0)
                    }

                    Text(payloadFormatHint)
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                        .fixedSize(horizontal: false, vertical: true)

                    Divider()

                    HStack(spacing: 8) {
                        Text("Custom Headers")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text("Content-Type is set automatically")
                            .font(.system(size: 9.5))
                            .foregroundStyle(.tertiary)
                    }

                    WebhookHeadersEditor(headers: webhookHeadersBinding)

                    Text("POST · ISO-8601 timestamp. HTTP status and a truncated response are recorded in the event log.")
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private var payloadFormatHint: String {
        switch webhookConfiguration.payloadFormat {
        case .generic:
            return "Sends the full camelCase JSON payload: watcher, application, window, OCR text, match, captures, and timestamp."
        case .discord:
            return "Sends {\"content\": \"**Watcher**\\nmatched text\"}, truncated to Discord's 2,000-character limit. Paste a Discord webhook URL."
        case .slack:
            return "Sends {\"text\": \"*Watcher*: matched text\"} for a Slack incoming webhook."
        case .ntfy:
            return "Sends the matched text as a plain-text body with a Title header. Use a topic URL such as https://ntfy.sh/my-topic."
        }
    }

    private var environmentReference: some View {
        VStack(alignment: .leading, spacing: 5) {
            ForEach(ShellEnvironmentVariable.all) { variable in
                Button {
                    let pasteboard = NSPasteboard.general
                    pasteboard.clearContents()
                    pasteboard.setString(variable.name, forType: .string)
                    copiedVariable = variable.name
                } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(variable.name)
                            .font(.system(size: 10.2, design: .monospaced))
                            .foregroundStyle(.primary)
                            .frame(width: 190, alignment: .leading)

                        Text(variable.description)
                            .font(.system(size: 10.2))
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)

                        Image(
                            systemName: copiedVariable == variable.name
                                ? "checkmark"
                                : "doc.on.doc"
                        )
                        .font(.system(size: 9))
                        .foregroundStyle(
                            copiedVariable == variable.name
                                ? AppTheme.active
                                : Color.secondary
                        )
                    }
                    .padding(.vertical, 3)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Copy \(variable.name)")
            }
        }
        .padding(.top, 4)
    }

    private func actionEnabled(_ kind: ActionConfig.Kind) -> Bool {
        watcher.actions.first(where: { $0.kind == kind })?.isEnabled ?? false
    }

    private func enabledBinding(for kind: ActionConfig.Kind) -> Binding<Bool> {
        Binding(
            get: { actionEnabled(kind) },
            set: { enabled in
                var updated = watcher
                if let index = updated.actions.firstIndex(where: { $0.kind == kind }) {
                    updated.actions[index].isEnabled = enabled
                } else if enabled {
                    updated.actions.append(Self.defaultAction(for: kind))
                }
                watcher = updated
            }
        )
    }

    private var soundConfiguration: ActionConfig.SoundConfiguration {
        for action in watcher.actions where action.kind == .sound {
            if case .sound(let configuration) = action.configuration {
                return configuration
            }
        }
        return ActionConfig.SoundConfiguration()
    }

    private var soundNameBinding: Binding<String> {
        Binding(
            get: { soundConfiguration.name },
            set: { name in
                mutateAction(.sound) { configuration in
                    guard case .sound(var sound) = configuration else {
                        return
                    }
                    sound.name = name
                    configuration = .sound(sound)
                }
            }
        )
    }

    private var shellConfiguration: ActionConfig.ShellConfiguration {
        for action in watcher.actions where action.kind == .shell {
            if case .shell(let configuration) = action.configuration {
                return configuration
            }
        }
        return ActionConfig.ShellConfiguration()
    }

    private var shellCommandBinding: Binding<String> {
        Binding(
            get: { shellConfiguration.command },
            set: { command in
                mutateAction(.shell) { configuration in
                    guard case .shell(var shell) = configuration else {
                        return
                    }
                    shell.command = command
                    configuration = .shell(shell)
                }
            }
        )
    }

    private var shellTimeoutBinding: Binding<Double> {
        Binding(
            get: { shellConfiguration.timeout },
            set: { timeout in
                mutateAction(.shell) { configuration in
                    guard case .shell(var shell) = configuration else {
                        return
                    }
                    shell.timeout = min(max(timeout, 1), 600)
                    configuration = .shell(shell)
                }
            }
        )
    }

    private var webhookConfiguration: ActionConfig.WebhookConfiguration {
        for action in watcher.actions where action.kind == .webhook {
            if case .webhook(let configuration) = action.configuration {
                return configuration
            }
        }
        return ActionConfig.WebhookConfiguration()
    }

    private var webhookURLText: String {
        webhookConfiguration.urlString
    }

    private var webhookURLIsValid: Bool {
        WebhookAction.validatedURL(webhookConfiguration.urlString) != nil
    }

    private var webhookURLBinding: Binding<String> {
        Binding(
            get: { webhookConfiguration.urlString },
            set: { url in
                mutateAction(.webhook) { configuration in
                    guard case .webhook(var webhook) = configuration else {
                        return
                    }
                    webhook.urlString = url
                    configuration = .webhook(webhook)
                }
            }
        )
    }

    private var webhookTimeoutBinding: Binding<Double> {
        Binding(
            get: { webhookConfiguration.timeout },
            set: { timeout in
                mutateAction(.webhook) { configuration in
                    guard case .webhook(var webhook) = configuration else {
                        return
                    }
                    webhook.timeout = min(max(timeout, 1), 600)
                    configuration = .webhook(webhook)
                }
            }
        )
    }

    private var webhookPayloadFormatBinding: Binding<WebhookPayloadFormat> {
        Binding(
            get: { webhookConfiguration.payloadFormat },
            set: { format in
                mutateAction(.webhook) { configuration in
                    guard case .webhook(var webhook) = configuration else {
                        return
                    }
                    webhook.payloadFormat = format
                    configuration = .webhook(webhook)
                }
            }
        )
    }

    private var webhookHeadersBinding: Binding<[String: String]> {
        Binding(
            get: { webhookConfiguration.additionalHeaders },
            set: { headers in
                mutateAction(.webhook) { configuration in
                    guard case .webhook(var webhook) = configuration else {
                        return
                    }
                    webhook.additionalHeaders = headers
                    configuration = .webhook(webhook)
                }
            }
        )
    }

    private func mutateAction(
        _ kind: ActionConfig.Kind,
        _ mutation: (inout ActionConfig.Configuration) -> Void
    ) {
        var updated = watcher
        if let index = updated.actions.firstIndex(where: { $0.kind == kind }) {
            mutation(&updated.actions[index].configuration)
        } else {
            var action = Self.defaultAction(for: kind)
            action.isEnabled = true
            mutation(&action.configuration)
            updated.actions.append(action)
        }
        watcher = updated
    }

    private func previewSound() {
        let name = soundConfiguration.name
        Task {
            try? await SystemSoundPlayer().play(named: name)
        }
    }

    private static func defaultAction(for kind: ActionConfig.Kind) -> ActionConfig {
        switch kind {
        case .notification:
            return ActionConfig(configuration: .notification(.init()))
        case .sound:
            return ActionConfig(configuration: .sound(.init()))
        case .shell:
            return ActionConfig(configuration: .shell(.init()))
        case .webhook:
            return ActionConfig(configuration: .webhook(.init()))
        }
    }
}

private struct HeaderRow: Identifiable, Equatable {
    let id: UUID
    var key: String
    var value: String
}

private struct WebhookHeadersEditor: View {
    @Binding var headers: [String: String]
    @State private var rows: [HeaderRow] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if rows.isEmpty {
                Text("No custom headers. Add Authorization, X-Api-Key, or other fields your endpoint requires.")
                    .font(.system(size: 10))
                    .foregroundStyle(.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            ForEach($rows) { $row in
                HStack(spacing: 6) {
                    TextField("Header", text: $row.key)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 10.5, design: .monospaced))
                        .frame(width: 150)

                    TextField("Value", text: $row.value)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 10.5, design: .monospaced))

                    Button {
                        remove(row.id)
                    } label: {
                        Image(systemName: "minus.circle")
                            .font(.system(size: 11))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .help("Remove header")
                }
            }

            Button {
                rows.append(HeaderRow(id: UUID(), key: "", value: ""))
            } label: {
                Label("Add Header", systemImage: "plus")
                    .font(.system(size: 10.5))
            }
            .buttonStyle(.borderless)
            .controlSize(.small)
        }
        .onAppear(perform: loadRows)
        .onChange(of: rows) { _, updated in
            commit(updated)
        }
    }

    private func loadRows() {
        rows = headers
            .map { HeaderRow(id: UUID(), key: $0.key, value: $0.value) }
            .sorted { $0.key.localizedCaseInsensitiveCompare($1.key) == .orderedAscending }
    }

    private func remove(_ id: UUID) {
        rows.removeAll { $0.id == id }
    }

    private func commit(_ updated: [HeaderRow]) {
        var dictionary: [String: String] = [:]
        for row in updated {
            let key = row.key.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !key.isEmpty else {
                continue
            }
            dictionary[key] = row.value
        }
        if dictionary != headers {
            headers = dictionary
        }
    }
}

private struct ShellEnvironmentVariable: Identifiable {
    let name: String
    let description: String

    var id: String {
        name
    }

    static let all: [ShellEnvironmentVariable] = [
        .init(name: ShellAction.watcherNameKey, description: "Watcher name"),
        .init(name: ShellAction.appNameKey, description: "Owning application"),
        .init(name: ShellAction.windowTitleKey, description: "Target window title"),
        .init(name: ShellAction.textKey, description: "Current OCR text"),
        .init(name: ShellAction.previousTextKey, description: "Previous OCR text"),
        .init(name: ShellAction.matchKey, description: "Matched text or capture"),
        .init(
            name: ShellAction.matchGroupKeyPrefix + "1..N",
            description: "Regex capture groups ($1, $2, …)"
        ),
        .init(name: ShellAction.timestampKey, description: "ISO-8601 trigger time")
    ]
}

/// A plain-text code editor backed by `NSTextView` so shell commands never pick
/// up smart quotes, dashes, or spell-checking substitutions.
private struct ShellCommandEditor: NSViewRepresentable {
    @Binding var text: String

    func makeCoordinator() -> Coordinator {
        Coordinator(text: $text)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder

        let initialWidth = max(1, scrollView.contentSize.width)
        let textView = NSTextView(
            frame: NSRect(x: 0, y: 0, width: initialWidth, height: 1)
        )
        textView.isRichText = false
        textView.allowsUndo = true
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isContinuousSpellCheckingEnabled = false
        textView.isGrammarCheckingEnabled = false
        textView.drawsBackground = false
        textView.font = NSFont.monospacedSystemFont(ofSize: 11.5, weight: .regular)
        textView.textColor = .labelColor
        textView.textContainerInset = NSSize(width: 8, height: 7)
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
        textView.delegate = context.coordinator
        textView.string = text

        scrollView.documentView = textView
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let textView = scrollView.documentView as? NSTextView else {
            return
        }

        if textView.string != text {
            textView.string = text
        }

        let width = scrollView.contentSize.width
        if width > 0,
           abs((textView.textContainer?.containerSize.width ?? 0) - width) > 0.5 {
            textView.textContainer?.containerSize = NSSize(
                width: width,
                height: CGFloat.greatestFiniteMagnitude
            )
        }
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        private let text: Binding<String>

        init(text: Binding<String>) {
            self.text = text
        }

        func textDidChange(_ notification: Notification) {
            guard let textView = notification.object as? NSTextView else {
                return
            }
            text.wrappedValue = textView.string
        }
    }
}
