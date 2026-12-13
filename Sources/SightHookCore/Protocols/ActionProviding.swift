import Foundation

public struct NotificationPayload: Hashable, Sendable {
    public var title: String
    public var body: String
    public var watcherID: UUID
    public var watcherName: String
    public var targetBundleIdentifier: String?
    public var targetProcessIdentifier: pid_t?
    public var soundName: String?

    public init(
        title: String,
        body: String,
        watcherID: UUID,
        watcherName: String,
        targetBundleIdentifier: String? = nil,
        targetProcessIdentifier: pid_t? = nil,
        soundName: String? = nil
    ) {
        self.title = title
        self.body = body
        self.watcherID = watcherID
        self.watcherName = watcherName
        self.targetBundleIdentifier = targetBundleIdentifier
        self.targetProcessIdentifier = targetProcessIdentifier
        self.soundName = soundName
    }
}

public enum NotificationDeliveryError: Error, LocalizedError, Equatable, Sendable {
    case authorizationDenied
    case notAvailable
    case deliveryFailed(String)

    public var errorDescription: String? {
        switch self {
        case .authorizationDenied:
            return "Notifications are disabled for SightHook in System Settings → Notifications."
        case .notAvailable:
            return "Notifications are only available from the SightHook app bundle."
        case .deliveryFailed(let reason):
            return "Notification delivery failed: \(reason)"
        }
    }
}

public protocol NotificationDelivering: Sendable {
    func requestAuthorization() async throws -> Bool
    func deliver(_ payload: NotificationPayload) async throws
}

public enum NotificationUserInfoKey {
    public static let watcherID = "watcherID"
    public static let watcherName = "watcherName"
    public static let targetBundleIdentifier = "targetBundleIdentifier"
    public static let targetProcessIdentifier = "targetProcessIdentifier"
}

public enum SoundPlaybackError: Error, LocalizedError, Equatable, Sendable {
    case soundNotFound(String)
    case playbackFailed(String)

    public var errorDescription: String? {
        switch self {
        case .soundNotFound(let name):
            return "The sound “\(name)” could not be found."
        case .playbackFailed(let reason):
            return "Sound playback failed: \(reason)"
        }
    }
}

public protocol SoundPlaying: Sendable {
    func play(named name: String) async throws
}
