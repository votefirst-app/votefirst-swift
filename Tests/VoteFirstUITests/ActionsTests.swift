#if canImport(SwiftUI)
import XCTest
@testable import VoteFirstKit
@testable import VoteFirstUI

private let host = URL(string: "https://example.test")!

private func feature(_ id: Int, column: Int = 1, votes: Int = 3, voted: Bool = false) -> Feature {
    Feature(
        id: id, heading: "Dark mode", description: nil, status: .open,
        board: BoardRef(id: 0, slug: "roadmap", name: "Roadmap", kind: .roadmap),
        column: ColumnRef(id: column, name: "c", color: nil), tags: [], progress: nil,
        voteCount: votes, score: votes, scoreIsWeighted: false, hasVoted: voted,
        viewCount: nil, commentCount: 0, isPinned: false, isApproved: true,
        targetDate: nil, startDate: nil, release: nil, changelogType: nil,
        linkedFeature: nil, createdAt: Date(timeIntervalSince1970: 0),
        updatedAt: Date(timeIntervalSince1970: 0)
    )
}

private func comment(_ id: Int, likes: Int = 2, liked: Bool = false) -> Comment {
    Comment(
        id: id, parentID: nil, featureID: 7, content: "Yes please", authorName: "BraveOtter_1",
        authorRole: nil, isOwn: true, likeCount: likes, hasLiked: liked,
        createdAt: Date(timeIntervalSince1970: 0), replies: []
    )
}

private let unvoted = """
{"data":{"feature_id":7,"has_voted":false,"vote_count":2,"score":2},"meta":null,"error":null}
"""

private let liked = """
{"data":{"comment_id":9,"has_liked":true,"like_count":3},"meta":null,"error":null}
"""

/// The method and path of one request, host and project removed, so a test reads like the documentation's table.
private func route(_ request: URLRequest) -> String {
    let parts = (request.url?.path ?? "").split(separator: "/")
    let tail = parts.drop(while: { $0 != "projects" }).dropFirst(2)
    return "\(request.httpMethod ?? "") /\(tail.joined(separator: "/"))"
}

@MainActor
final class ActionsTests: XCTestCase {
    @discardableResult
    private func start(_ transport: StubTransport) throws -> VoteFirstClient {
        let client = try VoteFirstClient(
            project: "actions-\(UUID().uuidString)", key: "vf_pk_test", host: host,
            transport: transport, tokenStore: InMemoryTokenStore()
        )
        VoteFirst.use(client)
        return client
    }

    /// What one press of a vote button puts on the wire: the feature in the path, the board by key, the voter by token.
    func testAnUpvoteNamesTheFeatureInThePathAndTheVoterInTheHeaders() async throws {
        let transport = StubTransport([.created(Body.identity), .ok(Body.vote)])
        try start(transport)

        let vote = try await VoteFirst.upvote(featureID: 7)

        XCTAssertEqual(vote.featureID, 7)
        XCTAssertTrue(vote.hasVoted)
        XCTAssertEqual(vote.voteCount, 4, "the row can redraw from what came back")

        let sent = try XCTUnwrap(transport.requests.last)
        XCTAssertEqual(route(sent), "POST /features/7/vote")
        XCTAssertEqual(sent.value(forHTTPHeaderField: "X-API-Key"), "vf_pk_test")
        XCTAssertEqual(sent.value(forHTTPHeaderField: "X-VF-Anon"), "tok_1", "the voter travels with it")
        XCTAssertNotNil(sent.idempotencyKey, "and a retry cannot vote twice")
    }

    func testUnvoteIsTheSameRouteWithDelete() async throws {
        let transport = StubTransport([.created(Body.identity), .ok(unvoted)])
        try start(transport)

        let vote = try await VoteFirst.unvote(featureID: 7)

        XCTAssertFalse(vote.hasVoted)
        XCTAssertEqual(vote.voteCount, 2)
        XCTAssertEqual(route(try XCTUnwrap(transport.requests.last)), "DELETE /features/7/vote")
    }

    /// Two devices, one voter: the second press is the state the caller asked for arriving a moment early.
    func testAVoteTheServerAlreadyHasComesBackAsAVote() async throws {
        let transport = StubTransport([
            .created(Body.identity),
            .reply(status: 409, body: Body.error("already_exists", "you have already voted for this feature"))
        ])
        try start(transport)

        let vote = try await VoteFirst.upvote(featureID: 7)

        XCTAssertTrue(vote.hasVoted)
        XCTAssertNil(vote.voteCount, "nothing changed, so the count the caller has still stands")
    }

    func testTakingBackAVoteThatIsNotThereComesBackAsNoVote() async throws {
        let transport = StubTransport([
            .created(Body.identity),
            .reply(status: 409, body: Body.error("not_found", "you have not voted for this feature"))
        ])
        try start(transport)

        let vote = try await VoteFirst.unvote(featureID: 7)

        XCTAssertFalse(vote.hasVoted)
        XCTAssertNil(vote.voteCount)
    }

    /// The same code on a 404 means the feature itself is gone, which the caller has to hear.
    func testAFeatureThatIsGoneIsStillAnError() async throws {
        let transport = StubTransport([
            .created(Body.identity),
            .reply(status: 404, body: Body.error("not_found", "no feature with that id"))
        ])
        try start(transport)

        do {
            _ = try await VoteFirst.upvote(featureID: 7)
            XCTFail("a missing feature is an error")
        } catch let error as VoteFirstError {
            XCTAssertEqual(error.failure?.status, 404)
        }
    }

    /// A host keeping our values in its own state folds the result back rather than keeping a second table.
    func testAResultFoldsBackIntoTheFeatureThatWasDrawn() async throws {
        let transport = StubTransport([.created(Body.identity), .ok(Body.vote)])
        try start(transport)

        let drawn = feature(7, votes: 3)
        let updated = drawn.applying(try await VoteFirst.upvote(featureID: drawn.id))

        XCTAssertTrue(updated.hasVoted)
        XCTAssertEqual(updated.voteCount, 4)
        XCTAssertEqual(updated.heading, "Dark mode", "the rest of the feature is untouched")
    }

    func testAResultWithNoCountLeavesTheCountAlone() throws {
        let settled = VoteResult(featureID: 7, hasVoted: true, voteCount: nil, score: nil)

        let updated = feature(7, votes: 3).applying(settled)

        XCTAssertTrue(updated.hasVoted)
        XCTAssertEqual(updated.voteCount, 3)
    }

    func testAClosedColumnIsAnsweredBeforeTheButtonIsDrawn() async throws {
        let transport = StubTransport([.ok(Body.stagedBoard)])
        try start(transport)

        let board = try await VoteFirst.board()

        XCTAssertTrue(board.allowsVoting(on: feature(7, column: 1)), "Suggestions takes votes")
        XCTAssertFalse(board.allowsVoting(on: feature(8, column: 5)), "Completed does not")
        XCTAssertTrue(board.allowsComments)
        XCTAssertTrue(board.allowsSuggestions)
    }

    func testTheBoardIsAskedForOnceAndRefreshedOnRequest() async throws {
        let transport = StubTransport([], then: .ok(Body.stagedBoard))
        try start(transport)

        _ = try await VoteFirst.board()
        _ = try await VoteFirst.board()
        XCTAssertEqual(transport.requests.count, 1, "every screen may ask; only one goes out")

        _ = try await VoteFirst.board(refresh: true)
        XCTAssertEqual(transport.requests.count, 2)
    }

    /// One route both likes and unlikes, and the result says which of the two just happened.
    func testLikingReportsWhichWayItWent() async throws {
        let transport = StubTransport([.created(Body.identity), .ok(liked)])
        try start(transport)

        let result = try await VoteFirst.like(commentID: 9)
        let updated = comment(9, likes: 2).applying(result)

        XCTAssertTrue(updated.hasLiked)
        XCTAssertEqual(updated.likeCount, 3)
        XCTAssertEqual(updated.content, "Yes please", "the rest of the comment is untouched")
    }

    /// A vote made through these calls while the built in board is on another tab, which redraws with it.
    func testAVoteThroughTheActionsReachesTheBuiltInBoard() async throws {
        let transport = StubTransport([.created(Body.identity), .ok(Body.vote)])
        try start(transport)
        let model = try XCTUnwrap(SharedModel.current())

        _ = try await VoteFirst.upvote(featureID: 7)

        XCTAssertEqual(model.state(of: feature(7, votes: 3)).hasVoted, true)
        XCTAssertEqual(model.state(of: feature(7, votes: 3)).count, 4)
    }

    /// One call is one request and which one is not a guess; what is under test is what went out.
    func testEveryCallMakesTheRequestItsNameSaysItDoes() async throws {
        let transport = StubTransport([.created(Body.identity)], then: .ok(Body.vote))
        try start(transport)

        _ = try? await VoteFirst.me()
        _ = try? await VoteFirst.board()
        _ = try? await VoteFirst.features()
        _ = try? await VoteFirst.feature(id: 7)
        _ = try? await VoteFirst.comments(featureID: 7)
        _ = try? await VoteFirst.changelog()
        _ = try? await VoteFirst.release(id: 4)
        _ = try? await VoteFirst.upvote(featureID: 7)
        _ = try? await VoteFirst.unvote(featureID: 7)
        _ = try? await VoteFirst.suggest("Dark mode", details: "The white burns.")
        _ = try? await VoteFirst.comment("Yes please", featureID: 7)
        _ = try? await VoteFirst.like(commentID: 9)
        _ = try? await VoteFirst.delete(commentID: 9)

        XCTAssertEqual(transport.requests.map(route), [
            "POST /identity",
            "GET /",
            "GET /features",
            "GET /features/7",
            "GET /features/7/comments",
            "GET /changelog",
            "GET /changelog/4",
            "POST /features/7/vote",
            "DELETE /features/7/vote",
            "POST /features",
            "POST /features/7/comments",
            "POST /comments/9/like",
            "DELETE /comments/9"
        ])
    }
}
#endif
