import Foundation
import XCTest
@testable import VoteFirstKit

#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

private let host = URL(string: "https://example.test")!

/// The outbox is a file named after the project, so the queueing test gets a project of its own rather than the shared one.
private func makeClient(_ transport: StubTransport, project: String = "demo-product") throws -> VoteFirstClient {
    try VoteFirstClient(project: project, key: "vf_pk_test", host: host,
                        transport: transport, tokenStore: InMemoryTokenStore())
}

final class MessageWireTests: XCTestCase {
    private static let messageKeys: Set<String> = [
        "id", "title", "body", "kind", "presentation", "action_label", "action_url",
        "is_dismissible", "priority", "starts_at", "ends_at", "created_at", "updated_at",
    ]

    func testEveryMessageInTheFixtureCarriesEveryKeyTheWireSends() throws {
        let root = try JSONSerialization.jsonObject(with: Fixture.data("messages")) as? [String: Any]
        let list = try XCTUnwrap(root?["data"] as? [[String: Any]])
        XCTAssertFalse(list.isEmpty, "the fixture has no messages in it")
        for (index, message) in list.enumerated() {
            XCTAssertEqual(Set(message.keys), Self.messageKeys, "message \(index) in messages.json")
        }
    }

    func testTheFixtureCoversBothPresentationsAndAnUndismissableMessage() throws {
        let (messages, _) = try Fixture.decodeList(Message.self, from: "messages")
        XCTAssertTrue(messages.contains { $0.presentation == .alert })
        XCTAssertTrue(messages.contains { $0.presentation == .banner })
        XCTAssertTrue(messages.contains { !$0.isDismissible })
        XCTAssertTrue(messages.contains { $0.action != nil })
    }

    func testMessagesDecode() throws {
        let (messages, meta) = try Fixture.decodeList(Message.self, from: "messages")
        let first = try XCTUnwrap(messages.first)

        XCTAssertEqual(meta.page, 1)
        XCTAssertFalse(first.title.isEmpty)
        XCTAssertEqual(first.kind, .critical)
        XCTAssertEqual(first.presentation, .alert)
        XCTAssertNil(first.startsAt)
        XCTAssertNotNil(first.createdAt)
    }

    func testTheDismissalDecodes() throws {
        let result = try Fixture.decode(MessageDismissed.self, from: "message_dismissed")
        XCTAssertTrue(result.dismissed)
        XCTAssertEqual(result.messageID, 9)
    }

    /// A kind the server adds later must not fail the whole decode, which is why these are not enums.
    func testAnUnknownKindStillDecodes() throws {
        let body = """
        {"data":[{"id":1,"title":"t","body":"b","kind":"celebration","presentation":"toast",
        "action_label":null,"action_url":null,"is_dismissible":true,"priority":0,
        "starts_at":null,"ends_at":null,"created_at":"2026-08-27T09:00:00Z","updated_at":"2026-08-27T09:00:00Z"}],
        "meta":{"page":1,"per_page":20,"total":1,"total_pages":1,"has_more":false},"error":null}
        """
        let envelope = try Wire.decoder.decode(Envelope<[Message]>.self, from: Data(body.utf8))
        let message = try XCTUnwrap(envelope.data?.first)
        XCTAssertEqual(message.kind.rawValue, "celebration")
        XCTAssertEqual(message.presentation.rawValue, "toast")
    }

    /// Half an action is no action, and a scheme a client should not open is no action either.
    func testAnActionNeedsBothHalvesAndAWebAddress() {
        let base = Message(
            id: 1, title: "t", body: "b", kind: .info, presentation: .banner,
            actionLabel: nil, actionURL: nil, isDismissible: true, priority: 0,
            startsAt: nil, endsAt: nil, createdAt: Date(), updatedAt: Date()
        )
        XCTAssertNil(base.action)

        var labelOnly = base
        labelOnly.actionLabel = "Read more"
        XCTAssertNil(labelOnly.action)

        var urlOnly = base
        urlOnly.actionURL = "https://example.com"
        XCTAssertNil(urlOnly.action)

        var dangerous = base
        dangerous.actionLabel = "Read more"
        dangerous.actionURL = "javascript:alert(1)"
        XCTAssertNil(dangerous.action)

        var whole = base
        whole.actionLabel = "Read more"
        whole.actionURL = "https://example.com/status"
        XCTAssertEqual(whole.action?.label, "Read more")
        XCTAssertEqual(whole.action?.url.absoluteString, "https://example.com/status")
    }
}

final class MessageRequestTests: XCTestCase {
    private static let page = """
    {"data":[],"meta":{"page":1,"per_page":20,"total":0,"total_pages":0,"has_more":false},"error":null}
    """

    /// The platform and the build are read from the bundle, because a value the host has to remember to update is one that will be wrong.
    func testTheListSaysWhichPlatformAndBuildIsAsking() async throws {
        let transport = StubTransport([.created(Body.identity), .ok(Self.page)])
        let client = try makeClient(transport)

        _ = try await client.messages()

        let request = try XCTUnwrap(transport.requests.last)
        let items = URLComponents(url: try XCTUnwrap(request.url), resolvingAgainstBaseURL: false)?.queryItems ?? []
        let platform = items.first { $0.name == "platform" }?.value
        #if os(macOS)
        XCTAssertEqual(platform, "macos")
        #elseif os(iOS)
        XCTAssertEqual(platform, "ios")
        #endif
        // The test runner may carry no version at all, so what is asserted is that anything sent is one the server accepts.
        if let version = items.first(where: { $0.name == "app_version" })?.value {
            XCTAssertFalse(version.isEmpty)
            XCTAssertTrue(version.allSatisfy { $0.isNumber || $0 == "." }, version)
        }
    }

    /// Tier targeting is answered from the identity, so the list asks for one before it asks for messages.
    func testTheListMintsAnIdentityFirst() async throws {
        let transport = StubTransport([.created(Body.identity), .ok(Self.page)])
        let client = try makeClient(transport)

        _ = try await client.messages()

        XCTAssertEqual(transport.requests.count, 2)
        XCTAssertTrue(transport.requests[0].url?.path.hasSuffix("/identity") ?? false)
        XCTAssertTrue(transport.requests[1].url?.path.hasSuffix("/messages") ?? false)
    }

    /// An identity that cannot be minted only narrows what comes back; it must not take the list away.
    func testTheListStillAnswersWhenTheIdentityCannotBeMinted() async throws {
        let transport = StubTransport([.reply(status: 500, body: Body.error("internal"))], then: .ok(Self.page))
        let client = try makeClient(transport)

        let page = try await client.messages()

        XCTAssertTrue(page.items.isEmpty)
    }

    func testADismissalCarriesAnIdempotencyKey() async throws {
        let dismissed = """
        {"data":{"message_id":9,"dismissed":true},"meta":null,"error":null}
        """
        let transport = StubTransport([.created(Body.identity), .ok(dismissed)])
        let client = try makeClient(transport)

        let result = try await client.dismiss(messageID: 9)

        XCTAssertTrue(result.dismissed)
        XCTAssertNotNil(transport.requests.last?.idempotencyKey)
    }

    /// A dismissal made on a plane is still a dismissal, so it waits in the outbox under the key it was first attempted with.
    func testADismissalMadeOfflineIsQueued() async throws {
        let transport = StubTransport([.created(Body.identity)], then: .offline())
        let client = try makeClient(transport, project: "messages-outbox-test")
        await client.forget()

        do {
            _ = try await client.dismiss(messageID: 9)
            XCTFail("the dismissal did not throw")
        } catch {}

        let pending = await client.pendingWrites()
        XCTAssertEqual(pending.count, 1)
        XCTAssertEqual(pending.first?.path, "messages/9/dismiss")
        XCTAssertEqual(pending.first?.method, "POST")
    }
}
