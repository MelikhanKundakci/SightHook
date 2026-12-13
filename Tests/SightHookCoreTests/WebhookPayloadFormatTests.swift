import Foundation
import XCTest
@testable import SightHookCore

final class WebhookPayloadFormatTests: XCTestCase {
    private func perform(
        format: WebhookPayloadFormat,
        headers: [String: String] = [:],
        context: ActionContext = makeTestActionContext()
    ) async throws -> URLRequest {
        let transport = MockHTTPTransport()
        let action = WebhookAction(
            deliverer: URLSessionWebhookDelivery(transport: transport)
        )

        let outcome = await action.perform(
            actionID: UUID(),
            configuration: ActionConfig.WebhookConfiguration(
                urlString: "https://example.com/hook",
                timeout: 5,
                additionalHeaders: headers,
                payloadFormat: format
            ),
            context: context
        )
        XCTAssertTrue(outcome.succeeded)

        let requests = await transport.requests
        return try XCTUnwrap(requests.first)
    }

    func testGenericFormatKeepsCamelCasePayloadJSON() async throws {
        let request = try await perform(format: .generic)

        XCTAssertEqual(request.value(forHTTPHeaderField: "Content-Type"), "application/json")
        XCTAssertNil(request.value(forHTTPHeaderField: "Title"))

        let body = try XCTUnwrap(request.httpBody)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        XCTAssertEqual(object["watcherName"] as? String, "Build watcher")
        XCTAssertEqual(object["match"] as? String, "BUILD SUCCEEDED")
    }

    func testDiscordFormatWrapsContentWithWatcherAndMatch() async throws {
        let request = try await perform(format: .discord)

        XCTAssertEqual(request.value(forHTTPHeaderField: "Content-Type"), "application/json")

        let body = try XCTUnwrap(request.httpBody)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        let content = try XCTUnwrap(object["content"] as? String)

        XCTAssertTrue(content.contains("Build watcher"))
        XCTAssertTrue(content.contains("BUILD SUCCEEDED"))
        XCTAssertNil(object["text"])
    }

    func testDiscordFormatClampsContentToTwoThousandCharacters() async throws {
        let oversized = String(repeating: "x", count: 5000)
        let context = makeTestActionContext(matchedText: oversized)

        let request = try await perform(format: .discord, context: context)

        let body = try XCTUnwrap(request.httpBody)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        let content = try XCTUnwrap(object["content"] as? String)

        XCTAssertLessThanOrEqual(content.count, 2000)
        XCTAssertEqual(content.count, 2000)
        XCTAssertTrue(content.hasSuffix("…"))
    }

    func testSlackFormatWrapsTextWithWatcherAndMatch() async throws {
        let request = try await perform(format: .slack)

        XCTAssertEqual(request.value(forHTTPHeaderField: "Content-Type"), "application/json")

        let body = try XCTUnwrap(request.httpBody)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        let text = try XCTUnwrap(object["text"] as? String)

        XCTAssertEqual(text, "*Build watcher*: BUILD SUCCEEDED")
    }

    func testNtfyFormatUsesPlainTextAndTitleHeader() async throws {
        let request = try await perform(format: .ntfy)

        XCTAssertEqual(
            request.value(forHTTPHeaderField: "Content-Type"),
            "text/plain; charset=utf-8"
        )
        XCTAssertEqual(
            request.value(forHTTPHeaderField: "Title"),
            "SightHook: Build watcher"
        )

        let body = try XCTUnwrap(request.httpBody)
        XCTAssertEqual(String(decoding: body, as: UTF8.self), "BUILD SUCCEEDED")
    }

    func testNtfyDoesNotOverwriteExplicitHeaders() async throws {
        let request = try await perform(
            format: .ntfy,
            headers: [
                "Title": "Custom title",
                "Content-Type": "text/x-custom"
            ]
        )

        XCTAssertEqual(request.value(forHTTPHeaderField: "Title"), "Custom title")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Content-Type"), "text/x-custom")
    }

    func testGenericFormatPreservesExplicitContentType() async throws {
        let request = try await perform(
            format: .generic,
            headers: ["Content-Type": "application/x-ndjson"]
        )

        XCTAssertEqual(
            request.value(forHTTPHeaderField: "Content-Type"),
            "application/x-ndjson"
        )
    }

    func testPayloadFormatRoundTripsAndLegacyDecoderDefaultsToGeneric() throws {
        let configured = ActionConfig(
            configuration: .webhook(
                .init(
                    urlString: "https://example.com/hook",
                    payloadFormat: .discord
                )
            )
        )
        let decoded = try JSONDecoder().decode(
            ActionConfig.self,
            from: JSONEncoder().encode(configured)
        )
        XCTAssertEqual(decoded, configured)

        let legacyJSON = """
        {
          "id": "A5AA9606-6F29-4F9A-9F2A-A0BABB3E29B2",
          "isEnabled": true,
          "type": "webhook",
          "webhook": {
            "urlString": "https://example.com/hook",
            "timeout": 15,
            "additionalHeaders": {}
          }
        }
        """
        let legacy = try JSONDecoder().decode(
            ActionConfig.self,
            from: Data(legacyJSON.utf8)
        )
        guard case .webhook(let configuration) = legacy.configuration else {
            return XCTFail("Expected a webhook configuration")
        }
        XCTAssertEqual(configuration.payloadFormat, .generic)
    }
}
