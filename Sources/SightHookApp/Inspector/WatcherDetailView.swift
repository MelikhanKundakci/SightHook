import AppKit
import SightHookCore
import SwiftUI

private enum InspectorSection: String, CaseIterable, Identifiable {
    case preview
    case rules
    case actions
    case events

    var id: String {
        rawValue
    }

    var title: String {
        switch self {
        case .preview:
            return "Preview"
        case .rules:
            return "Rules"
        case .actions:
            return "Actions"
        case .events:
            return "Events"
        }
    }
}

struct WatcherDetailView: View {
    @ObservedObject var state: AppState
    let watcherID: UUID
    @Binding var watcher: Watcher

    @State private var section: InspectorSection = .preview
    @State private var confirmDelete = false

    private var display: WatcherDisplayState {
        state.displayState(for: watcherID)
    }

    private var isEffectivelyPaused: Bool {
        !watcher.isEnabled
            || display.isAutoPaused
            || state.isGloballyPaused
            || watcher.isSnoozed()
    }

    private var isLocallyPaused: Bool {
        !watcher.isEnabled || display.isAutoPaused || watcher.isSnoozed()
    }

    var body: some View {
        VStack(spacing: 0) {
            header
                .padding(18)

            if let warning = display.warning {
                InspectorErrorBanner(
                    message: warning.message,
                    actionTitle: warning.isPermissionIssue ? "Open Settings" : nil,
                    action: warning.isPermissionIssue
                        ? { state.openScreenRecordingSettings() }
                        : nil
                )
                .padding(.horizontal, 18)
                .padding(.bottom, 10)
            }

            if state.isGloballyPaused {
                globalPausedBanner
                    .padding(.horizontal, 18)
                    .padding(.bottom, 10)
            }

            if display.isAutoPaused, !state.isGloballyPaused {
                autoPausedBanner
                    .padding(.horizontal, 18)
                    .padding(.bottom, 10)
            }

            Divider()

            HStack {
                Picker("Inspector section", selection: $section) {
                    ForEach(InspectorSection.allCases) { section in
                        Text(section.title).tag(section)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(maxWidth: 430)

                Spacer()
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 10)

            Divider()

            sectionContent
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .navigationTitle(watcher.name)
        .confirmationDialog(
            "Delete “\(watcher.name)”?",
            isPresented: $confirmDelete,
            titleVisibility: .visible
        ) {
            Button("Delete Watcher", role: .destructive) {
                state.deleteWatcher(watcherID)
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The watcher configuration will be removed. Trigger history in this window is discarded.")
        }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 13) {
            AppIconView(image: display.appIcon, size: 38)

            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    TextField("Watcher name", text: $watcher.name)
                        .textFieldStyle(.plain)
                        .font(.system(size: 20, weight: .semibold))
                        .frame(maxWidth: 560, alignment: .leading)

                    Spacer(minLength: 8)

                    Button(role: .destructive) {
                        confirmDelete = true
                    } label: {
                        Image(systemName: "trash")
                            .frame(width: 22, height: 20)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .help("Delete watcher")
                }

                HStack(spacing: 10) {
                    StatusPill(status: state.effectiveStatus(for: watcher))

                    if let snoozedUntil = watcher.snoozedUntil, watcher.isSnoozed() {
                        SnoozeBadge(until: snoozedUntil)
                    }

                    Text(targetLabel)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)

                    Spacer(minLength: 6)

                    Button {
                        state.forceCheck(watcherID)
                    } label: {
                        Label("Force Check", systemImage: "arrow.clockwise")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(!state.canForceCheck(watcher))

                    Button {
                        state.reselectRegion(for: watcherID)
                    } label: {
                        Label("Re-select Region", systemImage: "viewfinder")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Menu {
                        Button("15 minutes") {
                            state.snoozeWatcher(id: watcherID, minutes: 15)
                        }
                        Button("30 minutes") {
                            state.snoozeWatcher(id: watcherID, minutes: 30)
                        }
                        Button("1 hour") {
                            state.snoozeWatcher(id: watcherID, minutes: 60)
                        }
                        if watcher.isSnoozed() {
                            Divider()
                            Button("Resume Now") {
                                state.clearSnooze(id: watcherID)
                            }
                        }
                    } label: {
                        Label("Snooze", systemImage: "bell.slash")
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                    .disabled(state.isGloballyPaused)
                    .help("Temporarily pause alerts, then resume automatically")

                    Button {
                        state.toggleWatcherActive(watcherID)
                    } label: {
                        Label(
                            isEffectivelyPaused ? "Resume" : "Pause",
                            systemImage: isEffectivelyPaused ? "play.fill" : "pause.fill"
                        )
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(state.isGloballyPaused)
                    .help(
                        state.isGloballyPaused
                            ? "Resume all watchers first"
                            : (isLocallyPaused ? "Resume watcher" : "Pause watcher")
                    )
                }
            }
        }
    }

    private var globalPausedBanner: some View {
        HStack(spacing: 8) {
            Image(systemName: "pause.circle.fill")
                .foregroundStyle(.secondary)
            Text("All watchers are paused.")
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
            Spacer()
            Button("Resume All") {
                state.toggleGlobalPause()
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(Color.secondary.opacity(0.08))
        )
    }

    private var autoPausedBanner: some View {
        HStack(spacing: 8) {
            Image(systemName: "bolt.fill")
                .foregroundStyle(AppTheme.triggered)
            Text("One-shot watcher paused after firing.")
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
            Spacer()
            Button("Resume") {
                state.toggleWatcherActive(watcherID)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(AppTheme.triggered.opacity(0.08))
        )
    }

    @ViewBuilder
    private var sectionContent: some View {
        switch section {
        case .preview:
            VStack(spacing: 0) {
                captureSettingsCard
                    .padding(.horizontal, 18)
                    .padding(.top, 14)
                LivePreviewPane(state: state, watcherID: watcherID)
            }
        case .rules:
            RuleBuilderView(state: state, watcher: $watcher)
        case .actions:
            ActionsEditorView(
                watcher: $watcher,
                isTestingActions: display.isTestingActions,
                testActionsMessage: display.testActionsMessage,
                onTestActions: { state.testActions(for: watcherID) },
                notificationPermissionStatus: state.notificationPermissionStatus,
                onAllowNotifications: { state.requestNotificationPermission() },
                onOpenNotificationSettings: { state.openNotificationSettings() },
                onRecheckNotifications: { state.refreshNotificationPermission() }
            )
        case .events:
            EventLogView(
                events: display.events,
                onClear: { state.clearEvents(for: watcherID) }
            )
        }
    }

    private var captureSettingsCard: some View {
        InspectorCard(title: "Capture & OCR", systemImage: "camera.viewfinder") {
            VStack(alignment: .leading, spacing: 11) {
                HStack(alignment: .center, spacing: 20) {
                    LabeledContent("Poll interval") {
                        Picker("Poll interval", selection: $watcher.pollingInterval) {
                            ForEach(PollingInterval.allCases) { interval in
                                Text(interval.displayName).tag(interval)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 96)
                    }

                    LabeledContent("OCR accuracy") {
                        Picker("OCR accuracy", selection: $watcher.ocrOptions.accuracy) {
                            ForEach(OCRAccuracy.allCases, id: \.self) { accuracy in
                                Text(accuracy.displayName).tag(accuracy)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                        .frame(width: 168)
                    }

                    Spacer(minLength: 0)
                }

                VStack(alignment: .leading, spacing: 7) {
                    Toggle(
                        "High-contrast grayscale preprocessing",
                        isOn: $watcher.ocrOptions.boostsContrast
                    )
                    Toggle(
                        "Use language correction",
                        isOn: $watcher.ocrOptions.usesLanguageCorrection
                    )
                }
                .toggleStyle(.switch)
                .controlSize(.small)
            }
        }
    }

    private var targetLabel: String {
        if let window = watcher.target.window {
            let appName = display.resolvedWindow?.applicationName
                ?? window.applicationName
            let title = display.resolvedWindow?.title
                ?? window.windowTitle
            return title.isEmpty ? appName : "\(appName) · \(title)"
        }

        if let region = watcher.target.fixedRegion {
            return "Fixed Screen Region · \(region.displayName ?? "Display")"
        }

        return "No target"
    }
}
