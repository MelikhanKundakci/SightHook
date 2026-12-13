import AppKit
import SightHookCore
import SwiftUI

struct WatcherRowView: View {
    @ObservedObject var state: AppState
    let watcher: Watcher
    @State private var isHovered = false

    private var display: WatcherDisplayState {
        state.displayState(for: watcher.id)
    }

    private var status: WatcherStatus {
        state.effectiveStatus(for: watcher)
    }

    private var isEffectivelyPaused: Bool {
        !watcher.isEnabled
            || display.isAutoPaused
            || state.isGloballyPaused
            || watcher.isSnoozed()
    }

    var body: some View {
        HStack(spacing: 6) {
            Button {
                state.openInspector(selecting: watcher.id)
            } label: {
                HStack(spacing: 9) {
                    StatusDotView(status: status)
                        .help(statusHelp)

                    AppIconView(image: display.appIcon, size: 22)

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(watcher.name)
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(.primary)
                                .lineLimit(1)

                            if let snoozedUntil = watcher.snoozedUntil, watcher.isSnoozed() {
                                SnoozeBadge(until: snoozedUntil, compact: true)
                            }
                        }

                        Text(snippetText)
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(display.warning == nil ? Color.secondary : AppTheme.warning)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .layoutPriority(1)

                    CropThumbnailView(image: display.thumbnail, width: 58, height: 34)
                }
                .padding(.leading, 12)
                .padding(.vertical, 8)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            VStack(spacing: 2) {
                MicroActionButton(
                    systemImage: isEffectivelyPaused ? "play.fill" : "pause.fill",
                    help: state.isGloballyPaused
                        ? "Resume all watchers to use individual controls"
                        : (isEffectivelyPaused ? "Resume watcher" : "Pause watcher"),
                    action: {
                        state.toggleWatcherActive(watcher.id)
                    },
                    isDisabled: state.isGloballyPaused
                )

                if display.isForceChecking {
                    ProgressView()
                        .controlSize(.mini)
                        .frame(width: 22, height: 20)
                } else {
                    MicroActionButton(
                        systemImage: "arrow.clockwise",
                        help: "Force check now",
                        action: {
                            state.forceCheck(watcher.id)
                        },
                        isDisabled: !state.canForceCheck(watcher)
                    )
                }
            }
            .padding(.trailing, 10)
        }
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(Color.primary.opacity(isHovered ? 0.045 : 0))
                .padding(.horizontal, 4)
        )
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.12)) {
                isHovered = hovering
            }
        }
        .contextMenu {
            Button("Open Inspector") {
                state.openInspector(selecting: watcher.id)
            }

            Button("Force Check") {
                state.forceCheck(watcher.id)
            }
            .disabled(!state.canForceCheck(watcher))

            Divider()

            Menu("Snooze") {
                Button("15 minutes") {
                    state.snoozeWatcher(id: watcher.id, minutes: 15)
                }
                Button("30 minutes") {
                    state.snoozeWatcher(id: watcher.id, minutes: 30)
                }
                Button("1 hour") {
                    state.snoozeWatcher(id: watcher.id, minutes: 60)
                }
                if watcher.isSnoozed() {
                    Divider()
                    Button("Resume Now") {
                        state.clearSnooze(id: watcher.id)
                    }
                }
            }

            Button(isEffectivelyPaused ? "Resume Watcher" : "Pause Watcher") {
                state.toggleWatcherActive(watcher.id)
            }
            .disabled(state.isGloballyPaused)
        }
    }

    private var snippetText: String {
        if let warning = display.warning {
            return warning.message
        }

        let snippet = TextNormalizer.snippet(from: display.lastText, maxLength: 180)
        return snippet.isEmpty ? "Waiting for text…" : snippet
    }

    private var statusHelp: String {
        if let warning = display.warning {
            return warning.message
        }
        return AppTheme.statusLabel(for: status)
    }
}
