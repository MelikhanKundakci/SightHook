import AppKit
import Combine
import SightHookCore
import SwiftUI

struct SettingsView: View {
    @ObservedObject var preferences: AppPreferences
    @ObservedObject var hotkeyManager: HotkeyManager
    @ObservedObject var state: AppState

    @State private var isRecording = false
    @State private var keyMonitor: Any?

    var body: some View {
        Form {
            Section("Permissions") {
                screenRecordingPermissionRow
                notificationPermissionRow
            }

            Section("Watcher Defaults") {
                Picker(
                    "Default polling interval",
                    selection: $preferences.defaultPollingInterval
                ) {
                    ForEach(PollingInterval.allCases) { interval in
                        Text(interval.displayName).tag(interval)
                    }
                }

                Picker(
                    "Default OCR accuracy",
                    selection: $preferences.defaultOCRAccuracy
                ) {
                    ForEach(OCRAccuracy.allCases, id: \.self) { accuracy in
                        Text(accuracy.displayName).tag(accuracy)
                    }
                }

                Text("Applied when a new watcher is created.")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.tertiary)
            }

            Section("Global Shortcut") {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("New Watcher")
                            .font(.system(size: 12, weight: .medium))
                        Text("Open region selection from anywhere.")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    Button {
                        if isRecording {
                            stopRecording()
                        } else {
                            startRecording()
                        }
                    } label: {
                        Text(
                            isRecording
                                ? "Press shortcut…"
                                : hotkeyManager.shortcut.displayString
                        )
                        .font(.system(size: 12, weight: .medium, design: .monospaced))
                        .frame(minWidth: 92)
                    }
                    .buttonStyle(.bordered)
                    .tint(isRecording ? AppTheme.accent : nil)

                    Button("Reset") {
                        stopRecording()
                        hotkeyManager.resetToDefault()
                    }
                    .buttonStyle(.bordered)
                    .disabled(isRecording)
                }

                if isRecording {
                    Text("Press a key combination with at least one modifier. Escape cancels.")
                        .font(.system(size: 10.5))
                        .foregroundStyle(AppTheme.accent)
                }

                if let registrationError = hotkeyManager.registrationError {
                    Text(registrationError)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Section("Startup") {
                Toggle(
                    "Launch at Login",
                    isOn: Binding(
                        get: { preferences.launchAtLoginEnabled },
                        set: { preferences.setLaunchAtLogin($0) }
                    )
                )
                .toggleStyle(.switch)
                .disabled(preferences.launchAtLoginBusy)

                if preferences.launchAtLoginBusy {
                    ProgressView()
                        .controlSize(.small)
                }

                if let launchError = preferences.launchAtLoginError {
                    Text(launchError)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if let statusHint = preferences.launchAtLoginStatusHint {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(alignment: .top, spacing: 6) {
                            Image(systemName: "info.circle.fill")
                                .foregroundStyle(AppTheme.warning)
                                .font(.system(size: 10.5))
                            Text(statusHint)
                                .font(.system(size: 10.5))
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        if preferences.launchAtLoginRequiresApproval {
                            Button("Open Login Items") {
                                preferences.openLoginItemsSettings()
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                    }
                }

                Text("Uses SMAppService.mainApp. Registration is best supported when SightHook is installed in /Applications.")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.tertiary)
            }

            Section("About") {
                LabeledContent("Version", value: preferences.appVersionDescription)
                LabeledContent("Notification transport", value: "On-device and local")
                Text("SightHook is released under the Mozilla Public License 2.0.")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.tertiary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 540, height: 520)
        .onAppear {
            preferences.refreshLaunchAtLoginStatus()
        }
        .onDisappear {
            stopRecording()
        }
        .onReceive(
            NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)
        ) { _ in
            if isRecording {
                stopRecording()
            }
        }
        .onReceive(
            NotificationCenter.default.publisher(for: NSWindow.willCloseNotification)
        ) { notification in
            guard let window = notification.object as? NSWindow else {
                return
            }
            guard window.windowController is SettingsWindowController
                    || window.title == "SightHook Settings" else {
                return
            }
            if isRecording {
                stopRecording()
            }
        }
    }

    private func startRecording() {
        stopRecording()
        hotkeyManager.suspendRegistration()
        isRecording = true

        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 53 {
                stopRecording()
                return nil
            }

            guard let shortcut = HotkeyManager.Shortcut.from(event: event) else {
                NSSound.beep()
                return nil
            }

            let applied = hotkeyManager.setShortcut(shortcut)
            if !applied {
                NSSound.beep()
            }
            stopRecording()
            return nil
        }
    }

    private func stopRecording() {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
        if isRecording {
            isRecording = false
        }
        hotkeyManager.resumeRegistration()
    }

    private var screenRecordingPermissionRow: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Screen Recording")
                    .font(.system(size: 12, weight: .medium))
                Text("Required to read window content.")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            PermissionStatusBadge(
                text: state.hasScreenRecordingPermission ? "Granted" : "Not granted",
                isPositive: state.hasScreenRecordingPermission
            )

            if !state.hasScreenRecordingPermission {
                Button("Open Settings") {
                    state.openScreenRecordingSettings()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button("Recheck") {
                    state.recheckScreenRecordingPermission()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
    }

    private var notificationPermissionRow: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Notifications")
                    .font(.system(size: 12, weight: .medium))
                Text(notificationPermissionDetail)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer()

            PermissionStatusBadge(
                text: notificationPermissionLabel,
                isPositive: state.notificationPermissionStatus == .authorized
            )

            switch state.notificationPermissionStatus {
            case .notDetermined:
                Button("Allow Notifications") {
                    state.requestNotificationPermission()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button("Recheck") {
                    state.refreshNotificationPermission()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

            case .denied:
                Button("Open Settings") {
                    state.openNotificationSettings()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button("Recheck") {
                    state.refreshNotificationPermission()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

            case .authorized, .unavailable:
                EmptyView()
            }
        }
    }

    private var notificationPermissionLabel: String {
        switch state.notificationPermissionStatus {
        case .authorized:
            return "Allowed"
        case .notDetermined:
            return "Not requested"
        case .denied:
            return "Disabled"
        case .unavailable:
            return "Unavailable"
        }
    }

    private var notificationPermissionDetail: String {
        switch state.notificationPermissionStatus {
        case .authorized:
            return "Alerts can appear as banners."
        case .notDetermined:
            return "SightHook has not asked for permission yet."
        case .denied:
            return "Disabled for SightHook in System Settings → Notifications."
        case .unavailable:
            return "Notifications are unavailable in this build."
        }
    }
}

private struct PermissionStatusBadge: View {
    let text: String
    let isPositive: Bool

    var body: some View {
        let color = isPositive ? AppTheme.active : AppTheme.warning
        HStack(spacing: 5) {
            Circle()
                .fill(color)
                .frame(width: 6, height: 6)
            Text(text)
                .font(.system(size: 10.5, weight: .medium))
        }
        .foregroundStyle(color)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(
            Capsule()
                .fill(color.opacity(0.11))
        )
    }
}
