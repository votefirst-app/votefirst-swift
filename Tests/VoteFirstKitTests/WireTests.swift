import Foundation
import XCTest
@testable import VoteFirstKit

final class WireTests: XCTestCase {
    func testBoardDecodes() throws {
        let board = try Fixture.decode(Board.self, from: "board")

        XCTAssertEqual(board.project.slug, "demo-product")
        XCTAssertFalse(board.project.showBranding)
        XCTAssertGreaterThan(board.project.voterCount, 0)

        let roadmap = try XCTUnwrap(board.boards.first { $0.kind == .roadmap })
        XCTAssertEqual(roadmap.slug, "roadmap")
        XCTAssertTrue(roadmap.columns.contains { $0.isVotable })
        XCTAssertTrue(roadmap.columns.contains { !$0.isVotable })

        let custom = try XCTUnwrap(board.boards.first { $0.kind == .custom })
        XCTAssertNil(custom.columns.first?.status)

        XCTAssertFalse(board.tags.isEmpty)
        XCTAssertTrue(board.display.allowVoting)
        XCTAssertEqual(board.theme.dark.accent, "#3871E1")
        XCTAssertEqual(board.theme.radius, "8px")
        XCTAssertTrue(board.capabilities.canVote)
    }

    func testFeatureListDecodes() throws {
        let (features, meta) = try Fixture.decodeList(Feature.self, from: "features")

        XCTAssertEqual(features.count, meta.perPage)
        XCTAssertTrue(meta.hasMore)
        XCTAssertEqual(meta.page, 1)

        let feature = try XCTUnwrap(features.first)
        XCTAssertFalse(feature.heading.isEmpty)
        XCTAssertTrue(FeatureStatus.allCases.contains(feature.status))
        XCTAssertNotNil(feature.createdAt)

        // The listing carries the same feature object the detail route does, and the fixture holds one answered feature and four unanswered.
        XCTAssertEqual(feature.developerResponse?.hasPrefix("Shipped in v2.0."), true)
        XCTAssertTrue(features.dropFirst().allSatisfy { $0.developerResponse == nil })
    }

    func testFeatureDecodes() throws {
        let feature = try Fixture.decode(Feature.self, from: "feature")

        XCTAssertEqual(feature.id, 21539)
        XCTAssertEqual(feature.status, .done)
        XCTAssertEqual(feature.board.kind, .roadmap)
        XCTAssertTrue(feature.isApproved)
        XCTAssertNotNil(feature.release)
        XCTAssertEqual(feature.progress, 100)
        XCTAssertEqual(feature.developerResponse?.hasPrefix("Shipped in v2.0."), true)
    }

    /// A null key and a missing key have to mean the same thing, or a newer SDK stops decoding an older stack.
    func testAbsentDeveloperResponseDecodesAsNil() throws {
        let json = Data("""
        {"data":{"id":1,"heading":"x","description":null,"status":"open",
        "board":{"id":0,"slug":"roadmap","name":"Roadmap","kind":"roadmap"},
        "column":{"id":1,"name":"c","color":null},"tags":[],"progress":null,
        "vote_count":0,"score":0,"score_is_weighted":false,"has_voted":false,
        "view_count":null,"comment_count":0,"is_pinned":false,"is_approved":true,
        "target_date":null,"start_date":null,"release":null,"changelog_type":null,
        "linked_feature":null,"created_at":"2026-08-19T14:09:07Z",
        "updated_at":"2026-08-19T14:09:07Z"},"meta":null,"error":null}
        """.utf8)

        let envelope = try Wire.decoder.decode(Envelope<Feature>.self, from: json)
        let feature = try XCTUnwrap(envelope.data)
        XCTAssertNil(feature.developerResponse)
        XCTAssertFalse(feature.isDenial, "a server too old to say falls back to the status, and this one is open")
    }

    /// Archiving a declined feature reports it as archived, so the status alone cannot say the answer was a refusal.
    func testAnArchivedRefusalIsStillARefusal() throws {
        let json = Data("""
        {"data":{"id":1,"heading":"x","description":null,
        "developer_response":"Not aligned with where we are taking this.","response_is_denial":true,
        "status":"archived",
        "board":{"id":0,"slug":"roadmap","name":"Roadmap","kind":"roadmap"},
        "column":{"id":-1,"name":"Archived","color":null},"tags":[],"progress":null,
        "vote_count":0,"score":0,"score_is_weighted":false,"has_voted":false,
        "view_count":null,"comment_count":0,"is_pinned":false,"is_approved":true,
        "target_date":null,"start_date":null,"release":null,"changelog_type":null,
        "linked_feature":null,"created_at":"2026-08-19T14:09:07Z",
        "updated_at":"2026-08-19T14:09:07Z"},"meta":null,"error":null}
        """.utf8)

        let feature = try XCTUnwrap(try Wire.decoder.decode(Envelope<Feature>.self, from: json).data)
        XCTAssertEqual(feature.status, .archived)
        XCTAssertTrue(feature.isDenial)
    }

    func testTimestampsAreUTC() throws {
        let feature = try Fixture.decode(Feature.self, from: "feature")
        let rendered = ISO8601DateFormatter().string(from: feature.createdAt)
        XCTAssertTrue(rendered.hasSuffix("Z"), rendered)
    }

    func testCommentsDecode() throws {
        let (comments, meta) = try Fixture.decodeList(Comment.self, from: "comments")

        XCTAssertGreaterThan(meta.total, 0)
        let comment = try XCTUnwrap(comments.first)
        XCTAssertNil(comment.parentID)
        XCTAssertFalse(comment.authorName.isEmpty)
    }

    func testRepliesDecodeOneLevelDeep() throws {
        let (comments, _) = try Fixture.decodeList(Comment.self, from: "comments_threaded")

        let parent = try XCTUnwrap(comments.first { !$0.replies.isEmpty })
        let reply = try XCTUnwrap(parent.replies.first)
        XCTAssertEqual(reply.parentID, parent.id)
        XCTAssertTrue(reply.replies.isEmpty)
    }

    func testChangelogDecodes() throws {
        let (releases, _) = try Fixture.decodeList(Release.self, from: "changelog")

        let release = try XCTUnwrap(releases.first)
        XCTAssertFalse(release.slug.isEmpty)
        XCTAssertNotNil(release.publishedAt)
        XCTAssertNotNil(release.bodyHTML)
        XCTAssertFalse(release.features.isEmpty)
    }

    func testReleaseDecodes() throws {
        let release = try Fixture.decode(Release.self, from: "release")

        XCTAssertEqual(release.id, 910)
        XCTAssertEqual(release.features.first?.changelogType, "improvement")
    }

    func testIdentityDecodes() throws {
        let identity = try Fixture.decode(Identity.self, from: "identity")

        XCTAssertTrue(identity.voterID.hasPrefix("anon_"))
        XCTAssertEqual(identity.kind, .anonymous)
        XCTAssertNotNil(identity.anonToken)
        XCTAssertFalse(identity.banned)
        XCTAssertTrue(identity.votedFeatureIDs.isEmpty)
    }

    func testWriteResultsDecode() throws {
        let vote = try Fixture.decode(VoteResult.self, from: "vote")
        XCTAssertTrue(vote.hasVoted)

        let unvote = try Fixture.decode(VoteResult.self, from: "unvote")
        XCTAssertFalse(unvote.hasVoted)
        XCTAssertEqual(unvote.featureID, vote.featureID)
        XCTAssertEqual(unvote.voteCount, (vote.voteCount ?? 0) - 1)

        let comment = try Fixture.decode(Comment.self, from: "comment")
        XCTAssertTrue(comment.isOwn)

        let like = try Fixture.decode(LikeResult.self, from: "like")
        XCTAssertTrue(like.hasLiked)
        XCTAssertEqual(like.likeCount, 1)

        let deleted = try Fixture.decode(CommentDeleted.self, from: "comment_deleted")
        XCTAssertTrue(deleted.deleted)
    }

    func testErrorsDecode() throws {
        let cases: [(String, ErrorCode)] = [
            ("error_invalid_key", .invalidKey),
            ("error_identity_required", .identityRequired),
            ("error_validation", .validationFailed),
            ("error_not_found", .notFound)
        ]

        for (name, expected) in cases {
            let wire = try Fixture.failure(from: name)
            XCTAssertEqual(ErrorCode(rawValue: wire.code), expected, name)
            XCTAssertFalse(wire.message.isEmpty, name)
        }

        XCTAssertEqual(try Fixture.failure(from: "error_validation").field, "scope")
    }

    /// The server can add a column status or board kind, which must cost one unrecognised value rather than the whole document.
    func testUnknownVocabularyDoesNotFailTheDecode() throws {
        let json = Data("""
        {"data":{"id":1,"heading":"x","description":null,"status":"shipped_to_orbit",
        "board":{"id":0,"slug":"roadmap","name":"Roadmap","kind":"seasonal"},
        "column":{"id":1,"name":"c","color":null},"tags":[],"progress":null,
        "vote_count":0,"score":0,"score_is_weighted":false,"has_voted":false,
        "view_count":null,"comment_count":0,"is_pinned":false,"is_approved":true,
        "target_date":null,"start_date":null,"release":null,"changelog_type":null,
        "linked_feature":null,"created_at":"2026-08-19T14:09:07Z",
        "updated_at":"2026-08-19T14:09:07Z"},"meta":null,"error":null}
        """.utf8)

        let envelope = try Wire.decoder.decode(Envelope<Feature>.self, from: json)
        let feature = try XCTUnwrap(envelope.data)
        XCTAssertEqual(feature.status.rawValue, "shipped_to_orbit")
        XCTAssertEqual(feature.board.kind.rawValue, "seasonal")
        XCTAssertFalse(FeatureStatus.allCases.contains(feature.status))
    }

    func testFractionalSecondsAreAccepted() throws {
        let json = Data(#"{"data":"2026-08-19T14:09:07.482Z","meta":null,"error":null}"#.utf8)
        let envelope = try Wire.decoder.decode(Envelope<Date>.self, from: json)
        XCTAssertNotNil(envelope.data)
    }

    func testAMalformedTimestampThrows() {
        let json = Data(#"{"data":"19 August 2026","meta":null,"error":null}"#.utf8)
        XCTAssertThrowsError(try Wire.decoder.decode(Envelope<Date>.self, from: json))
    }
}
