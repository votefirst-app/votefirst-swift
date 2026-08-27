#if canImport(SwiftUI)
import XCTest
@testable import VoteFirstKit
@testable import VoteFirstUI

private let host = URL(string: "https://example.test")!

private let emptyThread = """
{"data":[],"meta":{"page":1,"per_page":20,"total":0,"total_pages":0,"has_more":false},"error":null}
"""

private let onePosted = """
{"data":{"id":9,"parent_id":null,"feature_id":7,"content":"c","author_name":"a","author_role":null,
"is_own":true,"like_count":0,"has_liked":false,"created_at":"2026-01-01T00:00:00Z","replies":[]},
"meta":null,"error":null}
"""

@MainActor
final class CommentThreadTests: XCTestCase {
    private func makeThread(_ transport: StubTransport) throws -> CommentThread {
        let client = try VoteFirstClient(project: "thread-\(UUID().uuidString)",
                                         key: "vf_pk_test", host: host,
                                         transport: transport, tokenStore: InMemoryTokenStore())
        return CommentThread(client: client, featureID: 7)
    }

    private func settle() async {
        for _ in 0..<40 {
            await Task.yield()
            try? await Task.sleep(nanoseconds: 5_000_000)
        }
    }

    /// Picking an order is the whole thread again from page one, not the page already held resorted.
    func testChoosingAnOrderAsksTheServerAgain() async throws {
        let transport = StubTransport(always: .ok(emptyThread))
        let thread = try makeThread(transport)

        thread.sort = .top
        await settle()

        let orders = transport.requests.compactMap { request -> String? in
            guard let url = request.url,
                  let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems else { return nil }
            return items.first { $0.name == "sort" }?.value
        }
        XCTAssertEqual(orders, ["top"])
    }

    func testTheSameOrderTwiceAsksNothing() async throws {
        let transport = StubTransport(always: .ok(emptyThread))
        let thread = try makeThread(transport)

        thread.sort = .newest
        await settle()

        XCTAssertTrue(transport.requests.isEmpty)
    }

    /// Reply is the same write with a parent named, and the reply lands under the comment it answers rather than at the top.
    func testReplyingNamesTheCommentItAnswers() async throws {
        let parentThread = """
        {"data":[{"id":4,"parent_id":null,"feature_id":7,"content":"p","author_name":"a","author_role":null,
        "is_own":false,"like_count":0,"has_liked":false,"created_at":"2026-01-01T00:00:00Z","replies":[]}],
        "meta":{"page":1,"per_page":20,"total":1,"total_pages":1,"has_more":false},"error":null}
        """
        let postedReply = onePosted.replacingOccurrences(of: "\"parent_id\":null", with: "\"parent_id\":4")
        let transport = StubTransport([.ok(parentThread), .created(Body.identity), .created(postedReply)],
                                      then: .ok(emptyThread))
        let thread = try makeThread(transport)

        thread.reload()
        await settle()
        let parent = try XCTUnwrap(thread.comments.first)
        thread.replyingTo = parent
        let posted = await thread.post("r")

        XCTAssertTrue(posted)
        XCTAssertNil(thread.replyingTo)
        XCTAssertEqual(transport.requests.last?.jsonBody["parent_id"] as? Int, 4)
        XCTAssertEqual(thread.comments.first?.replies.count, 1)
        XCTAssertEqual(thread.comments.count, 1, "a reply is not a second comment")
    }

    /// The heading counts what the board published plus what was written here, or it stands still while the reader adds to it.
    func testWritingOneCountsOne() async throws {
        let transport = StubTransport([.created(Body.identity), .created(onePosted)], then: .ok(emptyThread))
        let thread = try makeThread(transport)

        let posted = await thread.post("c")
        XCTAssertTrue(posted)
        XCTAssertEqual(thread.written, 1)
    }
}
#endif
