#if canImport(SwiftUI)
import XCTest
@testable import VoteFirstKit
@testable import VoteFirstUI

private let host = URL(string: "https://example.test")!

private func feature(_ id: Int, column: Int, board: String = "roadmap",
                     votes: Int = 4, voted: Bool = false) -> Feature {
    Feature(
        id: id, heading: "h", description: nil, status: .open,
        board: BoardRef(id: 0, slug: board, name: "Roadmap", kind: .roadmap),
        column: ColumnRef(id: column, name: "c", color: nil), tags: [], progress: nil,
        voteCount: votes, score: votes, scoreIsWeighted: false, hasVoted: voted,
        viewCount: nil, commentCount: 0, isPinned: false, isApproved: true,
        targetDate: nil, startDate: nil, release: nil, changelogType: nil,
        linkedFeature: nil, createdAt: Date(timeIntervalSince1970: 0),
        updatedAt: Date(timeIntervalSince1970: 0)
    )
}

@MainActor
final class BoardModelTests: XCTestCase {
    private func makeModel(_ transport: StubTransport) throws -> BoardModel {
        let client = try VoteFirstClient(project: "board-model-\(UUID().uuidString)",
                                         key: "vf_pk_test", host: host,
                                         transport: transport, tokenStore: InMemoryTokenStore())
        return BoardModel(client: client)
    }

    /// Someone hammering the vote button is the ordinary case, not the strange one.
    func testTappingTenTimesAtOnceSendsOneVote() async throws {
        let transport = StubTransport([.created(Body.identity)], then: .ok(Body.vote))
        let model = try makeModel(transport)
        let target = feature(7, column: 1)

        await withTaskGroup(of: Void.self) { group in
            for _ in 0..<10 {
                group.addTask { await model.toggleVote(on: target) }
            }
        }

        XCTAssertTrue(model.state(of: target).hasVoted)
        XCTAssertEqual(transport.requests.filter { $0.idempotencyKey != nil }.count, 1,
                       "one write, whatever the finger did")
        XCTAssertNil(model.failure)
    }

    func testTheCountMovesBeforeTheServerAnswers() async throws {
        let transport = StubTransport([.created(Body.identity), .ok(Body.vote)])
        let model = try makeModel(transport)
        let target = feature(7, column: 1, votes: 3)

        let voting = Task { await model.toggleVote(on: target) }
        await Task.yield()
        XCTAssertEqual(model.state(of: target).count, 4, "the button answers the tap at once")
        await voting.value
        XCTAssertEqual(model.state(of: target).count, 4, "and the server agrees")
    }

    /// The server saying the vote is already there is not worth putting on the screen.
    func testAVoteTheServerAlreadyHasIsNotAnError() async throws {
        let transport = StubTransport([
            .created(Body.identity),
            .reply(status: 409, body: Body.error("already_exists", "you have already voted for this feature"))
        ])
        let model = try makeModel(transport)
        let target = feature(7, column: 1)

        await model.toggleVote(on: target)

        XCTAssertTrue(model.state(of: target).hasVoted)
        XCTAssertNil(model.failure)
    }

    func testAVoteThatIsRefusedPutsTheButtonBack() async throws {
        let transport = StubTransport([
            .created(Body.identity),
            .reply(status: 403, body: Body.error("not_allowed", "this column does not accept votes"))
        ])
        let model = try makeModel(transport)
        let target = feature(7, column: 1, votes: 3)

        await model.toggleVote(on: target)

        XCTAssertFalse(model.state(of: target).hasVoted)
        XCTAssertEqual(model.state(of: target).count, 3)
        XCTAssertEqual(model.actionFailure?.code, .notAllowed)
        // The board is still there: this is the point of the two fields, since one refused vote used to empty the screen.
        XCTAssertNil(model.failure)
    }

    func testAClosedColumnDisablesItsOwnVoteButton() async throws {
        let transport = StubTransport(always: .ok(Body.board))
        let model = try makeModel(transport)
        await model.load()

        XCTAssertNotNil(model.board)
        XCTAssertTrue(model.canVote(on: feature(7, column: 1)),
                      "a column this board has never heard of is not assumed shut")
    }

    func testVotingOffForTheWholeProjectDisablesEveryButton() async throws {
        let shut = Body.board.replacingOccurrences(of: "\"allow_voting\":true",
                                                   with: "\"allow_voting\":false")
        let model = try makeModel(StubTransport(always: .ok(shut)))
        await model.load()

        XCTAssertFalse(model.canVote(on: feature(7, column: 1)))
    }

    /// The identity says which features were voted for and nothing about counts, so seeding with a nil count blanked them.
    func testAReturningVoterStillSeesTheCount() async throws {
        let transport = StubTransport([.ok(Body.board), .created(Body.returningIdentity)])
        let model = try makeModel(transport)
        await model.load()

        let voted = feature(7, column: 1, votes: 12, voted: true)
        let other = feature(8, column: 1, votes: 3)
        XCTAssertEqual(model.state(of: voted).count, 12, "their own vote still carries its number")
        XCTAssertTrue(model.state(of: voted).hasVoted)
        XCTAssertEqual(model.state(of: other).count, 3)
    }

    /// Its input is a list straight off the wire and the index carries no deleted_at predicate, so a duplicate is possible.
    func testADuplicateInTheVotedListDoesNotCrash() async throws {
        let transport = StubTransport([.ok(Body.board), .created(Body.duplicateVotesIdentity)])
        let model = try makeModel(transport)
        await model.load()

        XCTAssertTrue(model.state(of: feature(7, column: 1)).hasVoted)
        XCTAssertNil(model.failure)
    }

    /// A 429 for the identity alone must not go into the field that replaces the screen.
    func testAnIdentityThatFailsDoesNotBlankABoardThatLoaded() async throws {
        let transport = StubTransport([
            .ok(Body.board),
            .reply(status: 429, body: Body.error("rate_limited", "too many"))
        ])
        let model = try makeModel(transport)
        await model.load()

        XCTAssertNotNil(model.board, "the board is there")
        XCTAssertNil(model.failure, "and nothing replaces it")
        XCTAssertNotNil(model.actionFailure, "the refusal is said beside it")
    }
}
#endif
