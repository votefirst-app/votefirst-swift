import Foundation
import XCTest
@testable import VoteFirstKit

final class QueryTests: XCTestCase {
    private func items(_ query: FeatureQuery) -> [String: [String]] {
        query.queryItems.reduce(into: [:]) { result, item in
            result[item.name, default: []].append(item.value ?? "")
        }
    }

    func testTheDefaultIsTheTopOfTheRoadmap() {
        let built = items(FeatureQuery())
        XCTAssertEqual(built["sort"], ["top"])
        XCTAssertEqual(built["page"], ["1"])
        XCTAssertEqual(built["per_page"], ["20"])
        XCTAssertNil(built["board"])
        XCTAssertNil(built["scope"])
        XCTAssertNil(built["column"])
    }

    func testEachScopeSendsOnlyItsOwnParameters() {
        XCTAssertNil(items(FeatureQuery(scope: .roadmap))["board"])

        let board = items(FeatureQuery(scope: .board("product-roadmap-q3")))
        XCTAssertEqual(board["board"], ["product-roadmap-q3"])
        XCTAssertNil(board["scope"])

        let every = items(FeatureQuery(scope: .everyBoard))
        XCTAssertEqual(every["scope"], ["project"])
        XCTAssertNil(every["board"])
    }

    /// The server refuses scope=project beside a column, so the query never sends the pair.
    func testAColumnIsDroppedWhenLookingAcrossEveryBoard() {
        XCTAssertNil(items(FeatureQuery(scope: .everyBoard, column: 5))["column"])
        XCTAssertEqual(items(FeatureQuery(scope: .roadmap, column: 5))["column"], ["5"])
        XCTAssertEqual(items(FeatureQuery(scope: .board("b"), column: 5))["column"], ["5"])
    }

    func testTheArchiveIsColumnMinusOne() {
        XCTAssertEqual(items(FeatureQuery(column: -1))["column"], ["-1"])
    }

    func testTagsAndStatusesRepeat() {
        let built = items(FeatureQuery(tagIDs: [3, 9], statuses: [.open, .inProgress]))
        XCTAssertEqual(built["tag"], ["3", "9"])
        XCTAssertEqual(built["status"], ["open", "in_progress"])
    }

    func testAnEmptySearchIsNotSent() {
        XCTAssertNil(items(FeatureQuery(search: ""))["q"])
        XCTAssertNil(items(FeatureQuery(search: nil))["q"])
        XCTAssertEqual(items(FeatureQuery(search: "dark mode"))["q"], ["dark mode"])
    }

    func testPageSizeIsHeldToWhatTheServerAccepts() {
        XCTAssertEqual(items(FeatureQuery(perPage: 500))["per_page"], ["100"])
        XCTAssertEqual(items(FeatureQuery(perPage: 0))["per_page"], ["1"])
        XCTAssertEqual(items(FeatureQuery(perPage: -4))["per_page"], ["1"])
        XCTAssertEqual(items(FeatureQuery(page: 0))["page"], ["1"])
    }

    func testEverySortReachesTheWire() {
        for sort in FeatureQuery.Sort.allCases {
            XCTAssertEqual(items(FeatureQuery(sort: sort))["sort"], [sort.rawValue])
        }
    }

    func testTurningToTheNextPageKeepsTheRestOfTheQuery() {
        let query = FeatureQuery(sort: .new, scope: .board("b"), tagIDs: [1], search: "x")
        let next = query.page(4)

        XCTAssertEqual(next.page, 4)
        XCTAssertEqual(next.sort, .new)
        XCTAssertEqual(next.scope, .board("b"))
        XCTAssertEqual(next.tagIDs, [1])
        XCTAssertEqual(next.search, "x")
    }

    func testAPageKnowsWhetherThereIsMore() {
        let more = Page(items: [1, 2], meta: PageMeta(page: 1, perPage: 2, total: 5, totalPages: 3, hasMore: true))
        XCTAssertEqual(more.nextPage, 2)

        let last = Page(items: [5], meta: PageMeta(page: 3, perPage: 2, total: 5, totalPages: 3, hasMore: false))
        XCTAssertNil(last.nextPage)
    }
}
