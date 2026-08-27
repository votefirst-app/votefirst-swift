import Dispatch
import Foundation
import XCTest
@testable import VoteFirstKit

#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

final class TokenStoreTests: XCTestCase {
    func testAProjectKeepsItsOwnToken() {
        let store = InMemoryTokenStore()
        store.setToken("a", forProject: "one")
        store.setToken("b", forProject: "two")

        XCTAssertEqual(store.token(forProject: "one"), "a")
        XCTAssertEqual(store.token(forProject: "two"), "b")
        XCTAssertNil(store.token(forProject: "three"))
    }

    func testWritingNilForgets() {
        let store = InMemoryTokenStore()
        store.setToken("a", forProject: "one")
        store.setToken(nil, forProject: "one")

        XCTAssertNil(store.token(forProject: "one"))
    }

    func testTheStoreIsSafeToTouchFromEverywhereAtOnce() {
        let store = InMemoryTokenStore()
        DispatchQueue.concurrentPerform(iterations: 500) { index in
            store.setToken("token-\(index)", forProject: "p-\(index % 7)")
            _ = store.token(forProject: "p-\(index % 7)")
        }

        for slot in 0..<7 {
            XCTAssertNotNil(store.token(forProject: "p-\(slot)"))
        }
    }
}

final class StorageDirectoryTests: XCTestCase {
    func testASlugThatIsNotAPathBecomesOne() {
        XCTAssertEqual(VoteFirstStorage.safe("demo-product"), "demo-product")
        XCTAssertEqual(VoteFirstStorage.safe("../../etc/passwd"), "______etc_passwd")
        XCTAssertEqual(VoteFirstStorage.safe(""), "project")
        XCTAssertEqual(VoteFirstStorage.safe("a b/c"), "a_b_c")
    }
}

final class OutboxTests: XCTestCase {
    private func write(_ id: String, path: String = "features/1/vote") -> PendingWrite {
        PendingWrite(id: id, method: "POST", path: path, body: nil, queuedAt: Date(timeIntervalSince1970: 0))
    }

    func testTheKeyIsTheIdentity() {
        XCTAssertEqual(write("abc").idempotencyKey, "abc")
    }

    func testQueuedWritesSurviveANewOutboxOverTheSameProject() async {
        let project = "outbox-test-\(UUID().uuidString)"
        let first = Outbox(project: project)
        await first.append(write("one"))
        await first.append(write("two", path: "features"))

        let second = Outbox(project: project)
        let pending = await second.pending()

        XCTAssertEqual(pending.map(\.id), ["one", "two"])
        XCTAssertEqual(pending.last?.path, "features")

        await second.clear()
        let cleared = await Outbox(project: project).pending()
        XCTAssertTrue(cleared.isEmpty)
    }

    func testTheSameKeyIsNotQueuedTwice() async {
        let outbox = Outbox(project: "outbox-test-\(UUID().uuidString)")
        await outbox.append(write("one"))
        await outbox.append(write("one"))

        let pending = await outbox.pending()
        XCTAssertEqual(pending.count, 1)
        await outbox.clear()
    }

    func testRemovingOneLeavesTheRest() async {
        let outbox = Outbox(project: "outbox-test-\(UUID().uuidString)")
        await outbox.append(write("one"))
        await outbox.append(write("two"))
        await outbox.remove(id: "one")

        let pending = await outbox.pending()
        XCTAssertEqual(pending.map(\.id), ["two"])
        await outbox.clear()
    }
}

final class OfflineWriteTests: XCTestCase {
    private let project = "offline-test"

    override func setUp() async throws {
        await Outbox(project: project).clear()
    }

    override func tearDown() async throws {
        await Outbox(project: project).clear()
    }

    func testAWriteThatNeverReachedTheServerIsQueued() async throws {
        let transport = StubTransport([.created(Body.identity), .offline(), .offline(), .offline()])
        let client = try VoteFirstClient(project: project, key: "vf_pk_test",
                                         host: URL(string: "https://example.test")!,
                                         transport: transport, tokenStore: InMemoryTokenStore())

        do {
            _ = try await client.upvote(featureID: 7)
            XCTFail("no error")
        } catch let error as VoteFirstError {
            guard case .network = error else { return XCTFail("\(error)") }
        }

        let pending = await client.pendingWrites()
        XCTAssertEqual(pending.count, 1)
        XCTAssertEqual(pending.first?.path, "features/7/vote")
        XCTAssertEqual(pending.first?.method, "POST")
    }

    func testTheReplayCarriesTheKeyTheWriteWasFirstAttemptedWith() async throws {
        let transport = StubTransport([.created(Body.identity), .offline(), .offline(), .offline()])
        let host = URL(string: "https://example.test")!
        // One token store across both clients, because a relaunch brings the anonymous voter back out of the keychain.
        let store = InMemoryTokenStore()
        let client = try VoteFirstClient(project: project, key: "vf_pk_test", host: host,
                                         transport: transport, tokenStore: store)
        _ = try? await client.upvote(featureID: 7)

        let queued = await client.pendingWrites()
        let queuedKey = try XCTUnwrap(queued.first?.idempotencyKey)
        let attemptedKeys = Set(transport.requests.compactMap(\.idempotencyKey))
        XCTAssertEqual(attemptedKeys, [queuedKey])

        let back = StubTransport([.created(Body.identity), .ok(Body.vote)])
        let reconnected = try VoteFirstClient(project: project, key: "vf_pk_test", host: host,
                                              transport: back, tokenStore: store)
        let settled = await reconnected.flushOutbox()

        XCTAssertEqual(settled, 1)
        XCTAssertNil(back.requests.first?.idempotencyKey, "the mint comes first and carries no key")
        XCTAssertEqual(back.requests.last?.idempotencyKey, queuedKey)
        let empty = await reconnected.pendingWrites()
        XCTAssertTrue(empty.isEmpty)
    }

    /// An SSO token lives in memory, so a write queued while signed in has no voter to arrive as after a relaunch.
    func testAWriteQueuedWhileSignedInWaitsForTheHostToSignInAgain() async throws {
        let host = URL(string: "https://example.test")!
        let store = InMemoryTokenStore()
        let offline = StubTransport(always: .offline())
        let client = try VoteFirstClient(project: project, key: "vf_pk_test", host: host,
                                         transport: offline, tokenStore: store)
        // signIn holds the token before it makes the call, so a sign in that never reached the server still leaves it signed in.
        _ = try? await client.signIn(ssoToken: "a-host-token")
        _ = try? await client.upvote(featureID: 7)
        let queuedCount = await client.pendingWrites().count
        XCTAssertEqual(queuedCount, 1)

        let anonymous = StubTransport([.created(Body.identity), .ok(Body.vote)])
        let relaunched = try VoteFirstClient(project: project, key: "vf_pk_test", host: host,
                                             transport: anonymous, tokenStore: store)
        let settled = await relaunched.flushOutbox()
        XCTAssertEqual(settled, 0, "nothing goes out as the wrong voter")
        let stillQueued = await relaunched.pendingWrites().count
        XCTAssertEqual(stillQueued, 1, "and nothing is thrown away")
    }

    /// A token the server refused used to latch, and every write after it failed for the life of the process.
    func testARefusedTokenDoesNotLockTheReaderOutOfWriting() async throws {
        let host = URL(string: "https://example.test")!
        let store = InMemoryTokenStore()
        // The refusal, then the anonymous mint and the vote the reader should still be able to make.
        let transport = StubTransport([
            .reply(status: 401, body: Body.error("identity_invalid", "this token is not valid")),
            .created(Body.identity),
            .ok(Body.vote)
        ])
        let client = try VoteFirstClient(project: project, key: "vf_pk_test", host: host,
                                         transport: transport, tokenStore: store)

        do {
            _ = try await client.signIn(ssoToken: "expired-overnight")
            XCTFail("a refused token has to throw")
        } catch {}

        let result = try await client.upvote(featureID: 7)
        XCTAssertTrue(result.hasVoted, "the reader is anonymous again and can still take part")
        let sentToken = transport.requests.last?.value(forHTTPHeaderField: "X-VF-Token")
        XCTAssertNil(sentToken, "the refused token must not be sent again")
    }

    /// A write made while a sign in was still in flight had no voter, and an empty
    /// id with signedIn true could never be sent: skipped with a token and skipped
    /// without one, until the outbox lifetime deleted it.
    func testAWriteMadeDuringAFailedSignInGoesOutWhenThatReaderSignsInAgain() async throws {
        let host = URL(string: "https://example.test")!
        let store = InMemoryTokenStore()
        let offline = StubTransport(always: .offline())
        let client = try VoteFirstClient(project: project, key: "vf_pk_test", host: host,
                                         transport: offline, tokenStore: store)
        _ = try? await client.signIn(ssoToken: "bobs-token")
        _ = try? await client.upvote(featureID: 7)
        let queued = await client.pendingWrites()
        XCTAssertEqual(queued.count, 1)
        XCTAssertTrue(queued[0].voterID.hasPrefix(VoteFirstClient.pendingSignIn),
                      "it records the token it was meant for, not nobody")

        // A different reader signs in: the write is not theirs and stays put.
        let stranger = StubTransport([.created(Body.otherIdentity), .ok(Body.vote)])
        let asCarol = try VoteFirstClient(project: project, key: "vf_pk_test", host: host,
                                          transport: stranger, tokenStore: store)
        _ = try? await asCarol.signIn(ssoToken: "carols-token")
        let strangerSettled = await asCarol.flushOutbox()
        XCTAssertEqual(strangerSettled, 0, "nothing goes out under a different reader")
        let stillQueued = await asCarol.pendingWrites().count
        XCTAssertEqual(stillQueued, 1)

        // Bob signs in, and it goes.
        let back = StubTransport([.created(Body.identity), .ok(Body.vote)])
        let asBob = try VoteFirstClient(project: project, key: "vf_pk_test", host: host,
                                        transport: back, tokenStore: store)
        _ = try? await asBob.signIn(ssoToken: "bobs-token")
        let settled = await asBob.flushOutbox()
        XCTAssertEqual(settled, 1, "the reader it was made for sends it")
        let empty = await asBob.pendingWrites()
        XCTAssertTrue(empty.isEmpty)
    }

    func testAQueuedWriteTheServerRefusesLeavesTheQueue() async throws {
        let host = URL(string: "https://example.test")!
        let transport = StubTransport([.created(Body.identity), .offline(), .offline(), .offline()])
        let client = try VoteFirstClient(project: project, key: "vf_pk_test", host: host,
                                         transport: transport, tokenStore: InMemoryTokenStore())
        _ = try? await client.upvote(featureID: 7)

        let refusing = StubTransport([
            .created(Body.identity),
            .reply(status: 403, body: Body.error("voter_banned", "you cannot write here"))
        ])
        let second = try VoteFirstClient(project: project, key: "vf_pk_test", host: host,
                                         transport: refusing, tokenStore: InMemoryTokenStore())
        let settled = await second.flushOutbox()
        XCTAssertEqual(settled, 1)
        let empty = await second.pendingWrites()
        XCTAssertTrue(empty.isEmpty, "a refusal that will not change must not be replayed forever")
    }

    /// A voter who cannot even be minted is a queue that has to wait, not one to throw away.
    func testAFlushThatCannotMintAVoterKeepsTheQueue() async throws {
        let host = URL(string: "https://example.test")!
        let transport = StubTransport([.created(Body.identity), .offline(), .offline(), .offline()])
        let client = try VoteFirstClient(project: project, key: "vf_pk_test", host: host,
                                         transport: transport, tokenStore: InMemoryTokenStore())
        _ = try? await client.upvote(featureID: 7)

        let refusing = StubTransport(always: .reply(status: 500, body: Body.error("internal", "down")))
        let second = try VoteFirstClient(project: project, key: "vf_pk_test", host: host,
                                         transport: refusing, tokenStore: InMemoryTokenStore())
        let settled = await second.flushOutbox()
        XCTAssertEqual(settled, 0)
        let pending = await second.pendingWrites()
        XCTAssertEqual(pending.count, 1)
    }

    /// A cold start with no network has no voter to mint either, and the write still has to survive.
    func testAWriteMadeBeforeThereWasEverAVoterIsStillQueued() async throws {
        let transport = StubTransport(always: .offline())
        let client = try VoteFirstClient(project: project, key: "vf_pk_test",
                                         host: URL(string: "https://example.test")!,
                                         transport: transport, tokenStore: InMemoryTokenStore())

        _ = try? await client.comment(featureID: 7, content: "written on a train")

        let pending = await client.pendingWrites()
        XCTAssertEqual(pending.count, 1)
        XCTAssertEqual(pending.first?.path, "features/7/comments")
        let body = try XCTUnwrap(pending.first?.body)
        XCTAssertTrue(String(decoding: body, as: UTF8.self).contains("written on a train"))
    }

    func testAFlushThatCannotReachTheServerKeepsTheQueue() async throws {
        let host = URL(string: "https://example.test")!
        let transport = StubTransport([.created(Body.identity), .offline(), .offline(), .offline()])
        let client = try VoteFirstClient(project: project, key: "vf_pk_test", host: host,
                                         transport: transport, tokenStore: InMemoryTokenStore())
        _ = try? await client.upvote(featureID: 7)

        let stillOffline = StubTransport(always: .offline())
        let second = try VoteFirstClient(project: project, key: "vf_pk_test", host: host,
                                         transport: stillOffline, tokenStore: InMemoryTokenStore())
        let settled = await second.flushOutbox()
        XCTAssertEqual(settled, 0)
        let pending = await second.pendingWrites()
        XCTAssertEqual(pending.count, 1)
    }
}

/// What a reader is shown, which is never the runtime's own words.
final class ShownFailureTests: XCTestCase {
    func testACancellationIsShownToNobody() {
        XCTAssertNil(VoteFirstError.shown(CancellationError()),
                     "a screen going away is not a failure the reader caused or can act on")
    }

    func testAnAPIFailurePassesThroughUnchanged() {
        let failure = VoteFirstError.api(APIFailure(
            code: .voterBanned, rawCode: "voter_banned", message: "developer sentence",
            field: nil, status: 403, requestID: nil, retryAfter: nil))
        guard case .api(let carried)? = VoteFirstError.shown(failure) else {
            return XCTFail("an API failure has to survive")
        }
        XCTAssertEqual(carried.code, .voterBanned)
    }

    func testAnythingElseBecomesANetworkFailure() {
        struct Odd: Error {}
        guard case .network? = VoteFirstError.shown(Odd()) else {
            return XCTFail("an unrecognised error still has to reach the reader")
        }
    }

    /// The sentence a reader would have been shown, which is the whole point.
    func testTheCancellationSentenceNeverReachesAReader() {
        let leaked = VoteFirstError.network(CancellationError().localizedDescription)
        XCTAssertTrue(leaked.readerDescription.contains("CancellationError"),
                      "this is what the old catch-all produced")
        XCTAssertNil(VoteFirstError.shown(CancellationError()))
    }
}

/// The queue's own rules, each written against a defect a fourth reading of Phase 39 found.
final class OutboxReplayTests: XCTestCase {
    private let project = "outbox-replay-tests"
    private let host = URL(string: "https://example.test")!

    override func setUp() {
        super.setUp()
        clearStorage()
    }

    override func tearDown() {
        clearStorage()
        super.tearDown()
    }

    private func clearStorage() {
        guard let directory = VoteFirstStorage.directory(project: project) else { return }
        try? FileManager.default.removeItem(at: directory)
    }

    private func queueOneWrite(identity: String) async throws {
        let transport = StubTransport([.created(identity), .offline(), .offline(), .offline()])
        let client = try VoteFirstClient(project: project, key: "vf_pk_test", host: host,
                                         transport: transport, tokenStore: InMemoryTokenStore())
        _ = try? await client.upvote(featureID: 7)
    }

    /// The server keys its stored answer on the voter, so a replay arriving as somebody else runs the write again.
    func testAWriteIsNotReplayedByADifferentVoter() async throws {
        try await queueOneWrite(identity: Body.identity)

        let transport = StubTransport([.created(Body.otherIdentity)], then: .ok(Body.vote))
        let second = try VoteFirstClient(project: project, key: "vf_pk_test", host: host,
                                         transport: transport, tokenStore: InMemoryTokenStore())
        let settled = await second.flushOutbox()
        XCTAssertEqual(settled, 0, "a different voter must not replay it")
        let pending = await second.pendingWrites()
        XCTAssertEqual(pending.count, 1, "and it stays in the queue for the voter who made it")
    }

    func testTheVoterWhoMadeItReplaysIt() async throws {
        try await queueOneWrite(identity: Body.identity)

        let transport = StubTransport([.created(Body.identity)], then: .ok(Body.vote))
        let second = try VoteFirstClient(project: project, key: "vf_pk_test", host: host,
                                         transport: transport, tokenStore: InMemoryTokenStore())
        let settled = await second.flushOutbox()
        XCTAssertEqual(settled, 1)
        let pending = await second.pendingWrites()
        XCTAssertTrue(pending.isEmpty)
    }

    /// SwiftUI cancels a view's task, and a cancellation is not a VoteFirstError, so it must not delete the write.
    func testACancelledRequestKeepsTheQueue() async throws {
        try await queueOneWrite(identity: Body.identity)

        let transport = StubTransport([
            .created(Body.identity),
            .failure(CancellationError())
        ])
        let second = try VoteFirstClient(project: project, key: "vf_pk_test", host: host,
                                         transport: transport, tokenStore: InMemoryTokenStore())
        let settled = await second.flushOutbox()
        XCTAssertEqual(settled, 0, "a cancellation settles nothing")
        let pending = await second.pendingWrites()
        XCTAssertEqual(pending.count, 1, "and the write is still there")
    }

    /// What cancelling the caller actually does, which is not what the guard inside
    /// the drain describes: flushOutbox runs its work in an unstructured Task, so
    /// cancelling the caller does not cancel the drain. The write is sent rather
    /// than dropped, and the point of this test is that it is never silently
    /// deleted either way.
    func testCancellingTheCallerStillSendsTheWrite() async throws {
        try await queueOneWrite(identity: Body.identity)

        let transport = StubTransport([.created(Body.identity)], then: .ok(Body.vote))
        let second = try VoteFirstClient(project: project, key: "vf_pk_test", host: host,
                                         transport: transport, tokenStore: InMemoryTokenStore())
        let flush = Task { await second.flushOutbox() }
        flush.cancel()
        _ = await flush.value
        // The drain outlives the caller, so it is given a moment to finish.
        try await Task.sleep(nanoseconds: 500_000_000)

        let votes = transport.requests.filter { $0.url?.absoluteString.contains("/vote") == true }
        XCTAssertEqual(votes.count, 1, "the write went out rather than being dropped")
        let pending = await second.pendingWrites()
        XCTAssertTrue(pending.isEmpty, "and left the queue because it was sent")
    }

    /// A write nobody can replay used to be skipped on every drain for ever, counted
    /// for ever in "1 change waiting to send", and the file grew by one each time.
    func testAWriteNobodyCanReplayIsEventuallyDropped() async throws {
        try await queueOneWrite(identity: Body.identity)

        guard let directory = VoteFirstStorage.directory(project: project) else {
            return XCTFail("no storage directory")
        }
        let file = directory.appendingPathComponent("outbox.json")
        let data = try Data(contentsOf: file)
        // Backdated past the lifetime and attributed to somebody else, the way a
        // write stranded by a sign in looks after a month of drains that skipped it.
        let entries = try JSONDecoder().decode([PendingWrite].self, from: data).map {
            PendingWrite(id: $0.id, method: $0.method, path: $0.path, body: $0.body,
                         queuedAt: Date(timeIntervalSinceNow: -VoteFirstClient.outboxLifetime - 60),
                         signedIn: $0.signedIn, voterID: "somebody-else")
        }
        try JSONEncoder().encode(entries).write(to: file)

        let transport = StubTransport([.created(Body.identity)], then: .ok(Body.vote))
        let second = try VoteFirstClient(project: project, key: "vf_pk_test", host: host,
                                         transport: transport, tokenStore: InMemoryTokenStore())
        _ = await second.flushOutbox()

        let pending = await second.pendingWrites()
        XCTAssertTrue(pending.isEmpty, "a write past its lifetime does not wait for ever")
        let votes = transport.requests.filter { $0.url?.absoluteString.contains("/vote") == true }
        XCTAssertEqual(votes.count, 0, "and is not sent as the wrong voter on the way out")
    }

    /// An actor serialises up to the first await, so every concurrent caller saw no identity and minted one.
    func testConcurrentCallersMintOneVoter() async throws {
        let transport = StubTransport(always: .created(Body.identity))
        let client = try VoteFirstClient(project: project, key: "vf_pk_test", host: host,
                                         transport: transport, tokenStore: InMemoryTokenStore())
        async let a = try? await client.ensureIdentity()
        async let b = try? await client.ensureIdentity()
        async let c = try? await client.ensureIdentity()
        _ = await (a, b, c)

        let mints = transport.requests.filter { $0.url?.absoluteString.hasSuffix("identity") == true }
        XCTAssertEqual(mints.count, 1, "three callers, one voter")
    }

    /// Two screens appearing together each started a drain, and the server does not dedupe replays by two voters.
    func testConcurrentFlushesReplayOnce() async throws {
        try await queueOneWrite(identity: Body.identity)

        let transport = StubTransport([.created(Body.identity)], then: .ok(Body.vote))
        let second = try VoteFirstClient(project: project, key: "vf_pk_test", host: host,
                                         transport: transport, tokenStore: InMemoryTokenStore())
        async let one = await second.flushOutbox()
        async let two = await second.flushOutbox()
        _ = await (one, two)

        let votes = transport.requests.filter { $0.url?.absoluteString.contains("/vote") == true }
        XCTAssertEqual(votes.count, 1, "one queued write, one request")
    }
}
