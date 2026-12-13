import Foundation

public struct WebhookPayload: Codable, Hashable, Sendable {
    public var watcherName: String
    public var appName: String
    public var windowTitle: String
    public var text: String
    public var previousText: String?
    public var match: String?
    /// Regex capture groups from the matching rule. Defaults to `[]` so payloads
    /// from older versions keep decoding.
    public var captures: [String]
    public var timestamp: String

    public init(
        watcherName: String,
        appName: String,
        windowTitle: String,
        text: String,
        previousText: String? = nil,
        match: String? = nil,
        captures: [String] = [],
        timestamp: String = ISO8601DateFormatter().string(from: Date())
    ) {
        self.watcherName = watcherName
        self.appName = appName
        self.windowTitle = windowTitle
        self.text = text
        self.previousText = previousText
        self.match = match
        self.captures = captures
        self.timestamp = timestamp
    }

    private enum CodingKeys: String, CodingKey {
        case watcherName
        case appName
        case windowTitle
        case text
        case previousText
        case match
        case captures
        case timestamp
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.watcherName = try container.decode(String.self, forKey: .watcherName)
        self.appName = try container.decode(String.self, forKey: .appName)
        self.windowTitle = try container.decode(String.self, forKey: .windowTitle)
        self.text = try container.decode(String.self, forKey: .text)
        self.previousText = try container.decodeIfPresent(String.self, forKey: .previousText)
        self.match = try container.decodeIfPresent(String.self, forKey: .match)
        self.captures = try container.decodeIfPresent([String].self, forKey: .captures) ?? []
        self.timestamp = try container.decode(String.self, forKey: .timestamp)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(watcherName, forKey: .watcherName)
        try container.encode(appName, forKey: .appName)
        try container.encode(windowTitle, forKey: .windowTitle)
        try container.encode(text, forKey: .text)
        try container.encode(previousText, forKey: .previousText)
        try container.encode(match, forKey: .match)
        try container.encode(captures, forKey: .captures)
        try container.encode(timestamp, forKey: .timestamp)
    }
}

public struct WebhookRequest: Hashable, Sendable {
    public var url: URL
    public var payload: WebhookPayload
    public var timeout: TimeInterval
    public var additionalHeaders: [String: String]
    public var payloadFormat: WebhookPayloadFormat

    public init(
        url: URL,
        payload: WebhookPayload,
        timeout: TimeInterval = 15,
        additionalHeaders: [String: String] = [:],
        payloadFormat: WebhookPayloadFormat = .generic
    ) {
        self.url = url
        self.payload = payload
        self.timeout = timeout
        self.additionalHeaders = additionalHeaders
        self.payloadFormat = payloadFormat
    }
}

public struct WebhookDeliveryResult: Codable, Hashable, Sendable {
    public var statusCode: Int
    public var responseBody: String
    public var duration: TimeInterval

    public init(statusCode: Int, responseBody: String, duration: TimeInterval) {
        self.statusCode = statusCode
        self.responseBody = responseBody
        self.duration = duration
    }

    public var isSuccess: Bool {
        (200..<300).contains(statusCode)
    }
}

public enum WebhookError: Error, LocalizedError, Equatable, Sendable {
    case invalidURL(String)
    case requestFailed(String)
    case nonSuccessStatus(Int)

    public var errorDescription: String? {
        switch self {
        case .invalidURL(let value):
            return "The webhook URL is invalid: \(value)"
        case .requestFailed(let reason):
            return "The webhook request failed: \(reason)"
        case .nonSuccessStatus(let statusCode):
            return "The webhook returned HTTP \(statusCode)."
        }
    }
}

public protocol WebhookDelivering: Sendable {
    func deliver(_ request: WebhookRequest) async throws -> WebhookDeliveryResult
}

public struct HTTPResponseData: Sendable {
    public var statusCode: Int
    public var body: Data
    public var headerFields: [String: String]

    public init(statusCode: Int, body: Data, headerFields: [String: String] = [:]) {
        self.statusCode = statusCode
        self.body = body
        self.headerFields = headerFields
    }
}

public protocol HTTPTransporting: Sendable {
    func send(_ request: URLRequest) async throws -> HTTPResponseData
}
