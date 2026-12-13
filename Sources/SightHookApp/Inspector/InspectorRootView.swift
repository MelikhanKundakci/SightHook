import AppKit
import SightHookCore
import SwiftUI

struct InspectorRootView: View {
    @ObservedObject var state: AppState

    var body: some View {
        NavigationSplitView {
            sidebar
                .navigationSplitViewColumnWidth(min: 210, ideal: 238, max: 300)
        } detail: {
            detail
        }
        .navigationSplitViewStyle(.balanced)
        .toolbar {
            ToolbarItemGroup {
                Button {
                    state.importWatchers()
                } label: {
                    Label("Import…", systemImage: "square.and.arrow.down")
                }
                .help("Import watchers from a JSON file")

                Button {
                    state.exportWatchers(state.watchers)
                } label: {
                    Label("Export All…", systemImage: "square.and.arrow.up")
                }
                .disabled(state.watchers.isEmpty)
                .help("Export every watcher to a JSON file")

                Button {
                    if let selectedWatcherID = state.selectedWatcherID {
                        state.duplicateWatcher(id: selectedWatcherID)
                    }
                } label: {
                    Label("Duplicate", systemImage: "plus.square.on.square")
                }
                .disabled(state.selectedWatcherID == nil)
                .help("Duplicate the selected watcher")
            }
        }
        .frame(minWidth: 900, minHeight: 600)
    }

    private var sidebar: some View {
        VStack(spacing: 0) {
            if let loadErrorMessage = state.loadErrorMessage {
                sidebarError(
                    message: loadErrorMessage,
                    dismiss: state.clearLoadError
                )
            }

            if let saveErrorMessage = state.saveErrorMessage {
                sidebarError(
                    message: saveErrorMessage,
                    dismiss: state.clearSaveError
                )
            }

            List(selection: $state.selectedWatcherID) {
                Section("Watchers") {
                    ForEach(state.watchers) { watcher in
                        sidebarRow(watcher)
                            .tag(watcher.id)
                    }
                }
            }
            .listStyle(.sidebar)

            Divider()

            HStack(spacing: 8) {
                Button {
                    state.requestNewWatcher()
                } label: {
                    Label("New Watcher", systemImage: "plus")
                }
                .buttonStyle(.plain)
                .foregroundStyle(AppTheme.accent)

                Spacer()

                Button {
                    state.openSettings()
                } label: {
                    Image(systemName: "gearshape")
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .help("Settings")
            }
            .font(.system(size: 11, weight: .medium))
            .padding(10)
        }
    }

    private func sidebarRow(_ watcher: Watcher) -> some View {
        let display = state.displayState(for: watcher.id)
        let status = state.effectiveStatus(for: watcher)

        return HStack(spacing: 8) {
            StatusDotView(status: status, size: 7)
            AppIconView(image: display.appIcon, size: 20)

            VStack(alignment: .leading, spacing: 1) {
                Text(watcher.name)
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(1)
                Text(sidebarTargetLabel(for: watcher))
                    .font(.system(size: 9.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 0)

            if display.warning != nil {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 9))
                    .foregroundStyle(AppTheme.warning)
                    .help(display.warning?.message ?? "")
            }
        }
        .padding(.vertical, 2)
        .contextMenu {
            Button("Duplicate") {
                state.duplicateWatcher(id: watcher.id)
            }

            Button("Export Watcher…") {
                state.exportWatchers([watcher])
            }

            Button("Export All…") {
                state.exportWatchers(state.watchers)
            }
            .disabled(state.watchers.isEmpty)

            Button("Import…") {
                state.importWatchers()
            }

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
        }
    }

    @ViewBuilder
    private var detail: some View {
        if let selectedWatcherID = state.selectedWatcherID,
           state.watcher(id: selectedWatcherID) != nil,
           let watcherBinding = state.binding(for: selectedWatcherID) {
            WatcherDetailView(
                state: state,
                watcherID: selectedWatcherID,
                watcher: watcherBinding
            )
            .id(selectedWatcherID)
        } else {
            ContentUnavailableView {
                Label(
                    state.watchers.isEmpty ? "No Watchers Yet" : "Select a Watcher",
                    systemImage: "viewfinder"
                )
            } description: {
                Text(
                    state.watchers.isEmpty
                        ? "Create your first watcher by selecting a window region."
                        : "Choose a watcher from the sidebar to inspect its preview, rules, actions, and event log."
                )
            } actions: {
                Button {
                    state.requestNewWatcher()
                } label: {
                    Label("New Watcher", systemImage: "plus")
                }
                .buttonStyle(.borderedProminent)
                .tint(AppTheme.accent)
            }
        }
    }

    private func sidebarTargetLabel(for watcher: Watcher) -> String {
        if let window = watcher.target.window {
            return "\(window.applicationName) · \(window.windowTitle)"
        }
        if let region = watcher.target.fixedRegion {
            return region.displayName ?? "Fixed Screen Region"
        }
        return "Unknown target"
    }

    private func sidebarError(
        message: String,
        dismiss: @escaping () -> Void
    ) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.red)
                .font(.system(size: 10))
            Text(message)
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 2)
            Button(action: dismiss) {
                Image(systemName: "xmark")
                    .font(.system(size: 8, weight: .bold))
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
        }
        .padding(8)
        .background(Color.red.opacity(0.07))
    }
}
