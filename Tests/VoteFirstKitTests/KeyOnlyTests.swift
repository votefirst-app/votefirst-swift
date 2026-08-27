import Foundation
import XCTest
@testable import VoteFirstKit

private let host = URL(string: "https://example.test")!

private let emptyPage = """
{"data":[],"meta":{"page":1,"per_page":20,"total":0,"total_pages":0,"has_more":false},"error":null}
"""

private func keyOnlyClient(_ transport: StubTransport, key: String = "vf_pk_abc") throws -> VoteFirstClient {
    try VoteFirstClient(key: key, host: host, transport: transport, tokenStore: InMemoryTokenStore())
}

/// A client handed only a key finds out which board it belongs to and keeps the answer, so one value is enough.
final class KeyOnlySetupTests: XCTestCase {
    func testTheKeyNamesItsOwnBoard() async throws {
        let transport = StubTransport([.ok(Body.board)], then: .ok(emptyPage))
        let client = try keyOnlyClient(transport)

        _ = try await client.features()

        XCTAssertEqual(transport.requests.count, 2)
        XCTAssertEqual(transport.requests[0].url?.path, "/api/v3/board")
        XCTAssertEqual(transport.requests[1].url?.path, "/api/v3/projects/demo-product/features")
    }

    func testTheSlugIsAskedForOnce() async throws {
        let transport = StubTransport([.ok(Body.board)], then: .ok(emptyPage))
        let client = try keyOnlyClient(transport)

        _ = try await client.features()
        _ = try await client.changelog()

        XCTAssertEqual(transport.requests.count, 3)
        XCTAssertEqual(transport.requests[2].url?.path, "/api/v3/projects/demo-product/changelog")
    }

    func testTheBoardCallIsTheOneThatResolvesIt() async throws {
        let transport = StubTransport(always: .ok(Body.board))
        let client = try keyOnlyClient(transport)

        _ = try await client.board()

        XCTAssertEqual(transport.requests.count, 1)
        XCTAssertEqual(transport.requests[0].url?.path, "/api/v3/board")
    }

    /// A voter whose store moved directory when the slug arrived would be a different voter, so the name is fixed at construction.
    func testWhatThisDeviceStoresIsNamedBeforeTheSlugIsKnown() async throws {
        let transport = StubTransport(always: .ok(Body.board))
        let client = try keyOnlyClient(transport)

        let scope = client.project
        XCTAssertTrue(scope.hasPrefix("key-"), scope)

        _ = try await client.board()
        XCTAssertEqual(client.project, scope)

        let same = try keyOnlyClient(StubTransport([]))
        XCTAssertEqual(same.project, scope)

        let other = try keyOnlyClient(StubTransport([]), key: "vf_pk_other")
        XCTAssertNotEqual(other.project, scope)
    }

    func testNamingTheProjectSkipsTheLookup() async throws {
        let transport = StubTransport(always: .ok(emptyPage))
        let client = try VoteFirstClient(project: "demo-product", key: "vf_pk_abc", host: host,
                                         transport: transport, tokenStore: InMemoryTokenStore())

        _ = try await client.features()

        XCTAssertEqual(transport.requests.count, 1)
        XCTAssertEqual(transport.requests[0].url?.path, "/api/v3/projects/demo-product/features")
        XCTAssertEqual(client.project, "demo-product")
    }

    func testASecretKeyIsStillRefused() {
        XCTAssertThrowsError(try VoteFirstClient(key: "vf_sk_live")) { error in
            guard case VoteFirstError.secretCredentialRefused = error else {
                return XCTFail("threw \(error)")
            }
        }
    }
}
