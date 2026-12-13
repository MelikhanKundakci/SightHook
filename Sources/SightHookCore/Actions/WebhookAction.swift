import Foundation

public struct WebhookAction: Sendable {
    /// Discord rejects message content longer than 2000 characters.
    public static let discordContentLimit = 2000

    private let deliverer: any WebhookDelivering

    public init(deliverer: any WebhookDelivering = URLSessionWebhookDelivery()) {
        self.deliverer = deliverer
    }

    public func perform(
        actionID: UUID,
        configuration: ActionConfig.WebhookConfiguration,
        context: ActionContext
    ) async -> ActionOutcome {
        let startedAt = Date()

        guard let url = Self.validatedURL(configuration.urlString) else {
            return ActionOutcome(
                actionID: actionID,
                kind: .webhook,
                succeeded: false,
                detail: "Invalid webhook URL",
                duration: Date().timeIntervalSince(startedAt),
                errorMessage: WebhookError.invalidURL(configuration.urlString).localizedDescription
            )
        }

        let payload = WebhookPayload(
            watcherName: context.watcherName,
            appName: context.applicationName,
            windowTitle: context.windowTitle,
            text: context.text,
            previousText: context.previousText,
            match: context.matchedText,
            captures: context.capturedGroups,
            timestamp: ActionSupport.iso8601String(from: context.timestamp)
        )

        let request = WebhookRequest(
            url: url,
            payload: payload,
            timeout: configuration.timeout,
            additionalHeaders: configuration.additionalHeaders,
            payloadFormat: configuration.payloadFormat
        )

        do {
            let result = try await deliverer.deliver(request)
            let duration = Date().timeIntervalSince(startedAt)

            if result.isSuccess {
                return ActionOutcome(
                    actionID: actionID,
                    kind: .webhook,
                    succeeded: true,
                    detail: "Webhook returned HTTP \(result.statusCode)",
                    duration: duration,
                    httpStatusCode: result.statusCode,
                    responseBody: result.responseBody
                )
            }

            return ActionOutcome(
                actionID: actionID,
                kind: .webhook,
                succeeded: false,
                detail: "Webhook returned HTTP \(result.statusCode)",
                duration: duration,
                httpStatusCode: result.statusCode,
                responseBody: result.responseBody,
                errorMessage: WebhookError.nonSuccessStatus(result.statusCode).localizedDescription
            )
        } catch {
            return ActionOutcome(
                actionID: actionID,
                kind: .webhook,
                succeeded: false,
                detail: "Webhook request failed",
                duration: Date().timeIntervalSince(startedAt),
                errorMessage: ActionSupport.errorDescription(error)
            )
        }
    }

    public static func validatedURL(_ urlString: String) -> URL? {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let components = URLComponents(string: trimmed),
              let url = components.url,
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = url.host,
              !host.isEmpty else {
            return nil
        }
        return url
    }

    /// The HTTP `Content-Type` that matches the selected payload preset.
    public static func contentType(for format: WebhookPayloadFormat) -> String {
        switch format {
        case .ntfy:
            return "text/plain; charset=utf-8"
        case .generic, .discord, .slack:
            return "application/json"
        }
    }

    /// Headers the preset needs in addition to the user's `additionalHeaders`.
    public static func defaultHeaders(
        for payload: WebhookPayload,
        format: WebhookPayloadFormat
    ) -> [String: String] {
        switch format {
        case .ntfy:
            let title = payload.watcherName.trimmingCharacters(in: .whitespacesAndNewlines)
            return ["Title": "SightHook: \(title.isEmpty ? "SightHook" : title)"]
        case .generic, .discord, .slack:
            return [:]
        }
    }

    /// Encodes the request body for the selected payload preset.
    public static func formattedBody(
        for payload: WebhookPayload,
        format: WebhookPayloadFormat
    ) throws -> Data {
        switch format {
        case .generic:
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            return try encoder.encode(payload)
        case .discord:
            let message = "**\(payload.watcherName)**\n\(displayText(for: payload))"
            let content: String
            if message.count > discordContentLimit {
                content = String(message.prefix(discordContentLimit - 1)) + "…"
            } else {
                content = message
            }
            return try JSONEncoder().encode(["content": content])
        case .slack:
            let text = "*\(payload.watcherName)*: \(displayText(for: payload))"
            return try JSONEncoder().encode(["text": text])
        case .ntfy:
            return Data(displayText(for: payload).utf8)
        }
    }

    private static func displayText(for payload: WebhookPayload) -> String {
        let match = payload.match?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !match.isEmpty {
            return match
        }
        return TextNormalizer.snippet(from: payload.text, maxLength: 280)
    }
}

public struct URLSessionTransport: HTTPTransporting {
    private let session: URLSession

    public init(session: URLSession? = nil) {
        self.session = session ?? Self.makeDefaultSession()
    }

    /// A dedicated ephemeral session avoids caching cookies or responses between
    /// webhook deliveries while still enforcing a hard resource timeout.
    private static func makeDefaultSession() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 30
        configuration.timeoutIntervalForResource = 120
        configuration.waitsForConnectivity = false
        configuration.httpCookieStorage = nil
        configuration.urlCache = nil
        return URLSession(configuration: configuration)
    }

    public func send(_ request: URLRequest) async throws -> HTTPResponseData {
        let data: Data
        let response: URLResponse

        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw WebhookError.requestFailed(error.localizedDescription)
        }

        guard let httpResponse = response as? HTTPURLResponse else {
            throw WebhookError.requestFailed("The server returned a non-HTTP response.")
        }

        var headers: [String: String] = [:]
        for (key, value) in httpResponse.allHeaderFields {
            headers[String(describing: key)] = String(describing: value)
        }

        return HTTPResponseData(
            statusCode: httpResponse.statusCode,
            body: data,
            headerFields: headers
        )
    }
}

public struct URLSessionWebhookDelivery: WebhookDelivering {
    private let transport: any HTTPTransporting
    private let maximumResponseBytes: Int

    public init(
        transport: any HTTPTransporting = URLSessionTransport(),
        maximumResponseBytes: Int = 8192
    ) {
        self.transport = transport
        self.maximumResponseBytes = max(0, maximumResponseBytes)
    }

    public func deliver(_ request: WebhookRequest) async throws -> WebhookDeliveryResult {
        var urlRequest = URLRequest(
            url: request.url,
            timeoutInterval: min(max(request.timeout, 0.1), 120)
        )
        urlRequest.httpMethod = "POST"

        for (key, value) in request.additionalHeaders {
            urlRequest.setValue(value, forHTTPHeaderField: key)
        }

        let suppliedHeaderNames = Set(request.additionalHeaders.keys.map { $0.lowercased() })
        if !suppliedHeaderNames.contains("content-type") {
            urlRequest.setValue(
                WebhookAction.contentType(for: request.payloadFormat),
                forHTTPHeaderField: "Content-Type"
            )
        }

        let presetHeaders = WebhookAction.defaultHeaders(
            for: request.payload,
            format: request.payloadFormat
        )
        for (key, value) in presetHeaders where !suppliedHeaderNames.contains(key.lowercased()) {
            urlRequest.setValue(value, forHTTPHeaderField: key)
        }

        do {
            urlRequest.httpBody = try WebhookAction.formattedBody(
                for: request.payload,
                format: request.payloadFormat
            )
        } catch {
            throw WebhookError.requestFailed(error.localizedDescription)
        }

        let startedAt = Date()
        let response = try await transport.send(urlRequest)
        let duration = Date().timeIntervalSince(startedAt)

        let responseSlice = response.body.prefix(maximumResponseBytes)
        var responseBody = String(decoding: responseSlice, as: UTF8.self)
        if response.body.count > responseSlice.count {
            responseBody += "\n… [truncated]"
        }

        return WebhookDeliveryResult(
            statusCode: response.statusCode,
            responseBody: responseBody,
            duration: duration
        )
    }
}
