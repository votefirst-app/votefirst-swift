import Foundation

#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// A typed client for one project on API v3, an actor because the token and cached identity are touched from every view.
public actor VoteFirstClient {
    public static let publishableKeyPrefix = "vf_pk_"
    public static let defaultHost = URL(string: "https://app.votefirst.app")!

    /// What this client's files and keychain items are named after: the project slug when supplied, otherwise a digest of the key.
    public nonisolated let project: String
    public nonisolated let host: URL

    private let key: String
    private let transport: Transport
    private let tokenStore: TokenStore
    private let outbox: Outbox

    private var slug: String?
    private var ssoToken: String?
    private var identity: Identity?
    private var cachedAnonToken: String?
    private var readAnonToken = false
    private var minting: Task<Identity, Error>?
    /// Bumped by every deliberate change of who this client is, so a mint that started before it cannot land after it.
    private var identityEpoch = 0
    private var resolvingProject: Task<Void, Error>?
    private var cachedBoard: Board?
    private var flushing: Task<Int, Never>?

    /// Throws secretCredentialRefused when key is not an embed key, because any other prefix also opens every administrative route of API v2.
    public init(
        project: String,
        key: String,
        host: URL = VoteFirstClient.defaultHost,
        transport: Transport = URLSessionTransport(),
        tokenStore: TokenStore = defaultTokenStore()
    ) throws {
        try self.init(scope: project, slug: project, key: key, host: host,
                      transport: transport, tokenStore: tokenStore)
    }

    /// The whole of what a client needs: the key, which names its own board.
    public init(
        key: String,
        host: URL = VoteFirstClient.defaultHost,
        transport: Transport = URLSessionTransport(),
        tokenStore: TokenStore = defaultTokenStore()
    ) throws {
        try self.init(scope: Self.scope(for: key), slug: nil, key: key, host: host,
                      transport: transport, tokenStore: tokenStore)
    }

    private init(
        scope: String,
        slug: String?,
        key: String,
        host: URL,
        transport: Transport,
        tokenStore: TokenStore
    ) throws {
        guard key.hasPrefix(Self.publishableKeyPrefix) else {
            throw VoteFirstError.secretCredentialRefused
        }
        self.project = scope
        self.slug = slug
        self.key = key
        self.host = host
        self.transport = transport
        self.tokenStore = tokenStore
        self.outbox = Outbox(project: scope)
    }

    private static func scope(for key: String) -> String {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in key.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x0000_0100_0000_01b3
        }
        return "key-" + String(hash, radix: 16)
    }

    // MARK: - Identity

    public var currentIdentity: Identity? { identity }

    /// Whether the project has stopped this voter writing. They keep reading and voting.
    public var isBanned: Bool { identity?.banned ?? false }

    /// Mints an identity, or renews the one already held so the voter keeps their history.
    @discardableResult
    public func ensureIdentity() async throws -> Identity {
        if let identity { return identity }
        // An actor serialises only up to the first await, so the shared task is what stops two screens minting two voters.
        //
        // The joiner checks the epoch too. Guarding only the owner meant a second
        // screen awaiting the same mint received the very identity the owner had
        // just decided was not this client's, so a forget during a cold start
        // handed the forgotten voter back to whichever screen had joined.
        if let minting {
            let joined = identityEpoch
            let view = try await minting.value
            if joined == identityEpoch { return view }
            return try await ensureIdentity()
        }

        var body: [String: Wire.JSON] = [:]
        if let token = anonToken { body["anon_token"] = .string(token) }
        if let ssoToken { body["sso_token"] = .string(ssoToken) }

        // adopt inside the task rather than after awaiting it, or a second caller resumes first and mints again.
        let epoch = identityEpoch
        let task = Task { () throws -> Identity in
            let view: Identity = try await send(.post, "identity", jsonBody: body)
            adopt(view, epoch: epoch)
            return view
        }
        minting = task
        // Only if it is still this mint's slot: signIn clears it, and a defer that fires afterwards would take the next one with it.
        defer { if epoch == identityEpoch { minting = nil } }
        let view = try await task.value
        if epoch == identityEpoch { return view }
        // The client became somebody else while this was in flight, so this answer is not theirs to return.
        return try await ensureIdentity()
    }

    /// Exchanges a token your own server signed for the voter it names.
    @discardableResult
    public func signIn(ssoToken token: String) async throws -> Identity {
        let previousToken = ssoToken
        let previousIdentity = identity
        ssoToken = token
        identity = nil
        // A mint already in flight was started for the voter this call replaces, so it is disowned rather than adopted.
        minting = nil
        identityEpoch += 1
        let epoch = identityEpoch
        do {
            let view: Identity = try await send(.post, "identity", jsonBody: ["sso_token": .string(token)])
            guard epoch == identityEpoch else { return view }
            identity = view
            return view
        } catch {
            // A token the server refused is put back, because the identity route
            // answers 401 to any sso_token it cannot verify rather than falling
            // through to the anonymous branch: leaving it set failed every write
            // for the rest of the process while reads carried on working, and only
            // signOut cleared it. An expired token at launch was a silent lockout.
            //
            // A network failure is not a refusal and the token stays: the host asked
            // for this person, the exchange has not happened yet, and a write made
            // meanwhile waits for them rather than going out as somebody new.
            var refused = true
            if let failure = error as? VoteFirstError, case .network = failure { refused = false }
            if epoch == identityEpoch, refused {
                ssoToken = previousToken
                identity = previousIdentity
            }
            throw error
        }
    }

    /// Drops the signed in identity and falls back to the anonymous one.
    public func signOut() {
        ssoToken = nil
        identity = nil
        minting = nil
        identityEpoch += 1
    }

    /// Forgets this device's voter entirely. The next write mints a new one with no history.
    public func forget() async {
        ssoToken = nil
        identity = nil
        anonToken = nil
        // Or the mint in flight writes the token back into the keychain this just emptied.
        minting = nil
        identityEpoch += 1
        await outbox.clear()
    }

    private var anonToken: String? {
        get {
            if !readAnonToken {
                cachedAnonToken = tokenStore.token(forProject: project)
                // Not latched when the store says it was refused rather than empty:
                // a keychain read before the first unlock after a reboot answers
                // neither, and taking it for empty mints a second voter for the
                // whole session. Asking again once the device is open costs nothing.
                readAnonToken = !tokenStore.lastReadWasRefused
            }
            return cachedAnonToken
        }
        set {
            readAnonToken = true
            cachedAnonToken = newValue
            tokenStore.setToken(newValue, forProject: project)
        }
    }

    private func adopt(_ view: Identity, epoch: Int) {
        // A sign in, a sign out or a forget landing mid mint makes this answer somebody this client is no longer.
        guard epoch == identityEpoch else { return }
        if let token = view.anonToken { anonToken = token }
        identity = view
    }

    // MARK: - Reads

    /// The board this key belongs to, and the call that learns its slug when the caller did not supply one.
    ///
    /// Held after the first call, so a screen, a second screen and the host's own
    /// call are one request between them. The interface kept a second cache of its
    /// own and never consulted this one, so the two could hold different documents.
    public func board(refresh: Bool = false) async throws -> Board {
        if !refresh, let cachedBoard { return cachedBoard }
        let view: Board = try await send(.get, "", resolvingProject: false)
        slug = view.project.slug
        cachedBoard = view
        return view
    }

    // Shared, for the same reason the mint is: two screens appearing together on a cold start each asked for the board.
    private func ensureProject() async throws {
        if slug != nil { return }
        if let resolvingProject { return try await resolvingProject.value }
        let task = Task { () async throws -> Void in _ = try await self.board() }
        resolvingProject = task
        defer { resolvingProject = nil }
        try await task.value
    }

    public func features(_ query: FeatureQuery = FeatureQuery()) async throws -> Page<Feature> {
        try await sendPage(.get, "features", query: query.queryItems)
    }

    public func feature(id: Int) async throws -> Feature {
        try await send(.get, "features/\(id)")
    }

    public func comments(featureID: Int, page: Int = 1, perPage: Int = 20,
                         sort: CommentSort = .newest) async throws -> Page<Comment> {
        var query = Self.pageItems(page, perPage)
        if sort != .newest {
            query.append(URLQueryItem(name: "sort", value: sort.rawValue))
        }
        return try await sendPage(.get, "features/\(featureID)/comments", query: query)
    }

    public func changelog(page: Int = 1, perPage: Int = 20) async throws -> Page<Release> {
        try await sendPage(.get, "changelog", query: Self.pageItems(page, perPage))
    }

    public func release(id: Int) async throws -> Release {
        try await send(.get, "changelog/\(id)")
    }

    /// What the owner wants this reader told right now, already narrowed by platform, build and what this voter pays.
    public func messages(page: Int = 1, perPage: Int = 20) async throws -> Page<Message> {
        // The tier half of the targeting is answered from the identity, so it is
        // asked for first. A failure here only narrows what comes back, which is
        // why it is not thrown: a reader with no connection to mint one should
        // still see the messages that are for everybody once they do connect.
        _ = try? await ensureIdentity()
        var query = Self.pageItems(page, perPage)
        if let platform = Self.platform {
            query.append(URLQueryItem(name: "platform", value: platform))
        }
        if let version = Self.appVersion {
            query.append(URLQueryItem(name: "app_version", value: version))
        }
        return try await sendPage(.get, "messages", query: query)
    }

    /// Puts a message away for this voter on every device they use. Queued like any other write when there is no connection.
    @discardableResult
    public func dismiss(messageID: Int) async throws -> MessageDismissed {
        try await write("messages/\(messageID)/dismiss")
    }

    /// Nil on a platform the API has no name for, which is how the server is told to send only what is for everybody.
    static let platform: String? = {
        #if os(iOS)
        return "ios"
        #elseif os(macOS)
        return "macos"
        #else
        return nil
        #endif
    }()

    /// CFBundleShortVersionString, and only when it reads as a version, because the server refuses anything else with a 422.
    static let appVersion: String? = {
        guard let raw = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String else {
            return nil
        }
        let text = raw.trimmingCharacters(in: .whitespaces)
        let parts = text.split(separator: ".", omittingEmptySubsequences: false)
        guard !text.isEmpty, parts.count <= 4,
              parts.allSatisfy({ !$0.isEmpty && $0.allSatisfy(\.isNumber) })
        else { return nil }
        return text
    }()

    // MARK: - Writes

    public func suggest(heading: String, description: String) async throws -> Feature {
        try await write("features", jsonBody: ["heading": .string(heading), "description": .string(description)])
    }

    public func upvote(featureID: Int) async throws -> VoteResult {
        try await settling(featureID, into: true) {
            try await self.write("features/\(featureID)/vote")
        }
    }

    public func unvote(featureID: Int) async throws -> VoteResult {
        try await settling(featureID, into: false) {
            try await self.write("features/\(featureID)/vote", method: .delete)
        }
    }

    /// 409 means the board already holds the state asked for, so the caller is handed that state with no count rather than an error.
    private func settling(_ featureID: Int, into voted: Bool,
                          _ call: () async throws -> VoteResult) async throws -> VoteResult {
        do {
            return try await call()
        } catch let error as VoteFirstError where error.failure?.status == 409
            && error.code == (voted ? .alreadyExists : .notFound) {
            // already_exists here means the vote is recorded; the in progress and mismatch cases carry codes of their own and stay failures.
            return VoteResult(featureID: featureID, hasVoted: voted, voteCount: nil, score: nil)
        }
    }

    public func comment(featureID: Int, content: String, parentID: Int? = nil) async throws -> Comment {
        var body: [String: Wire.JSON] = ["content": .string(content)]
        if let parentID { body["parent_id"] = .int(parentID) }
        return try await write("features/\(featureID)/comments", jsonBody: body)
    }

    public func deleteComment(id: Int) async throws -> CommentDeleted {
        try await write("comments/\(id)", method: .delete)
    }

    public func likeComment(id: Int) async throws -> LikeResult {
        try await write("comments/\(id)/like")
    }

    // MARK: - The offline queue

    public func pendingWrites() async -> [PendingWrite] {
        await outbox.pending()
    }

    /// Replays every queued write under the idempotency key it was first attempted with, and returns how many left the queue.
    @discardableResult
    public func flushOutbox() async -> Int {
        // One drain at a time, or two drains that each minted a voter turn one queued vote into two.
        //
        // The Task is also what keeps a cancelled caller from losing the write: an
        // unstructured Task does not inherit cancellation, so a view going away
        // mid drain leaves the drain running and the write is sent rather than
        // dropped. The CancellationError branch inside drainOutbox is therefore
        // unreachable from here today; it is kept because it is correct, and
        // because the day this becomes structured is the day it matters.
        if let flushing { return await flushing.value }
        let task = Task { () async -> Int in await self.drainOutbox() }
        flushing = task
        defer { flushing = nil }
        return await task.value
    }

    /// How long a write nobody can replay is kept. An entry made by a voter this
    /// device no longer is can never be sent, and nothing else removes it: it was
    /// skipped on every drain for ever, counted for ever in "1 change waiting to
    /// send", and the file grew by one each time it happened.
    static let outboxLifetime: TimeInterval = 30 * 24 * 60 * 60

    private func drainOutbox() async -> Int {
        await outbox.expire(olderThan: Self.outboxLifetime)
        let queued = await outbox.pending()
        guard !queued.isEmpty else { return 0 }

        // The server stores a response against the voter as well as the key, so a replay arrives as the voter who wrote it.
        do {
            try await ensureIdentity()
        } catch {
            return 0
        }

        var settled = 0
        for entry in queued {
            // A write made while signed in waits for the host to sign in again, because the server's record is keyed on the voter.
            if entry.signedIn && ssoToken == nil { continue }
            // And as the same voter: a write queued anonymously would go out under the SSO token and lose its record.
            // Read here, on every iteration, and never snapshotted before the loop.
            // signIn can interleave at any await in it, and it sets ssoToken
            // before it awaits, so perform attaches the new token to whatever
            // goes out next: a snapshot kept comparing against the voter who is
            // no longer sending, and every entry after the sign in was filed
            // under somebody else. A nil identity skips rather than sends,
            // because sending under nobody is the thing being prevented.
            guard let voter = identity?.voterID else { continue }
            if entry.voterID.hasPrefix(Self.pendingSignIn) {
                // Made for a sign in that had not resolved. It goes out once the
                // same token has, and never under a different reader's.
                guard let ssoToken,
                      entry.voterID == Self.pendingSignIn + Self.fingerprint(ssoToken) else { continue }
            } else if entry.voterID.isEmpty {
                // Queued before this device had a voter at all, so it can only go out
                // as somebody, and the only safe somebody is the anonymous voter this
                // client still is. signIn sets the token before it awaits, so a write
                // attempted in that window was filed under nobody and the empty id
                // walked straight past the check below and went out as whoever
                // signed in next, which is the leak this loop exists to stop.
                if entry.signedIn || ssoToken != nil { continue }
            } else if entry.voterID != voter {
                continue
            }
            do {
                let _: (Envelope<Wire.Anything>, HTTPURLResponse) = try await perform(
                    Method(rawValue: entry.method) ?? .post, entry.path,
                    rawBody: entry.body, query: [], idempotencyKey: entry.idempotencyKey
                )
                await outbox.remove(id: entry.id)
                settled += 1
            } catch let error as VoteFirstError where error.isRetryable {
                return settled
            } catch is CancellationError {
                // Cancellation is not a refusal: SwiftUI cancels the drain when the screen goes away, and the branch below deletes the write.
                return settled
            } catch {
                if Task.isCancelled { return settled }
                await outbox.remove(id: entry.id)
                settled += 1
            }
        }
        return settled
    }

    // MARK: - Plumbing

    enum Method: String {
        case get = "GET"
        case post = "POST"
        case delete = "DELETE"
    }

    private static func pageItems(_ page: Int, _ perPage: Int) -> [URLQueryItem] {
        [
            URLQueryItem(name: "page", value: String(max(page, 1))),
            URLQueryItem(name: "per_page", value: String(min(max(perPage, 1), 100)))
        ]
    }

    static let attempts = 3

    /// The pause between attempts is short because someone is watching; a Retry-After past this is handed to the caller.
    static let retryBackoff: TimeInterval = 0.25
    static let longestAutomaticWait: TimeInterval = 2

    /// A voter is minted on demand, and one idempotency key is minted once and reused by every attempt of the same write.
    private func write<Result: Decodable>(
        _ path: String,
        method: Method = .post,
        jsonBody: [String: Wire.JSON]? = nil
    ) async throws -> Result {
        let idempotencyKey = UUID().uuidString
        let body = try jsonBody.map { try Wire.encoder.encode($0) }

        // Learning the slug is a request too, and it sat outside this, so a client
        // built from a key alone and opened offline threw without queueing anything:
        // the one setup the README leads with was the one with no offline write.
        do {
            try await ensureProject()
            try await ensureIdentity()
        } catch let error as VoteFirstError {
            if case .network = error {
                await queue(idempotencyKey, method, path, body)
            }
            throw error
        }

        do {
            let envelope: Envelope<Result> = try await attempt(
                method, path, rawBody: body, query: [], idempotencyKey: idempotencyKey
            )
            guard let data = envelope.data else {
                throw VoteFirstError.decoding("the response carried no data for \(path)")
            }
            return data
        } catch let error as VoteFirstError {
            if case .network = error {
                await queue(idempotencyKey, method, path, body)
            }
            throw error
        }
    }

    /// Reads retry on the same terms as writes, because a second over budget should cost a pause rather than an error page.
    private func attempt<Payload: Decodable>(
        _ method: Method,
        _ path: String,
        rawBody: Data?,
        query: [URLQueryItem],
        idempotencyKey: String?
    ) async throws -> Envelope<Payload> {
        var lastError: VoteFirstError?

        for round in 1...Self.attempts {
            do {
                let (envelope, _): (Envelope<Payload>, HTTPURLResponse) = try await perform(
                    method, path, rawBody: rawBody, query: query, idempotencyKey: idempotencyKey
                )
                return envelope
            } catch let error as VoteFirstError {
                lastError = error
                guard error.isRetryable, round < Self.attempts else { break }
                let asked = error.failure?.retryAfter
                guard asked ?? 0 <= Self.longestAutomaticWait else { break }
                let pause = asked ?? Double(round) * Self.retryBackoff
                try await Task.sleep(nanoseconds: UInt64(max(0, pause) * 1_000_000_000))
            }
        }

        throw lastError ?? VoteFirstError.network("the request did not complete")
    }

    /// Marks a write made while a sign in was still in flight, which has no voter yet.
    static let pendingSignIn = "pending-sso:"

    /// Enough of a token to tell one reader's sign in from another's, and not the token itself.
    static func fingerprint(_ token: String) -> String {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in token.utf8 {
            hash = (hash ^ UInt64(byte)) &* 0x100_0000_01b3
        }
        return String(hash, radix: 16)
    }

    private func queue(_ key: String, _ method: Method, _ path: String, _ body: Data?) async {
        // A write made while a sign in was still in flight has no voter, and an
        // empty id with signedIn true could never be sent: skipped when there is
        // no token and skipped when there is, until it was silently deleted at
        // thirty days. The token it was meant for is recorded instead, so the same
        // reader signing in again sends it and a different one does not.
        var voter = identity?.voterID ?? ""
        if voter.isEmpty, let ssoToken {
            voter = Self.pendingSignIn + Self.fingerprint(ssoToken)
        }
        await outbox.append(
            PendingWrite(id: key, method: method.rawValue, path: path, body: body,
                         queuedAt: Date(), signedIn: ssoToken != nil, voterID: voter)
        )
    }

    private func send<Payload: Decodable>(
        _ method: Method,
        _ path: String,
        jsonBody: [String: Wire.JSON]? = nil,
        query: [URLQueryItem] = [],
        resolvingProject: Bool = true
    ) async throws -> Payload {
        if resolvingProject { try await ensureProject() }
        let envelope: Envelope<Payload> = try await attempt(
            method, path,
            rawBody: try jsonBody.map { try Wire.encoder.encode($0) },
            query: query, idempotencyKey: nil
        )
        guard let data = envelope.data else {
            throw VoteFirstError.decoding("the response carried no data for \(path)")
        }
        return data
    }

    private func sendPage<Element: Decodable & Sendable & Equatable>(
        _ method: Method,
        _ path: String,
        query: [URLQueryItem]
    ) async throws -> Page<Element> {
        try await ensureProject()
        let envelope: Envelope<[Element]> = try await attempt(
            method, path, rawBody: nil, query: query, idempotencyKey: nil
        )
        guard let items = envelope.data, let meta = envelope.meta else {
            throw VoteFirstError.decoding("the response carried no list for \(path)")
        }
        return Page(items: items, meta: meta)
    }

    private func perform<Payload: Decodable>(
        _ method: Method,
        _ path: String,
        rawBody: Data?,
        query: [URLQueryItem],
        idempotencyKey: String?
    ) async throws -> (Envelope<Payload>, HTTPURLResponse) {
        var components = URLComponents(
            url: host.appendingPathComponent(route(path)),
            resolvingAgainstBaseURL: false
        )
        if !query.isEmpty {
            components?.queryItems = query
            // URLComponents leaves a plus unencoded and Go discards a pair containing a semicolon, so both are encoded here by hand.
            let encoded = components?.percentEncodedQuery?
                .replacingOccurrences(of: "+", with: "%2B")
                .replacingOccurrences(of: ";", with: "%3B")
            components?.percentEncodedQuery = encoded
        }
        guard let url = components?.url else {
            throw VoteFirstError.network("could not build a URL for \(path)")
        }

        var request = URLRequest(url: url)
        request.httpMethod = method.rawValue
        request.setValue(key, forHTTPHeaderField: "X-API-Key")
        if let token = ssoToken {
            request.setValue(token, forHTTPHeaderField: "X-VF-Token")
        }
        if let token = anonToken {
            request.setValue(token, forHTTPHeaderField: "X-VF-Anon")
        }
        if let idempotencyKey {
            request.setValue(idempotencyKey, forHTTPHeaderField: "Idempotency-Key")
        }
        if let rawBody {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = rawBody
        }

        let data: Data
        let response: HTTPURLResponse
        do {
            (data, response) = try await transport.send(request)
        } catch let error as VoteFirstError {
            throw error
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        } catch {
            throw VoteFirstError.network(error)
        }

        let envelope: Envelope<Payload>
        do {
            envelope = try Wire.decoder.decode(Envelope<Payload>.self, from: data)
        } catch {
            guard (200..<300).contains(response.statusCode) else {
                throw VoteFirstError.api(Self.failure(response: response, wire: nil))
            }
            throw VoteFirstError.decoding(String(describing: error))
        }

        if let wire = envelope.error {
            throw VoteFirstError.api(Self.failure(response: response, wire: wire))
        }
        guard (200..<300).contains(response.statusCode) else {
            throw VoteFirstError.api(Self.failure(response: response, wire: nil))
        }
        return (envelope, response)
    }

    /// Only the board can arrive here before the slug is known; everything else resolves one first.
    private func route(_ path: String) -> String {
        guard let slug else { return "api/v3/board" }
        return Self.routePath(project: slug, path: path)
    }

    /// The board itself is `/projects/{slug}`, everything else hangs off it.
    static func routePath(project: String, path: String) -> String {
        let base = "api/v3/projects/\(project)"
        return path.isEmpty ? base : "\(base)/\(path)"
    }

    private static func failure(response: HTTPURLResponse, wire: WireError?) -> APIFailure {
        APIFailure(
            code: wire.map { ErrorCode(rawValue: $0.code) ?? .unrecognised } ?? .unrecognised,
            rawCode: wire?.code ?? "",
            message: wire?.message ?? "the server answered \(response.statusCode)",
            field: wire?.field,
            status: response.statusCode,
            requestID: response.value(forHTTPHeaderField: "X-Request-Id"),
            retryAfter: response.value(forHTTPHeaderField: "Retry-After").flatMap(TimeInterval.init)
        )
    }
}
