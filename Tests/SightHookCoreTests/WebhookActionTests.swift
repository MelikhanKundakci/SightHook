import Foundation
import XCTest
@testable import SightHookCore

final class WebhookActionTests: XCTestCase {
    private let context = makeTestActionContext()

    func testWebhookSendsJSONPostWithCamelCasePayload() async throws {
        let transport = MockHTTPTransport(
            response: HTTPResponseData(
                statusCode: 200,
                body: Data("{\"ok\":true}".utf8)
            )
        )
        let action = WebhookAction(
            deliverer: URLSessionWebhookDelivery(transport: transport)
        )

        let outcome = await action.perform(
            actionID: UUID(),
            configuration: .init(
                urlString: "https://example.com/hook",
                timeout: 5,
                additionalHeaders: [
                    "Authorization": "Bearer test-token",
                    "X-Custom": "value"
                ]
            ),
            context: context
        )

        XCTAssertTrue(outcome.succeeded)
        XCTAssertEqual(outcome.httpStatusCode, 200)
        XCTAssertEqual(outcome.responseBody, "{\"ok\":true}")

        let requests = await transport.requests
        let request = try XCTUnwrap(requests.first)

        XCTAssertEqual(request.url?.absoluteString, "https://example.com/hook")
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(
            request.value(forHTTPHeaderField: "Content-Type"),
            "application/json"
        )
        XCTAssertEqual(
            request.value(forHTTPHeaderField: "Authorization"),
            "Bearer test-token"
        )
        XCTAssertEqual(request.value(forHTTPHeaderField: "X-Custom"), "value")

        let body = try XCTUnwrap(request.httpBody)
        let object = try XCTUnwrap(
            JSONSerialization.jsonObject(with: body) as? [String: Any]
        )

        XCTAssertEqual(object["watcherName"] as? String, "Build watcher")
        XCTAssertEqual(object["appName"] as? String, "Terminal")
        XCTAssertEqual(object["windowTitle"] as? String, "build — zsh")
        XCTAssertEqual(object["text"] as? String, "BUILD SUCCEEDED")
        XCTAssertEqual(object["previousText"] as? String, "Building")
        XCTAssertEqual(object["match"] as? String, "BUILD SUCCEEDED")
        XCTAssertEqual(object["timestamp"] as? String, "2023-11-14T22:13:20Z")
        XCTAssertNil(object["watcher_name"])
    }

    func testNonTwoHundredResponseIsLoggedAsFailure() async {
        let transport = MockHTTPTransport(
            response: HTTPResponseData(
                statusCode: 500,
                body: Data("server exploded".utf8)
            )
        )
        let action = WebhookAction(
            deliverer: URLSessionWebhookDelivery(transport: transport)
        )

        let outcome = await action.perform(
            actionID: UUID(),
            configuration: .init(urlString: "https://example.com/hook", timeout: 5),
            context: context
        )

        XCTAssertFalse(outcome.succeeded)
        XCTAssertEqual(outcome.httpStatusCode, 500)
        XCTAssertEqual(outcome.responseBody, "server exploded")
        XCTAssertTrue(outcome.errorMessage?.contains("HTTP 500") ?? false)
    }

    func testTransportFailureIsCaptured() async {
        let transport = MockHTTPTransport()
        await transport.setFailure(.requestFailed("offline"))
        let action = WebhookAction(
            deliverer: URLSessionWebhookDelivery(transport: transport)
        )

        let outcome = await action.perform(
            actionID: UUID(),
            configuration: .init(urlString: "https://example.com/hook", timeout: 5),
            context: context
        )

        XCTAssertFalse(outcome.succeeded)
        XCTAssertTrue(outcome.errorMessage?.contains("offline") ?? false)
    }

    func testInvalidURLsAreRejectedWithoutNetworkAccess() async {
        let transport = MockHTTPTransport()
        let action = WebhookAction(
            deliverer: URLSessionWebhookDelivery(transport: transport)
        )

        for invalidURL in ["", "ftp://example.com/hook", "file:///tmp/hook", "not a url", "https://"] {
            let outcome = await action.perform(
                actionID: UUID(),
                configuration: .init(urlString: invalidURL, timeout: 5),
                context: context
            )

            XCTAssertFalse(outcome.succeeded, "Expected rejection for \(invalidURL)")
            XCTAssertTrue(outcome.errorMessage?.contains("invalid") ?? false)
        }

        let requests = await transport.requests
        XCTAssertTrue(requests.isEmpty)
        XCTAssertNil(WebhookAction.validatedURL("javascript:alert(1)"))
        XCTAssertNotNil(WebhookAction.validatedURL("http://127.0.0.1:8080/hook"))
        XCTAssertNotNil(WebhookAction.validatedURL("https://example.com/hook"))
    }

    func testResponseBodyIsTruncated() async {
        let transport = MockHTTPTransport(
            response: HTTPResponseData(
                statusCode: 200,
                body: Data(repeating: 65, count: 100)
            )
        )
        let action = WebhookAction(
            deliverer: URLSessionWebhookDelivery(
                transport: transport,
                maximumResponseBytes: 32
            )
        )

        let outcome = await action.perform(
            actionID: UUID(),
            configuration: .init(urlString: "https://example.com/hook", timeout: 5),
            context: context
        )

        XCTAssertTrue(outcome.succeeded)
        XCTAssertTrue(outcome.responseBody?.contains("[truncated]") ?? false)
        XCTAssertTrue(outcome.responseBody?.hasPrefix(String(repeating: "A", count: 32)) ?? false)
    }
}
