import Foundation
@testable import SightHookCore

actor MockNotificationDeliverer: NotificationDelivering {
    private(set) var payloads: [NotificationPayload] = []
    private(set) var authorizationRequestCount = 0
    private var authorizationResult = true
    private var failure: NotificationDeliveryError?

    func setAuthorizationResult(_ result: Bool) {
        authorizationResult = result
    }

    func setFailure(_ failure: NotificationDeliveryError?) {
        self.failure = failure
    }

    func requestAuthorization() async throws -> Bool {
        authorizationRequestCount += 1
        if let failure {
            throw failure
        }
        return authorizationResult
    }

    func deliver(_ payload: NotificationPayload) async throws {
        if let failure {
            throw failure
        }
        payloads.append(payload)
    }
}

actor MockSoundPlayer: SoundPlaying {
    private(set) var playedNames: [String] = []
    private var failure: SoundPlaybackError?

    func setFailure(_ failure: SoundPlaybackError?) {
        self.failure = failure
    }

    func play(named name: String) async throws {
        if let failure {
            throw failure
        }
        playedNames.append(name)
    }
}

actor MockShellExecutor: ShellExecuting {
    private(set) var requests: [ShellRequest] = []
    private var result: ShellExecutionResult
    private var failure: ShellExecutionError?
    private var delayNanoseconds: UInt64 = 0

    init(result: ShellExecutionResult = ShellExecutionResult(
        exitCode: 0,
        standardOutput: "ok",
        standardError: "",
        duration: 0.01,
        timedOut: false
    )) {
        self.result = result
    }

    func setResult(_ result: ShellExecutionResult) {
        self.result = result
    }

    func setFailure(_ failure: ShellExecutionError?) {
        self.failure = failure
    }

    func setDelay(nanoseconds: UInt64) {
        delayNanoseconds = nanoseconds
    }

    func execute(_ request: ShellRequest) async throws -> ShellExecutionResult {
        requests.append(request)
        if delayNanoseconds > 0 {
            try? await Task.sleep(nanoseconds: delayNanoseconds)
        }
        if let failure {
            throw failure
        }
        return result
    }
}

actor MockWebhookDeliverer: WebhookDelivering {
    private(set) var requests: [WebhookRequest] = []
    private var result: WebhookDeliveryResult
    private var failure: WebhookError?
    private var delayNanoseconds: UInt64 = 0

    init(result: WebhookDeliveryResult = WebhookDeliveryResult(
        statusCode: 200,
        responseBody: "{\"ok\":true}",
        duration: 0.01
    )) {
        self.result = result
    }

    func setResult(_ result: WebhookDeliveryResult) {
        self.result = result
    }

    func setFailure(_ failure: WebhookError?) {
        self.failure = failure
    }

    func setDelay(nanoseconds: UInt64) {
        delayNanoseconds = nanoseconds
    }

    func deliver(_ request: WebhookRequest) async throws -> WebhookDeliveryResult {
        requests.append(request)
        if delayNanoseconds > 0 {
            try? await Task.sleep(nanoseconds: delayNanoseconds)
        }
        if let failure {
            throw failure
        }
        return result
    }
}

actor MockHTTPTransport: HTTPTransporting {
    private(set) var requests: [URLRequest] = []
    private var response: HTTPResponseData
    private var failure: WebhookError?
    private var delayNanoseconds: UInt64 = 0

    init(response: HTTPResponseData = HTTPResponseData(
        statusCode: 200,
        body: Data("{\"ok\":true}".utf8)
    )) {
        self.response = response
    }

    func setResponse(_ response: HTTPResponseData) {
        self.response = response
    }

    func setFailure(_ failure: WebhookError?) {
        self.failure = failure
    }

    func setDelay(nanoseconds: UInt64) {
        delayNanoseconds = nanoseconds
    }

    func send(_ request: URLRequest) async throws -> HTTPResponseData {
        requests.append(request)
        if delayNanoseconds > 0 {
            try? await Task.sleep(nanoseconds: delayNanoseconds)
        }
        if let failure {
            throw failure
        }
        return response
    }
}

func makeTestActionContext(
    watcherName: String = "Build watcher",
    applicationName: String = "Terminal",
    windowTitle: String = "build — zsh",
    text: String = "BUILD SUCCEEDED",
    previousText: String? = "Building",
    matchedText: String? = "BUILD SUCCEEDED",
    capturedGroups: [String] = [],
    timestamp: Date = Date(timeIntervalSince1970: 1_700_000_000),
    targetBundleIdentifier: String? = "com.example.Terminal",
    targetProcessIdentifier: pid_t? = 4242
) -> ActionContext {
    ActionContext(
        watcherID: UUID(uuidString: "A5AA9606-6F29-4F9A-9F2A-A0BABB3E29B2")!,
        watcherName: watcherName,
        applicationName: applicationName,
        windowTitle: windowTitle,
        text: text,
        previousText: previousText,
        matchedText: matchedText,
        capturedGroups: capturedGroups,
        timestamp: timestamp,
        targetBundleIdentifier: targetBundleIdentifier,
        targetProcessIdentifier: targetProcessIdentifier
    )
}
