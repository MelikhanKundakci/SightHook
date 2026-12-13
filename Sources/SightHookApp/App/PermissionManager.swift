@preconcurrency import ScreenCaptureKit
import AppKit
import CoreGraphics
import SightHookCore
import UserNotifications

enum NotificationPermissionStatus: Equatable, Sendable {
    case authorized
    case notDetermined
    case denied
    case unavailable
}

enum PermissionManager {
    static var hasScreenRecordingPermission: Bool {
        CGPreflightScreenCaptureAccess()
    }

    /// `CGPreflightScreenCaptureAccess()` can keep returning a cached `false`
    /// after the user grants access on macOS 14/15. A live ScreenCaptureKit
    /// probe forces the actual shareable-content check so Recheck works.
    static func checkScreenRecordingPermissionLive() async -> Bool {
        if CGPreflightScreenCaptureAccess() {
            return true
        }

        do {
            _ = try await SCShareableContent.excludingDesktopWindows(
                false,
                onScreenWindowsOnly: true
            )
            return true
        } catch {
            return false
        }
    }

    @MainActor
    static func requestScreenRecordingPermission() -> Bool {
        CGRequestScreenCaptureAccess()
    }

    @MainActor
    static func openScreenRecordingSettings() {
        let settingsURL = URL(
            string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture"
        )
        if let settingsURL {
            NSWorkspace.shared.open(settingsURL)
        }
    }

    static func notificationPermissionStatus() async -> NotificationPermissionStatus {
        guard UserNotificationDelivery.isAvailableInCurrentProcess else {
            return .unavailable
        }

        let settings = await UNUserNotificationCenter.current().notificationSettings()
        switch settings.authorizationStatus {
        case .authorized, .provisional, .ephemeral:
            return .authorized
        case .denied:
            return .denied
        case .notDetermined:
            return .notDetermined
        @unknown default:
            return .notDetermined
        }
    }

    static func requestNotificationPermission() async -> NotificationPermissionStatus {
        guard UserNotificationDelivery.isAvailableInCurrentProcess else {
            return .unavailable
        }

        do {
            let granted = try await UNUserNotificationCenter.current()
                .requestAuthorization(options: [.alert, .sound])
            if granted {
                return .authorized
            }
            let status = await notificationPermissionStatus()
            return status == .authorized ? .authorized : .denied
        } catch {
            return await notificationPermissionStatus()
        }
    }

    @MainActor
    static func openNotificationSettings() {
        let candidates = [
            "x-apple.systempreferences:com.apple.Notifications-Settings.extension",
            "x-apple.systempreferences:com.apple.preference.notifications"
        ]

        for candidate in candidates {
            guard let url = URL(string: candidate) else {
                continue
            }
            if NSWorkspace.shared.open(url) {
                return
            }
        }
    }
}
