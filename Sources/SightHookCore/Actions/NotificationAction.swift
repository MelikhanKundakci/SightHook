import Foundation
import UserNotifications

public struct NotificationAction: Sendable {
    /// Notification category that hosts the native "Snooze 15m" action.
    public static let snoozeCategoryIdentifier = "SIGHTHOOK_TRIGGER_ALERT"
    public static let snooze15MinutesActionIdentifier = "SIGHTHOOK_SNOOZE_15M"

    private let deliverer: any NotificationDelivering

    public init(deliverer: any NotificationDelivering = UserNotificationDelivery()) {
        self.deliverer = deliverer
    }

    public func perform(
        actionID: UUID,
        configuration: ActionConfig.NotificationConfiguration,
        context: ActionContext
    ) async -> ActionOutcome {
        let startedAt = Date()
        let payload = makePayload(context: context)

        do {
            try await deliverer.deliver(payload)
            return ActionOutcome(
                actionID: actionID,
                kind: .notification,
                succeeded: true,
                detail: "Notification delivered",
                duration: Date().timeIntervalSince(startedAt)
            )
        } catch {
            return ActionOutcome(
                actionID: actionID,
                kind: .notification,
                succeeded: false,
                detail: "Notification failed",
                duration: Date().timeIntervalSince(startedAt),
                errorMessage: ActionSupport.errorDescription(error)
            )
        }
    }

    public func makePayload(context: ActionContext) -> NotificationPayload {
        let title = context.watcherName.isEmpty ? "SightHook" : context.watcherName
        let matched = context.matchedText?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let source = matched.isEmpty ? context.text : matched
        let snippet = ActionSupport.snippet(source, maxLength: 220)
        let body = snippet.isEmpty ? "Condition matched." : snippet

        return NotificationPayload(
            title: title,
            body: body,
            watcherID: context.watcherID,
            watcherName: context.watcherName,
            targetBundleIdentifier: context.targetBundleIdentifier,
            targetProcessIdentifier: context.targetProcessIdentifier
        )
    }
}

public struct UserNotificationDelivery: NotificationDelivering {
    public static var isAvailableInCurrentProcess: Bool {
        let isApplicationBundle = Bundle.main.bundleURL.pathExtension.lowercased() == "app"
        let isRunningTests = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        return isApplicationBundle && !isRunningTests
    }

    public init() {}

    static func makeUserInfo(for payload: NotificationPayload) -> [AnyHashable: Any] {
        var userInfo: [AnyHashable: Any] = [
            NotificationUserInfoKey.watcherID: payload.watcherID.uuidString,
            NotificationUserInfoKey.watcherName: payload.watcherName
        ]
        if let bundleIdentifier = payload.targetBundleIdentifier, !bundleIdentifier.isEmpty {
            userInfo[NotificationUserInfoKey.targetBundleIdentifier] = bundleIdentifier
        }
        if let processIdentifier = payload.targetProcessIdentifier {
            userInfo[NotificationUserInfoKey.targetProcessIdentifier] = Int(processIdentifier)
        }
        return userInfo
    }

    public func requestAuthorization() async throws -> Bool {
        guard Self.isAvailableInCurrentProcess else {
            throw NotificationDeliveryError.notAvailable
        }

        let center = UNUserNotificationCenter.current()
        do {
            return try await center.requestAuthorization(options: [.alert, .sound])
        } catch {
            throw NotificationDeliveryError.deliveryFailed(error.localizedDescription)
        }
    }

    public func deliver(_ payload: NotificationPayload) async throws {
        guard Self.isAvailableInCurrentProcess else {
            throw NotificationDeliveryError.notAvailable
        }

        let center = UNUserNotificationCenter.current()

        let settings = await center.notificationSettings()
        switch settings.authorizationStatus {
        case .notDetermined:
            let granted = try await requestAuthorization()
            guard granted else {
                throw NotificationDeliveryError.authorizationDenied
            }
        case .denied:
            throw NotificationDeliveryError.authorizationDenied
        case .authorized, .provisional, .ephemeral:
            break
        @unknown default:
            break
        }

        let content = UNMutableNotificationContent()
        content.title = payload.title
        content.body = payload.body
        content.threadIdentifier = payload.watcherID.uuidString
        content.categoryIdentifier = NotificationAction.snoozeCategoryIdentifier

        if let soundName = payload.soundName, !soundName.isEmpty {
            content.sound = UNNotificationSound(
                named: UNNotificationSoundName(soundName)
            )
        }

        content.userInfo = Self.makeUserInfo(for: payload)
        let request = UNNotificationRequest(
            identifier: "\(payload.watcherID.uuidString)-\(UUID().uuidString)",
            content: content,
            trigger: nil
        )

        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            center.add(request) { error in
                if let error {
                    continuation.resume(
                        throwing: NotificationDeliveryError.deliveryFailed(
                            error.localizedDescription
                        )
                    )
                } else {
                    continuation.resume()
                }
            }
        }
    }
}
