import AppKit
import SightHookCore
import SwiftUI

struct MenuBarPopoverView: View {
    @ObservedObject var state: AppState

    var body: some View {
        VStack(spacing: 0) {
            header
                .padding(.horizontal, 14)
                .padding(.vertical, 10)

            Divider().opacity(0.6)

            if !state.hasScreenRecordingPermission {
                permissionBanner
                    .padding(.horizontal, 10)
                    .padding(.top, 10)
            }

            errorBanners

            watcherList

            Divider().opacity(0.6)
            footer
        }
        .frame(width: 360, height: 520)
    }

    private var header: some View {
        HStack(spacing: 9) {
            Image(systemName: "viewfinder.circle.fill")
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(AppTheme.accent)
                .symbolRenderingMode(.hierarchical)

            VStack(alignment: .leading, spacing: 0) {
                Text("SightHook")
                    .font(.system(size: 13, weight: .semibold))
                Text(headerSubtitle)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Button {
                state.openSettings()
            } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 12.5, weight: .medium))
                    .frame(width: 22, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help("Settings")
        }
    }

    private var headerSubtitle: String {
        if state.isGloballyPaused {
            return "All watchers paused"
        }

        if state.watchers.isEmpty {
            return "No watchers configured"
        }

        let active = state.watchers.filter {
            $0.isEnabled && !$0.isAutoPaused && !$0.isSnoozed()
        }.count
        let snoozed = state.watchers.filter { $0.isSnoozed() }.count

        if active == 0, snoozed > 0 {
            return snoozed == 1 ? "1 watcher snoozed" : "\(snoozed) watchers snoozed"
        }
        if snoozed > 0 {
            let enabled = active == 1 ? "1 enabled" : "\(active) enabled"
            return snoozed == 1 ? "\(enabled) · 1 snoozed" : "\(enabled) · \(snoozed) snoozed"
        }
        return active == 1 ? "1 watcher enabled" : "\(active) watchers enabled"
    }

    private var permissionBanner: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(AppTheme.warning)
                    .font(.system(size: 12))

                VStack(alignment: .leading, spacing: 2) {
                    Text("Screen Recording access required")
                        .font(.system(size: 11.5, weight: .semibold))
                    Text("SightHook needs permission to read window content on-device.")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            HStack(spacing: 8) {
                Button("Open Settings") {
                    state.openScreenRecordingSettings()
                }
                .buttonStyle(.borderedProminent)
                .tint(AppTheme.accent)
                .controlSize(.small)

                Button {
                    state.recheckScreenRecordingPermission()
                } label: {
                    Label("Recheck", systemImage: "arrow.clockwise")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(AppTheme.warning.opacity(0.1))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(AppTheme.warning.opacity(0.28), lineWidth: 1)
        )
    }

    @ViewBuilder
    private var errorBanners: some View {
        if let loadErrorMessage = state.loadErrorMessage {
            errorBanner(
                message: loadErrorMessage,
                dismiss: state.clearLoadError
            )
            .padding(.horizontal, 10)
            .padding(.top, 8)
        }

        if let saveErrorMessage = state.saveErrorMessage {
            errorBanner(
                message: saveErrorMessage,
                dismiss: state.clearSaveError
            )
            .padding(.horizontal, 10)
            .padding(.top, 8)
        }
    }

    private func errorBanner(
        message: String,
        dismiss: @escaping () -> Void
    ) -> some View {
        HStack(alignment: .top, spacing: 7) {
            Image(systemName: "exclamationmark.octagon.fill")
                .foregroundStyle(.red)
                .font(.system(size: 11))

            Text(message)
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 4)

            Button(action: dismiss) {
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .bold))
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
        }
        .padding(9)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.red.opacity(0.08))
        )
    }

    @ViewBuilder
    private var watcherList: some View {
        if state.watchers.isEmpty {
            VStack(spacing: 10) {
                Spacer()
                Image(systemName: "viewfinder")
                    .font(.system(size: 30, weight: .light))
                    .foregroundStyle(.tertiary)
                Text("No watchers yet")
                    .font(.system(size: 13, weight: .semibold))
                Text("Select a window region to start watching for text changes.")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 230)
                Button {
                    state.requestNewWatcher()
                } label: {
                    Label("New Watcher", systemImage: "plus")
                }
                .buttonStyle(.borderedProminent)
                .tint(AppTheme.accent)
                .controlSize(.small)
                Spacer()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(20)
        } else {
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(state.watchers) { watcher in
                        WatcherRowView(state: state, watcher: watcher)

                        if watcher.id != state.watchers.last?.id {
                            Divider()
                                .opacity(0.45)
                                .padding(.leading, 30)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.vertical, 4)
        }
    }

    private var footer: some View {
        HStack(spacing: 0) {
            footerButton(
                title: "New",
                systemImage: "plus",
                tint: AppTheme.accent
            ) {
                state.requestNewWatcher()
            }

            footerButton(
                title: state.isGloballyPaused ? "Resume All" : "Pause All",
                systemImage: state.isGloballyPaused ? "play.fill" : "pause.fill"
            ) {
                state.toggleGlobalPause()
            }
            .disabled(state.watchers.isEmpty)

            footerButton(
                title: "Inspector",
                systemImage: "slider.horizontal.3"
            ) {
                state.openInspector()
            }

            footerButton(
                title: "Quit",
                systemImage: "power"
            ) {
                state.quit()
            }
        }
        .frame(height: 54)
        .padding(.horizontal, 6)
    }

    private func footerButton(
        title: String,
        systemImage: String,
        tint: Color = .secondary,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: systemImage)
                    .font(.system(size: 12, weight: .semibold))
                Text(title)
                    .font(.system(size: 9.5, weight: .medium))
                    .lineLimit(1)
            }
            .foregroundStyle(tint)
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(title)
    }
}
