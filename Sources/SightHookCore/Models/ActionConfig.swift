import Foundation

/// Prebuilt body/header shapes for popular webhook receivers. `.generic` keeps
/// the existing camelCase `WebhookPayload` JSON wire format unchanged.
public enum WebhookPayloadFormat: String, Codable, Hashable, CaseIterable, Sendable {
    case generic
    case discord
    case slack
    case ntfy

    public var displayName: String {
        switch self {
        case .generic:
            return "Generic JSON"
        case .discord:
            return "Discord"
        case .slack:
            return "Slack"
        case .ntfy:
            return "ntfy"
        }
    }
}

/// A side effect performed when a watcher's conditions fire.
public struct ActionConfig: Identifiable, Hashable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Sendable {
        case notification
        case sound
        case shell
        case webhook

        public var displayName: String {
            switch self {
            case .notification:
                return "Notification"
            case .sound:
                return "Sound"
            case .shell:
                return "Shell Command"
            case .webhook:
                return "Webhook"
            }
        }
    }

    public struct NotificationConfiguration: Codable, Hashable, Sendable {
        public init() {}
    }

    public struct SoundConfiguration: Codable, Hashable, Sendable {
        public var name: String

        public init(name: String = SystemSoundCatalog.defaultName) {
            self.name = name
        }
    }

    public struct ShellConfiguration: Codable, Hashable, Sendable {
        public var command: String
        public var timeout: TimeInterval

        public init(command: String = "", timeout: TimeInterval = 15) {
            self.command = command
            self.timeout = timeout
        }
    }

    public struct WebhookConfiguration: Codable, Hashable, Sendable {
        public var urlString: String
        public var timeout: TimeInterval
        public var additionalHeaders: [String: String]
        /// Body/header preset for the receiver. Defaults to `.generic` so
        /// existing watchers.json files decode unchanged.
        public var payloadFormat: WebhookPayloadFormat

        public init(
            urlString: String = "",
            timeout: TimeInterval = 15,
            additionalHeaders: [String: String] = [:],
            payloadFormat: WebhookPayloadFormat = .generic
        ) {
            self.urlString = urlString
            self.timeout = timeout
            self.additionalHeaders = additionalHeaders
            self.payloadFormat = payloadFormat
        }

        private enum CodingKeys: String, CodingKey {
            case urlString
            case timeout
            case additionalHeaders
            case payloadFormat
        }

        public init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            self.init(
                urlString: try container.decodeIfPresent(String.self, forKey: .urlString) ?? "",
                timeout: try container.decodeIfPresent(TimeInterval.self, forKey: .timeout) ?? 15,
                additionalHeaders: try container.decodeIfPresent(
                    [String: String].self,
                    forKey: .additionalHeaders
                ) ?? [:],
                payloadFormat: try container.decodeIfPresent(
                    WebhookPayloadFormat.self,
                    forKey: .payloadFormat
                ) ?? .generic
            )
        }

        public func encode(to encoder: any Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(urlString, forKey: .urlString)
            try container.encode(timeout, forKey: .timeout)
            try container.encode(additionalHeaders, forKey: .additionalHeaders)
            try container.encode(payloadFormat, forKey: .payloadFormat)
        }
    }

    public enum Configuration: Hashable, Sendable {
        case notification(NotificationConfiguration)
        case sound(SoundConfiguration)
        case shell(ShellConfiguration)
        case webhook(WebhookConfiguration)

        public var kind: Kind {
            switch self {
            case .notification:
                return .notification
            case .sound:
                return .sound
            case .shell:
                return .shell
            case .webhook:
                return .webhook
            }
        }
    }

    public var id: UUID
    public var isEnabled: Bool
    public var configuration: Configuration

    public init(id: UUID = UUID(), isEnabled: Bool = true, configuration: Configuration) {
        self.id = id
        self.isEnabled = isEnabled
        self.configuration = configuration
    }

    public var kind: Kind {
        configuration.kind
    }
}

extension ActionConfig: Codable {
    private enum BasicCodingKeys: String, CodingKey {
        case id
        case isEnabled
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: BasicCodingKeys.self)
        self.id = try container.decode(UUID.self, forKey: .id)
        self.isEnabled = try container.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? true
        self.configuration = try Configuration(from: decoder)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: BasicCodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(isEnabled, forKey: .isEnabled)
        try configuration.encode(to: encoder)
    }
}

extension ActionConfig.Configuration: Codable {
    private enum CodingKeys: String, CodingKey {
        case type
        case notification
        case sound
        case shell
        case webhook
    }

    private enum TypeKey: String, Codable {
        case notification
        case sound
        case shell
        case webhook
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        switch try container.decode(TypeKey.self, forKey: .type) {
        case .notification:
            self = .notification(try container.decode(ActionConfig.NotificationConfiguration.self, forKey: .notification))
        case .sound:
            self = .sound(try container.decode(ActionConfig.SoundConfiguration.self, forKey: .sound))
        case .shell:
            self = .shell(try container.decode(ActionConfig.ShellConfiguration.self, forKey: .shell))
        case .webhook:
            self = .webhook(try container.decode(ActionConfig.WebhookConfiguration.self, forKey: .webhook))
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .notification(let configuration):
            try container.encode(TypeKey.notification, forKey: .type)
            try container.encode(configuration, forKey: .notification)
        case .sound(let configuration):
            try container.encode(TypeKey.sound, forKey: .type)
            try container.encode(configuration, forKey: .sound)
        case .shell(let configuration):
            try container.encode(TypeKey.shell, forKey: .type)
            try container.encode(configuration, forKey: .shell)
        case .webhook(let configuration):
            try container.encode(TypeKey.webhook, forKey: .type)
            try container.encode(configuration, forKey: .webhook)
        }
    }
}

public enum SystemSoundCatalog {
    public static let defaultName = "Glass"

    public static let names: [String] = [
        "Basso", "Blow", "Bottle", "Frog", "Funk", "Glass",
        "Hero", "Morse", "Ping", "Pop", "Purr", "Sosumi",
        "Submarine", "Tink"
    ]
}
