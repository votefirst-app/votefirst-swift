#if canImport(SwiftUI)
import XCTest
@testable import VoteFirstKit
@testable import VoteFirstUI

private func comment(_ id: Int, by author: String) -> Comment {
    Comment(id: id, parentID: nil, featureID: 1, content: "x", authorName: author,
            authorRole: nil, isOwn: false, likeCount: 0, hasLiked: false,
            createdAt: Date(timeIntervalSince1970: 0), replies: [])
}

final class SafetyStoreTests: XCTestCase {
    func testWhatIsHiddenSurvivesARelaunch() {
        let project = "safety-test-\(UUID().uuidString)"
        var list = SafetyList()
        list.blockedAuthors.insert("GentleWolf_123")
        list.hiddenComments.insert(76139)
        list.hiddenFeatures.insert(21519)
        SafetyStore(project: project).save(list)

        let reopened = SafetyStore(project: project).load()
        XCTAssertEqual(reopened, list)

        SafetyStore(project: project).save(SafetyList())
        XCTAssertTrue(SafetyStore(project: project).load().isEmpty)
    }

    func testAMissingFileIsAnEmptyList() {
        XCTAssertTrue(SafetyStore(project: "never-written-\(UUID().uuidString)").load().isEmpty)
    }
}

@MainActor
final class SafetyModelTests: XCTestCase {
    private var project = ""

    override func setUp() {
        project = "safety-model-\(UUID().uuidString)"
    }

    override func tearDown() {
        SafetyStore(project: project).save(SafetyList())
    }

    private func makeModel() throws -> BoardModel {
        let client = try VoteFirstClient(
            project: project, key: "vf_pk_test",
            host: URL(string: "https://example.test")!,
            transport: StubTransport(always: .reply(status: 500, body: "{}")),
            tokenStore: InMemoryTokenStore()
        )
        return BoardModel(client: client)
    }

    func testBlockingAnAuthorHidesEveryCommentTheyWrote() throws {
        let model = try makeModel()
        let theirs = comment(1, by: "GentleWolf_123")
        let someoneElse = comment(2, by: "BraveOtter_9")

        XCTAssertFalse(model.isHidden(theirs))

        model.block(author: "GentleWolf_123")

        XCTAssertTrue(model.isHidden(theirs))
        XCTAssertTrue(model.isHidden(comment(3, by: "GentleWolf_123")))
        XCTAssertFalse(model.isHidden(someoneElse))
    }

    func testABlockCanBeUndone() throws {
        let model = try makeModel()
        model.block(author: "GentleWolf_123")
        model.unblock(author: "GentleWolf_123")
        XCTAssertFalse(model.isHidden(comment(1, by: "GentleWolf_123")))
    }

    func testReportingHidesTheOneThingAtOnce() throws {
        let model = try makeModel()
        model.report(.comment(1, author: "GentleWolf_123"))

        XCTAssertTrue(model.isHidden(comment(1, by: "GentleWolf_123")))
        XCTAssertFalse(model.isHidden(comment(2, by: "GentleWolf_123")),
                       "reporting one comment is not blocking its author")
    }

    func testWhatWasHiddenIsStillHiddenAfterANewModelOverTheSameProject() throws {
        let first = try makeModel()
        first.block(author: "GentleWolf_123")
        first.report(.feature(21519))

        let second = try makeModel()
        XCTAssertTrue(second.isHidden(comment(1, by: "GentleWolf_123")))
        XCTAssertEqual(second.safety.hiddenFeatures, [21519])
    }

    func testShowingReportedThingsAgainKeepsTheBlocks() throws {
        let model = try makeModel()
        model.block(author: "GentleWolf_123")
        model.report(.feature(21519))
        model.report(.comment(4, author: "BraveOtter_9"))

        model.unhideReported()

        XCTAssertTrue(model.safety.hiddenFeatures.isEmpty)
        XCTAssertTrue(model.safety.hiddenComments.isEmpty)
        XCTAssertTrue(model.isHidden(comment(1, by: "GentleWolf_123")))
    }

    func testAReportNamesWhatItIsAboutAndWhy() {
        let feature = SafetySubject.feature(21519).reportBody(project: "demo-product", reason: "Spam")
        XCTAssertTrue(feature.contains("feature 21519"), feature)
        XCTAssertTrue(feature.contains("Spam"), feature)

        let comment = SafetySubject.comment(9, author: "GentleWolf_123")
            .reportBody(project: "demo-product", reason: "Off topic")
        XCTAssertTrue(comment.contains("GentleWolf_123"), comment)
        XCTAssertTrue(comment.contains("Off topic"), comment)
    }

    func testEveryReasonIsShortEnoughToRead() {
        XCTAssertEqual(SafetyMenu.Reason.allCases.count, 4)
        for reason in SafetyMenu.Reason.allCases {
            XCTAssertLessThanOrEqual(reason.rawValue.count, 20, reason.rawValue)
        }
    }
}
#endif
