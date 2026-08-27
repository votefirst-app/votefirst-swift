#if canImport(SwiftUI)
import XCTest
@testable import VoteFirstKit
@testable import VoteFirstUI

private let host = URL(string: "https://example.test")!

final class BoardPreferenceStoreTests: XCTestCase {
    func testAFreshReaderSeesEveryStageTheBoardPublishes() {
        let preferences = BoardPreferences()
        XCTAssertTrue(preferences.shows(.open))
        XCTAssertTrue(preferences.shows(.inProgress))
        XCTAssertTrue(preferences.shows(.done))
        XCTAssertTrue(preferences.shows(.planned))
        XCTAssertTrue(preferences.shows(.denied), "the board's own show_denied decides this one")
        XCTAssertFalse(preferences.shows(.archived))
    }

    func testWhatWasTurnedOnSurvivesARelaunch() {
        let project = "preferences-\(UUID().uuidString)"
        var preferences = BoardPreferences()
        preferences.show(.archived, true)
        preferences.show(.done, false)
        preferences.sort = .new
        PreferenceStore(project: project).save(preferences)

        let reopened = PreferenceStore(project: project).load()
        XCTAssertEqual(reopened, preferences)
        XCTAssertTrue(reopened.shows(.archived))
        XCTAssertFalse(reopened.shows(.done))
        XCTAssertEqual(reopened.sort, .new)

        PreferenceStore(project: project).save(BoardPreferences())
    }

    func testAMissingFileIsTheDefault() {
        XCTAssertEqual(PreferenceStore(project: "never-written-\(UUID().uuidString)").load(),
                       BoardPreferences())
    }
}

@MainActor
final class BoardStageTests: XCTestCase {
    private func makeModel(_ body: String) throws -> BoardModel {
        let client = try VoteFirstClient(project: "stages-\(UUID().uuidString)",
                                         key: "vf_pk_test", host: host,
                                         transport: StubTransport(always: .ok(body)),
                                         tokenStore: InMemoryTokenStore())
        return BoardModel(client: client)
    }

    func testStagesReadFromWhatShippedBackToWhatWasAskedFor() async throws {
        let model = try makeModel(Body.stagedBoard)
        await model.load()

        XCTAssertEqual(model.stages.map(\.name),
                       ["Completed", "In Progress", "In Review", "Suggestions", "Denied"])
        XCTAssertEqual(model.stages.map(\.status),
                       [.done, .inProgress, .planned, .open, .denied])
    }

    func testTheStagesOnShowAreTheReadersOwnChoice() async throws {
        let model = try makeModel(Body.stagedBoard)
        await model.load()

        XCTAssertEqual(model.shownStages.map(\.name),
                       ["Completed", "In Progress", "In Review", "Suggestions", "Denied"])

        model.preferences.show(.planned, false)
        XCTAssertEqual(model.shownStages.map(\.name),
                       ["Completed", "In Progress", "Suggestions", "Denied"])
    }

    func testABoardThatHidesDeniedDoesNotOfferItAtAll() async throws {
        let hidden = Body.stagedBoard.replacingOccurrences(of: "\"show_denied\":true",
                                                           with: "\"show_denied\":false")
        let model = try makeModel(hidden)
        await model.load()

        XCTAssertFalse(model.stages.contains { $0.status == .denied })
    }

    /// An empty status list is every status rather than a filter, so the last one on cannot be turned off.
    func testTheLastStageOnCannotBeTurnedOff() async throws {
        let model = try makeModel(Body.stagedBoard)
        await model.load()

        model.preferences.show(.done, false)
        model.preferences.show(.inProgress, false)
        model.preferences.show(.planned, false)
        model.preferences.show(.denied, false)

        XCTAssertEqual(model.shownStages.map(\.status), [.open])
        XCTAssertTrue(model.isLastShown(.open))
        XCTAssertFalse(model.isLastShown(.done), "one already off is not the last one on")
    }

    func testABoardWithNoRoadmapOffersNoStages() async throws {
        let model = try makeModel(Body.board)
        await model.load()

        XCTAssertTrue(model.stages.isEmpty)
        XCTAssertTrue(model.shownStages.isEmpty)
    }
}
#endif
