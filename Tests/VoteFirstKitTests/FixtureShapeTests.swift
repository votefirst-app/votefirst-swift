import Foundation
import XCTest
@testable import VoteFirstKit

/// The shape is asserted rather than the decode, because every property this package cannot find is optional and a stale capture passes.
final class FixtureShapeTests: XCTestCase {
    private static let featureKeys: Set<String> = [
        "id", "heading", "description", "developer_response", "status", "board", "column",
        "tags", "progress", "vote_count", "score", "score_is_weighted", "has_voted",
        "view_count", "comment_count", "is_pinned", "is_approved", "target_date",
        "start_date", "release", "changelog_type", "linked_feature", "created_at",
        "updated_at",
    ]

    private func payload(_ name: String) throws -> Any {
        let root = try JSONSerialization.jsonObject(with: Fixture.data(name)) as? [String: Any]
        return try XCTUnwrap(root?["data"], "\(name).json carried no data")
    }

    func testTheFeatureFixtureCarriesEveryKeyTheWireSends() throws {
        let feature = try XCTUnwrap(payload("feature") as? [String: Any])
        XCTAssertEqual(Set(feature.keys), Self.featureKeys)
    }

    func testEveryFeatureInTheListFixtureCarriesEveryKey() throws {
        let list = try XCTUnwrap(payload("features") as? [[String: Any]])
        XCTAssertFalse(list.isEmpty, "the list fixture has no features in it")
        for (index, feature) in list.enumerated() {
            XCTAssertEqual(Set(feature.keys), Self.featureKeys, "feature \(index) in features.json")
        }
    }

    /// The one the recapture was for, asserted on its own so a failure says what is missing.
    func testTheListFixtureAnswersAtLeastOneFeature() throws {
        let list = try XCTUnwrap(payload("features") as? [[String: Any]])
        let answered = list.filter { !($0["developer_response"] is NSNull) && $0["developer_response"] != nil }
        XCTAssertFalse(answered.isEmpty, "no feature in features.json carries a developer response")
    }

    func testTheBoardFixtureCarriesEveryKeyTheDocumentSends() throws {
        let board = try XCTUnwrap(payload("board") as? [String: Any])
        XCTAssertEqual(Set(board.keys), ["project", "boards", "tags", "display", "theme", "capabilities"])

        let project = try XCTUnwrap(board["project"] as? [String: Any])
        XCTAssertEqual(Set(project.keys), ["name", "slug", "description", "logo_url", "banner_url",
                                           "currency_symbol", "show_branding", "voter_count"])

        let entries = try XCTUnwrap(board["boards"] as? [[String: Any]])
        XCTAssertFalse(entries.isEmpty)
        for entry in entries {
            XCTAssertEqual(Set(entry.keys), ["id", "slug", "name", "kind", "columns"])
            for column in try XCTUnwrap(entry["columns"] as? [[String: Any]]) {
                XCTAssertEqual(Set(column.keys), ["id", "name", "color", "position", "status", "is_votable"])
            }
        }

        XCTAssertEqual(Set(try XCTUnwrap(board["capabilities"] as? [String: Any]).keys),
                       ["can_vote", "can_comment", "can_suggest", "can_like"])
    }

    /// The four shapes the gate did not cover: display, theme, identity and the write results.
    func testTheDisplayAndThemeCarryEveryKey() throws {
        let board = try XCTUnwrap(payload("board") as? [String: Any])
        XCTAssertEqual(Set(try XCTUnwrap(board["display"] as? [String: Any]).keys),
                       ["show_votes", "show_views", "show_comments", "show_progress",
                        "show_denied", "show_archived", "allow_voting", "allow_comments",
                        "allow_suggestions", "score_is_weighted", "default_mode"])

        let theme = try XCTUnwrap(board["theme"] as? [String: Any])
        XCTAssertEqual(Set(theme.keys), ["dark", "light", "font", "radius"])
        for mode in ["dark", "light"] {
            XCTAssertEqual(Set(try XCTUnwrap(theme[mode] as? [String: Any]).keys),
                           ["background", "text", "text_secondary", "accent",
                            "card_background", "border"], mode)
        }

        for tag in try XCTUnwrap(board["tags"] as? [[String: Any]]) {
            XCTAssertEqual(Set(tag.keys), ["id", "name"])
        }
    }

    func testTheIdentityFixtureCarriesEveryKey() throws {
        XCTAssertEqual(Set(try XCTUnwrap(payload("identity") as? [String: Any]).keys),
                       ["voter_id", "kind", "anon_token", "display_name", "banned",
                        "voted_feature_ids"])
    }

    func testTheWriteResultFixturesCarryEveryKey() throws {
        for name in ["vote", "unvote"] {
            XCTAssertEqual(Set(try XCTUnwrap(payload(name) as? [String: Any]).keys),
                           ["feature_id", "has_voted", "vote_count", "score"], name)
        }
        XCTAssertEqual(Set(try XCTUnwrap(payload("like") as? [String: Any]).keys),
                       ["comment_id", "has_liked", "like_count"])
        XCTAssertEqual(Set(try XCTUnwrap(payload("comment_deleted") as? [String: Any]).keys),
                       ["deleted", "feature_id", "comment_count"])
    }

    func testTheReleaseFixturesCarryEveryKey() throws {
        let keys: Set<String> = ["id", "name", "slug", "body", "body_html", "published_at",
                                 "is_featured", "view_count", "features"]
        let featureKeys: Set<String> = ["id", "heading", "vote_count", "changelog_type"]
        XCTAssertEqual(Set(try XCTUnwrap(payload("release") as? [String: Any]).keys), keys)
        for release in try XCTUnwrap(payload("changelog") as? [[String: Any]]) {
            XCTAssertEqual(Set(release.keys), keys)
            for feature in try XCTUnwrap(release["features"] as? [[String: Any]]) {
                XCTAssertEqual(Set(feature.keys), featureKeys)
            }
        }
    }

    func testTheCommentFixturesCarryEveryKey() throws {
        let keys: Set<String> = ["id", "feature_id", "parent_id", "author_name", "author_role",
                                 "content", "like_count", "has_liked", "is_own", "replies",
                                 "created_at"]
        XCTAssertEqual(Set(try XCTUnwrap(payload("comment") as? [String: Any]).keys), keys)
        for comment in try XCTUnwrap(payload("comments") as? [[String: Any]]) {
            XCTAssertEqual(Set(comment.keys), keys)
        }
    }
}
