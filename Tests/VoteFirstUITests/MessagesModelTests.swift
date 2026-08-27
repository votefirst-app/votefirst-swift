#if canImport(SwiftUI)
import XCTest
@testable import VoteFirstKit
@testable import VoteFirstUI

private let host = URL(string: "https://example.test")!

private func page(_ messages: String) -> String {
    """
    {"data":[\(messages)],"meta":{"page":1,"per_page":20,"total":3,"total_pages":1,"has_more":false},"error":null}
    """
}

private func wire(_ id: Int, presentation: String, dismissible: Bool = true) -> String {
    """
    {"id":\(id),"title":"t\(id)","body":"b","kind":"info","presentation":"\(presentation)",
    "action_label":null,"action_url":null,"is_dismissible":\(dismissible),"priority":0,
    "starts_at":null,"ends_at":null,"created_at":"2026-08-27T09:00:00Z","updated_at":"2026-08-27T09:00:00Z"}
    """
}

@MainActor
final class MessagesModelTests: XCTestCase {
    private func adopt(_ transport: StubTransport) throws {
        let client = try VoteFirstClient(project: "messages-model-\(UUID().uuidString)",
                                         key: "vf_pk_test", host: host,
                                         transport: transport, tokenStore: InMemoryTokenStore())
        VoteFirst.use(client)
    }

    /// A presentation this version does not know must be drawn rather than interrupt, so anything that is not an alert is a banner.
    func testOnlyAnAlertInterrupts() async throws {
        let transport = StubTransport([
            .ok(Body.board), .created(Body.identity),
            .ok(page([wire(1, presentation: "banner"),
                      wire(2, presentation: "alert"),
                      wire(3, presentation: "toast")].joined(separator: ","))),
        ])
        try adopt(transport)
        let model = MessagesModel()

        await model.poll()

        XCTAssertEqual(model.messages.count, 3)
        XCTAssertEqual(model.banners.map(\.id), [1, 3])
        XCTAssertEqual(model.alert?.id, 2)
    }

    /// The reader put it away, so it goes at once; whether the server has heard yet is not their problem.
    func testDismissingTakesItOffTheScreenBeforeTheServerAnswers() async throws {
        let dismissed = """
        {"data":{"message_id":1,"dismissed":true},"meta":null,"error":null}
        """
        let transport = StubTransport([
            .ok(Body.board), .created(Body.identity),
            .ok(page(wire(1, presentation: "banner"))),
        ], then: .ok(dismissed))
        try adopt(transport)
        let model = MessagesModel()
        await model.poll()

        let message = try XCTUnwrap(model.messages.first)
        await model.dismiss(message)

        XCTAssertTrue(model.messages.isEmpty)
        XCTAssertTrue(transport.requests.last?.url?.path.hasSuffix("/messages/1/dismiss") ?? false)
    }

    /// A list that cannot be fetched leaves the screen as it was, rather than emptying it.
    func testAFailedPollKeepsWhatIsAlreadyShown() async throws {
        let transport = StubTransport([
            .ok(Body.board), .created(Body.identity),
            .ok(page(wire(1, presentation: "banner"))),
        ], then: .offline())
        try adopt(transport)
        let model = MessagesModel()
        await model.poll()
        XCTAssertEqual(model.messages.count, 1)

        await model.poll()

        XCTAssertEqual(model.messages.count, 1)
    }
}
#endif
