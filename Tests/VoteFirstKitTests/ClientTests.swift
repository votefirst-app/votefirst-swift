import Foundation
import XCTest
@testable import VoteFirstKit

#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

private let host = URL(string: "https://example.test")!

private func makeClient(
    _ transport: StubTransport,
    key: String = "vf_pk_test",
    store: TokenStore = InMemoryTokenStore()
) throws -> VoteFirstClient {
    try VoteFirstClient(project: "demo-product", key: key, host: host,
                        transport: transport, tokenStore: store)
}

final class CredentialTests: XCTestCase {
    func testASecretKeyIsRefusedAtConstruction() {
        for key in ["vf_sk_live_abc", "sk_live_abc", "", "VF_PK_upper", " vf_pk_leading"] {
            XCTAssertThrowsError(try makeClient(StubTransport([]), key: key), key) { error in
                guard case VoteFirstError.secretCredentialRefused = error else {
                    return XCTFail("\(key) threw \(error)")
                }
            }
        }
    }

    func testAnEmbedKeyIsAccepted() throws {
        XCTAssertNoThrow(try makeClient(StubTransport([]), key: "vf_pk_31e9"))
    }

    func testTheRefusalSaysWhatToUseInstead() {
        let message = VoteFirstError.secretCredentialRefused.errorDescription ?? ""
        XCTAssertTrue(message.contains("vf_pk_"), message)
    }
}

final class RequestTests: XCTestCase {
    func testTheBoardRouteIsTheProjectItself() {
        XCTAssertEqual(VoteFirstClient.routePath(project: "demo", path: ""), "api/v3/projects/demo")
        XCTAssertEqual(VoteFirstClient.routePath(project: "demo", path: "features"),
                       "api/v3/projects/demo/features")
    }

    func testEveryRequestCarriesTheKey() async throws {
        let transport = StubTransport(always: .ok(#"{"data":[],"meta":{"page":1,"per_page":20,"total":0,"total_pages":0,"has_more":false},"error":null}"#))
        let client = try makeClient(transport, key: "vf_pk_abc")

        _ = try await client.features()

        let request = try XCTUnwrap(transport.requests.first)
        XCTAssertEqual(request.value(forHTTPHeaderField: "X-API-Key"), "vf_pk_abc")
        XCTAssertNil(request.idempotencyKey)
    }

    /// The default order is the server's own, so asking for it names nothing and the request stays cacheable.
    func testTheThreadOnlyNamesAnOrderItAskedToChange() async throws {
        let page = #"{"data":[],"meta":{"page":1,"per_page":20,"total":0,"total_pages":0,"has_more":false},"error":null}"#
        let transport = StubTransport(always: .ok(page))
        let client = try makeClient(transport)

        _ = try await client.comments(featureID: 7)
        _ = try await client.comments(featureID: 7, sort: .top)

        let orders = transport.requests.map { request -> String? in
            let items = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems ?? []
            return items.first { $0.name == "sort" }?.value
        }
        XCTAssertEqual(orders, [nil, "top"])
    }

    func testAHeldTokenIsPresentedAndRenewed() async throws {
        let store = InMemoryTokenStore()
        store.setToken("tok_held", forProject: "demo-product")
        let transport = StubTransport([.created(Body.identity)])
        let client = try makeClient(transport, store: store)

        let identity = try await client.ensureIdentity()

        XCTAssertEqual(transport.requests.first?.jsonBody["anon_token"] as? String, "tok_held")
        XCTAssertEqual(identity.voterID, "anon_1")
        XCTAssertEqual(store.token(forProject: "demo-product"), "tok_1")
    }

    func testIdentityIsMintedOnceAndReused() async throws {
        let transport = StubTransport([.created(Body.identity), .ok(Body.vote)])
        let client = try makeClient(transport)

        _ = try await client.ensureIdentity()
        _ = try await client.upvote(featureID: 7)

        XCTAssertEqual(transport.requests.count, 2)
        XCTAssertEqual(transport.requests[1].value(forHTTPHeaderField: "X-VF-Anon"), "tok_1")
    }

    func testSignInSendsTheSSOTokenAndOutranksTheAnonymousOne() async throws {
        let store = InMemoryTokenStore()
        store.setToken("tok_held", forProject: "demo-product")
        let transport = StubTransport([
            .created(#"{"data":{"voter_id":"user_9","kind":"sso","anon_token":null,"display_name":"Ada","banned":false,"voted_feature_ids":[3]},"meta":null,"error":null}"#),
            .ok(Body.vote)
        ])
        let client = try makeClient(transport, store: store)

        let identity = try await client.signIn(ssoToken: "signed.by.you")
        XCTAssertEqual(identity.kind, .sso)
        XCTAssertEqual(identity.votedFeatureIDs, [3])

        _ = try await client.upvote(featureID: 7)
        XCTAssertEqual(transport.requests[1].value(forHTTPHeaderField: "X-VF-Token"), "signed.by.you")
    }

    func testForgetDropsTheStoredToken() async throws {
        let store = InMemoryTokenStore()
        let transport = StubTransport([.created(Body.identity)])
        let client = try makeClient(transport, store: store)

        _ = try await client.ensureIdentity()
        XCTAssertEqual(store.token(forProject: "demo-product"), "tok_1")

        await client.forget()
        XCTAssertNil(store.token(forProject: "demo-product"))
        let identity = await client.currentIdentity
        XCTAssertNil(identity)
    }

    func testABannedVoterIsReadFromTheirIdentity() async throws {
        let transport = StubTransport([.created(#"{"data":{"voter_id":"anon_1","kind":"anonymous","anon_token":"t","display_name":"n","banned":true,"voted_feature_ids":[]},"meta":null,"error":null}"#)])
        let client = try makeClient(transport)

        _ = try await client.ensureIdentity()
        let banned = await client.isBanned
        XCTAssertTrue(banned)
    }
}

final class ErrorMappingTests: XCTestCase {
    func testTheServerCodeReachesTheCaller() async throws {
        let transport = StubTransport([.reply(status: 401, body: Body.error("invalid_key", "this embed key is not valid"))])
        let client = try makeClient(transport)

        do {
            _ = try await client.board()
            XCTFail("no error")
        } catch let error as VoteFirstError {
            XCTAssertEqual(error.code, .invalidKey)
            XCTAssertEqual(error.failure?.status, 401)
            XCTAssertEqual(error.errorDescription, "this embed key is not valid")
        }
    }

    func testAnUnknownCodeKeepsItsRawValue() async throws {
        let transport = StubTransport([.reply(status: 418, body: Body.error("teapot", "short and stout"))])
        let client = try makeClient(transport)

        do {
            _ = try await client.board()
            XCTFail("no error")
        } catch let error as VoteFirstError {
            XCTAssertEqual(error.code, .unrecognised)
            XCTAssertEqual(error.failure?.rawCode, "teapot")
            XCTAssertEqual(error.failure?.message, "short and stout")
        }
    }

    func testAValidationFailureNamesItsField() async throws {
        let transport = StubTransport([
            .created(Body.identity),
            .reply(status: 422, body: Body.error("validation_failed", "too long", field: "heading"))
        ])
        let client = try makeClient(transport)

        do {
            _ = try await client.suggest(heading: String(repeating: "x", count: 300), description: "")
            XCTFail("no error")
        } catch let error as VoteFirstError {
            XCTAssertEqual(error.failure?.field, "heading")
        }
        XCTAssertEqual(transport.requests.count, 2, "the refusal came from the suggestion, not the mint")
    }

    func testTheRequestIdIsKeptForSupport() async throws {
        let transport = StubTransport(always: .reply(status: 500, body: Body.error("internal", "sorry"),
                                                    headers: ["X-Request-Id": "req_abc"]))
        let client = try makeClient(transport)

        do {
            _ = try await client.board()
            XCTFail("no error")
        } catch let error as VoteFirstError {
            XCTAssertEqual(error.failure?.requestID, "req_abc")
        }
    }

    func testABodyThatIsNotJSONIsReportedAsTheStatus() async throws {
        let transport = StubTransport(always: .reply(status: 502, body: "<html>bad gateway</html>"))
        let client = try makeClient(transport)

        do {
            _ = try await client.board()
            XCTFail("no error")
        } catch let error as VoteFirstError {
            XCTAssertEqual(error.failure?.status, 502)
            XCTAssertTrue(error.isRetryable)
        }
        XCTAssertEqual(transport.requests.count, VoteFirstClient.attempts,
                       "a gateway that is down is worth trying again")
    }

    func testWhatIsWorthRetryingAndWhatIsNot() {
        func failure(_ code: ErrorCode, status: Int, retryAfter: TimeInterval? = nil) -> VoteFirstError {
            .api(APIFailure(code: code, rawCode: code.rawValue, message: "", field: nil,
                            status: status, requestID: nil, retryAfter: retryAfter))
        }

        XCTAssertTrue(VoteFirstError.network("gone").isRetryable)
        XCTAssertTrue(failure(.rateLimited, status: 429, retryAfter: 3).isRetryable)
        XCTAssertTrue(failure(.serverFault, status: 500).isRetryable)
        XCTAssertTrue(failure(.alreadyExists, status: 409, retryAfter: 1).isRetryable)

        XCTAssertFalse(failure(.alreadyExists, status: 409).isRetryable)
        XCTAssertFalse(failure(.notAllowed, status: 403).isRetryable)
        XCTAssertFalse(failure(.voterBanned, status: 403).isRetryable)
        XCTAssertFalse(VoteFirstError.secretCredentialRefused.isRetryable)
    }
}

final class RetryTests: XCTestCase {
    func testEveryAttemptCarriesTheSameIdempotencyKey() async throws {
        let transport = StubTransport([
            .created(Body.identity),
            .reply(status: 503, body: Body.error("internal", "restarting"), headers: ["Retry-After": "0"]),
            .reply(status: 409, body: Body.error("already_exists", "still running"), headers: ["Retry-After": "0"]),
            .ok(Body.vote)
        ])
        let client = try makeClient(transport)

        let result = try await client.upvote(featureID: 7)
        XCTAssertTrue(result.hasVoted)

        let keys = Set(transport.requests.compactMap(\.idempotencyKey))
        XCTAssertEqual(keys.count, 1, "one key for one write, got \(keys)")
        XCTAssertEqual(transport.requests.filter { $0.idempotencyKey != nil }.count, 3)
    }

    func testTwoWritesDoNotShareAKey() async throws {
        let transport = StubTransport([.created(Body.identity), .ok(Body.vote), .ok(Body.vote)])
        let client = try makeClient(transport)

        _ = try await client.upvote(featureID: 7)
        _ = try await client.upvote(featureID: 8)

        let keys = Set(transport.requests.compactMap(\.idempotencyKey))
        XCTAssertEqual(keys.count, 2)
    }

    /// A plain conflict means the board already holds the vote asked for, so it is answered rather than retried.
    func testAPlainConflictIsAnsweredAndNotRetried() async throws {
        let transport = StubTransport([
            .created(Body.identity),
            .reply(status: 409, body: Body.error("already_exists", "you have already voted for this feature"))
        ])
        let client = try makeClient(transport)

        let vote = try await client.upvote(featureID: 7)

        XCTAssertTrue(vote.hasVoted)
        XCTAssertNil(vote.voteCount, "nothing changed, so the count the caller has still stands")
        XCTAssertEqual(transport.requests.count, 2, "one mint and one vote, no retry")
    }

    func testWithdrawingAVoteThatIsNotThereIsAnswered() async throws {
        let transport = StubTransport([
            .created(Body.identity),
            .reply(status: 409, body: Body.error("not_found", "you have not voted for this feature"))
        ])
        let client = try makeClient(transport)

        let vote = try await client.unvote(featureID: 7)

        XCTAssertFalse(vote.hasVoted)
        XCTAssertNil(vote.voteCount)
    }

    /// The same code at 404 means the feature itself is gone, which the caller has to hear.
    func testAMissingFeatureIsStillAnError() async throws {
        let transport = StubTransport([
            .created(Body.identity),
            .reply(status: 404, body: Body.error("not_found", "no feature has this id"))
        ])
        let client = try makeClient(transport)

        do {
            _ = try await client.unvote(featureID: 7)
            XCTFail("a missing feature is an error")
        } catch let error as VoteFirstError {
            XCTAssertEqual(error.failure?.status, 404)
        }
    }

    /// A read is idempotent, so retrying it costs nothing to weigh up.
    func testAReadIsRetriedTheSameWayAWriteIs() async throws {
        let transport = StubTransport([
            .reply(status: 503, body: Body.error("internal", "restarting"), headers: ["Retry-After": "0"]),
            .ok(Body.board)
        ])
        let client = try makeClient(transport)

        let board = try await client.board()
        XCTAssertEqual(board.project.slug, "demo-product")
        XCTAssertEqual(transport.requests.count, 2)
    }

    /// Waiting a minute in silence is a hang, so past a couple of seconds the caller is told.
    func testALongWaitIsHandedToTheCallerRatherThanSleptThrough() async throws {
        let transport = StubTransport(always: .reply(
            status: 429, body: Body.error("rate_limited", "rate limit reached, retry in 60 seconds"),
            headers: ["Retry-After": "60"]
        ))
        let client = try makeClient(transport)

        let started = Date()
        do {
            _ = try await client.board()
            XCTFail("no error")
        } catch let error as VoteFirstError {
            XCTAssertEqual(error.code, .rateLimited)
            XCTAssertEqual(error.failure?.retryAfter, 60)
        }
        XCTAssertEqual(transport.requests.count, 1)
        XCTAssertLessThan(Date().timeIntervalSince(started), 2)
    }

    func testAShortWaitIsSleptThrough() async throws {
        let transport = StubTransport([
            .reply(status: 429, body: Body.error("rate_limited", "one moment"), headers: ["Retry-After": "0"]),
            .created(Body.identity)
        ])
        let client = try makeClient(transport)

        let identity = try await client.ensureIdentity()
        XCTAssertEqual(identity.voterID, "anon_1")
        XCTAssertEqual(transport.requests.count, 2)
    }
}

final class CancellationTests: XCTestCase {
    func testACancelledRequestSurfacesAsCancellation() async throws {
        let transport = StubTransport(always: .failure(URLError(.cancelled)))
        let client = try makeClient(transport)

        do {
            _ = try await client.board()
            XCTFail("no error")
        } catch is CancellationError {
            // what a cancelled view is expected to see
        } catch {
            XCTFail("\(error)")
        }
    }
}
