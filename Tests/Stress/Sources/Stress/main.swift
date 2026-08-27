import Foundation
import VoteFirstKit

#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

print("VoteFirst Swift stress run against \(host.absoluteString), project \(project)")

// MARK: - Many voters at once

await scenario("Concurrent votes and unvotes from many identities") {
    let (feature, _) = try await votableFeature()
    let voters = 40

    let before = try await freshClient().feature(id: feature.id).voteCount ?? 0

    // Thirty new voters is all the server takes at once, so identities are minted in paced batches and the votes go concurrently.
    var clients: [VoteFirstClient] = []
    for batch in 0..<(voters / 10) {
        if batch > 0 { try await Task.sleep(nanoseconds: 2_500_000_000) }
        for _ in 0..<10 {
            let client = try freshClient()
            _ = try await client.ensureIdentity()
            clients.append(client)
        }
    }
    await report.check("all \(voters) voters were minted without tripping the limiter",
                       clients.count == voters, "\(clients.count)")

    await withTaskGroup(of: Bool.self) { group in
        for client in clients {
            group.addTask {
                (try? await client.upvote(featureID: feature.id))?.hasVoted ?? false
            }
        }
        var voted = 0
        for await ok in group where ok { voted += 1 }
        await report.check("every one of \(voters) voters got their vote in", voted == voters, "\(voted)")
    }

    let after = try await freshClient().feature(id: feature.id).voteCount ?? 0
    await report.check("the count moved by exactly the number of voters",
                       after - before == voters, "\(before) -> \(after)")

    // Writes refill at ten a second from a bucket of sixty, so the votes and withdrawals are two waves.
    try await Task.sleep(nanoseconds: 5_000_000_000)

    await withTaskGroup(of: Void.self) { group in
        for client in clients {
            group.addTask { _ = try? await client.unvote(featureID: feature.id) }
        }
    }

    let restored = try await freshClient().feature(id: feature.id).voteCount ?? 0
    await report.check("withdrawing them all puts the count back", restored == before, "\(restored)")
}

await scenario("One voter hammering the same vote button") {
    let (feature, _) = try await votableFeature()
    let client = try freshClient()
    _ = try await client.ensureIdentity()

    let before = try await freshClient().feature(id: feature.id).voteCount ?? 0

    var accepted = 0
    var refused = 0
    await withTaskGroup(of: Bool.self) { group in
        for _ in 0..<12 {
            group.addTask { (try? await client.upvote(featureID: feature.id)) != nil }
        }
        for await ok in group {
            ok ? (accepted += 1) : (refused += 1)
        }
    }

    let after = try await freshClient().feature(id: feature.id).voteCount ?? 0
    await report.check("twelve taps move the count by one", after - before == 1,
                       "\(before) -> \(after), \(accepted) accepted, \(refused) refused")

    _ = try? await client.unvote(featureID: feature.id)
}

// MARK: - Idempotency

await scenario("A write that arrives twice") {
    let (feature, _) = try await votableFeature()
    let client = try VoteFirstClient(project: project, key: key, host: host,
                                     transport: DoublingTransport(), tokenStore: InMemoryTokenStore())
    let identity = try await client.ensureIdentity()

    let before = try await freshClient().comments(featureID: feature.id, perPage: 1).meta.total
    let text = "stress: doubled request \(UUID().uuidString.prefix(8))"
    do {
        _ = try await client.comment(featureID: feature.id, content: text)
    } catch {
        await report.fail("the doubled write itself", "\(error)")
    }
    let after = try await freshClient().comments(featureID: feature.id, perPage: 1).meta.total

    await report.check("the comment happened once", after - before == 1, "\(before) -> \(after)")

    let mine = try await freshClient().comments(featureID: feature.id, perPage: 100)
    let copies = mine.items.filter { $0.content == text }.count
    await report.check("there is one copy of it on the board", copies == 1,
                       "\(copies) copies, voter \(identity.voterID)")
}

// MARK: - Paging

await scenario("Pagination walked to exhaustion") {
    let client = try freshClient()
    for size in [3, 7, 100] {
        var page = 1
        var seen: [Int] = []
        var total = 0
        while page < 200 {
            let batch = try await client.features(FeatureQuery(sort: .new, page: page, perPage: size))
            seen += batch.items.map(\.id)
            total = batch.meta.total
            guard batch.hasMore else { break }
            page += 1
        }
        await report.check("per_page \(size) reaches every feature exactly once",
                           seen.count == total && Set(seen).count == total,
                           "\(seen.count) rows, \(Set(seen).count) unique, \(total) expected")
    }

    let beyond = try await client.features(FeatureQuery(page: 9_999, perPage: 20))
    await report.check("a page past the end is empty rather than an error", beyond.items.isEmpty)
}

// MARK: - Caching

await scenario("Cache revalidation") {
    var request = URLRequest(url: host.appendingPathComponent("api/v3/projects/\(project)/features"))
    request.setValue(key, forHTTPHeaderField: "X-API-Key")
    let transport = URLSessionTransport()

    let (body, first) = try await transport.send(request)
    let tag = first.value(forHTTPHeaderField: "ETag")
    await report.check("a read comes back with an entity tag", tag != nil, tag ?? "none")
    await report.check("and says how long it may be held",
                       first.value(forHTTPHeaderField: "Cache-Control")?.contains("max-age") == true,
                       first.value(forHTTPHeaderField: "Cache-Control") ?? "none")
    await report.check("and varies on the credential and the voter",
                       first.value(forHTTPHeaderField: "Vary")?.contains("X-VF-Anon") == true,
                       first.value(forHTTPHeaderField: "Vary") ?? "none")

    guard let tag else { return }
    var conditional = request
    conditional.setValue(tag, forHTTPHeaderField: "If-None-Match")
    conditional.cachePolicy = .reloadIgnoringLocalCacheData
    let (revalidated, second) = try await transport.send(conditional)

    await report.check("an unchanged read is answered with 304", second.statusCode == 304, "\(second.statusCode)")
    await report.check("and carries no body to pay for", revalidated.isEmpty,
                       "\(revalidated.count) bytes against \(body.count)")
}

// MARK: - Reading while the data moves

await scenario("Every route decoded while the data is being written") {
    let (feature, _) = try await votableFeature()
    let writer = try freshClient()
    _ = try await writer.ensureIdentity()

    let stop = Date().addingTimeInterval(6)
    async let writes: Int = {
        var made = 0
        while Date() < stop {
            _ = try? await writer.upvote(featureID: feature.id)
            _ = try? await writer.comment(featureID: feature.id, content: "stress churn \(made)")
            _ = try? await writer.unvote(featureID: feature.id)
            made += 1
            // Three writes a round, because this scenario tests decoding while the data moves rather than emptying the write bucket.
            try? await Task.sleep(nanoseconds: 400_000_000)
        }
        return made
    }()

    // One reader rather than one per round, since a fresh client is a new cache and a new voter's budget.
    let reader = try freshClient()
    async let readFailures: [String] = {
        var problems: [String] = []
        while Date() < stop {
            do {
                _ = try await reader.board()
                _ = try await reader.features(FeatureQuery(sort: .trending, perPage: 20))
                _ = try await reader.feature(id: feature.id)
                _ = try await reader.comments(featureID: feature.id, perPage: 20)
                let releases = try await reader.changelog(perPage: 5)
                if let release = releases.items.first {
                    _ = try await reader.release(id: release.id)
                }
            } catch let error as VoteFirstError {
                if case .decoding(let detail) = error { problems.append(detail) }
            } catch {
                problems.append(String(describing: error))
            }
            // Six routes a sweep against fifty reads a second, and one over costs the project a minute of refusals.
            try? await Task.sleep(nanoseconds: 250_000_000)
        }
        return problems
    }()

    let (made, problems) = await (writes, readFailures)
    _ = try? await writer.unvote(featureID: feature.id)
    await report.check("nothing failed to decode while \(made) rounds of writes went through",
                       problems.isEmpty, problems.first ?? "")
}

// MARK: - Cancellation

await scenario("Cancelled mid flight") {
    let client = try freshClient()

    for delay in [UInt64(0), 1_000_000, 5_000_000] {
        let task = Task { try await client.features(FeatureQuery(perPage: 100)) }
        if delay > 0 { try? await Task.sleep(nanoseconds: delay) }
        task.cancel()

        do {
            _ = try await task.value
            await report.pass("a cancel after \(delay / 1_000_000)ms landed after the answer did")
        } catch is CancellationError {
            await report.pass("a cancel after \(delay / 1_000_000)ms came back as a cancellation")
        } catch {
            await report.fail("cancel after \(delay / 1_000_000)ms", "\(error)")
        }
    }

    let board = try await client.board()
    await report.check("the client still works afterwards", board.project.slug == project)
}

// MARK: - Offline

await scenario("Offline, then reconnected") {
    let (feature, _) = try await votableFeature()
    let switchable = SwitchableTransport()
    let store = InMemoryTokenStore()
    let client = try VoteFirstClient(project: project, key: key, host: host,
                                     transport: switchable, tokenStore: store)
    await client.forget()
    _ = try await client.ensureIdentity()

    let text = "stress: written offline \(UUID().uuidString.prefix(8))"
    let before = try await freshClient().comments(featureID: feature.id, perPage: 1).meta.total

    switchable.goOffline()
    do {
        _ = try await client.comment(featureID: feature.id, content: text)
        await report.fail("an offline write", "it did not fail")
    } catch let error as VoteFirstError {
        if case .network = error {
            await report.pass("an offline write fails rather than hanging")
        } else {
            await report.fail("an offline write", "\(error)")
        }
    }

    let queued = await client.pendingWrites()
    await report.check("it is waiting in the outbox", queued.count == 1, "\(queued.count)")

    let unchanged = try await freshClient().comments(featureID: feature.id, perPage: 1).meta.total
    await report.check("and nothing reached the board while it waited", unchanged == before)

    switchable.comeBack()
    let settled = await client.flushOutbox()
    await report.check("it goes out when the network does", settled == 1, "\(settled)")

    let after = try await freshClient().comments(featureID: feature.id, perPage: 100)
    await report.check("the board has it once",
                       after.items.filter { $0.content == text }.count == 1)

    let drained = await client.pendingWrites()
    await report.check("and the outbox is empty", drained.isEmpty)

    let again = await client.flushOutbox()
    await report.check("flushing an empty outbox does nothing", again == 0)
}

await scenario("A queued write replayed twice") {
    let (feature, _) = try await votableFeature()
    let switchable = SwitchableTransport()
    let store = InMemoryTokenStore()
    let client = try VoteFirstClient(project: project, key: key, host: host,
                                     transport: switchable, tokenStore: store)
    await client.forget()
    _ = try await client.ensureIdentity()

    let text = "stress: replayed twice \(UUID().uuidString.prefix(8))"
    switchable.goOffline()
    _ = try? await client.comment(featureID: feature.id, content: text)
    switchable.comeBack()

    let queued = await client.pendingWrites()
    guard let entry = queued.first else {
        await report.fail("a queued write replayed twice", "nothing was queued")
        return
    }

    _ = await client.flushOutbox()

    // Put the same entry back and drain again, which is what a crash between the write and the clear leaves behind.
    requeue(entry)
    let second = try VoteFirstClient(project: project, key: key, host: host,
                                     transport: URLSessionTransport(), tokenStore: store)
    _ = await second.flushOutbox()

    let board = try await freshClient().comments(featureID: feature.id, perPage: 100)
    await report.check("replaying the same write twice still leaves one comment",
                       board.items.filter { $0.content == text }.count == 1,
                       "\(board.items.filter { $0.content == text }.count)")
}

// MARK: - The identity itself

await scenario("The voter across a relaunch") {
    let store = InMemoryTokenStore()
    let first = try freshClient(store: store)
    await first.forget()
    let minted = try await first.ensureIdentity()

    let second = try freshClient(store: store)
    let renewed = try await second.ensureIdentity()

    await report.check("renewing with a held token keeps the same voter",
                       renewed.voterID == minted.voterID, "\(minted.voterID) -> \(renewed.voterID)")
    await report.check("and the same name", renewed.displayName == minted.displayName)
    await report.check("and hands the token back to keep using", renewed.anonToken != nil)

    let (feature, _) = try await votableFeature()
    _ = try await second.upvote(featureID: feature.id)
    let third = try freshClient(store: store)
    let carried = try await third.ensureIdentity()
    await report.check("a vote made before the relaunch is still theirs",
                       carried.votedFeatureIDs.contains(feature.id),
                       "\(carried.votedFeatureIDs.count) votes carried")
    _ = try await third.unvote(featureID: feature.id)
}

// MARK: - Refusals

await scenario("What the server refuses") {
    let client = try freshClient()
    let board = try await client.board()

    if let roadmap = board.boards.first(where: { $0.kind == .roadmap }),
       let locked = roadmap.columns.first(where: { !$0.isVotable }),
       let feature = try await client.features(FeatureQuery(column: locked.id, perPage: 1)).items.first {
        do {
            _ = try await client.upvote(featureID: feature.id)
            await report.fail("voting in a closed column", "it was allowed")
        } catch let error as VoteFirstError {
            await report.check("voting in a closed column is refused", error.code == .notAllowed,
                               error.failure?.message ?? "")
        }
    }

    do {
        _ = try await client.suggest(heading: String(repeating: "x", count: 300), description: "")
        await report.fail("a heading past the limit", "it was accepted")
    } catch let error as VoteFirstError {
        await report.check("a heading past the limit is refused",
                           error.code == .validationFailed || error.code == .tooLarge,
                           "\(error.failure?.rawCode ?? "") \(error.failure?.field ?? "")")
    }

    do {
        _ = try await client.comment(featureID: 999_999, content: "nowhere")
        await report.fail("a comment on a feature that does not exist", "it was accepted")
    } catch let error as VoteFirstError {
        await report.check("a comment on a feature that does not exist is refused",
                           error.code == .notFound, error.failure?.rawCode ?? "")
    }

    let suggestion = try await client.suggest(
        heading: "stress: held for review \(UUID().uuidString.prefix(8))",
        description: "written by the stress run"
    )
    await report.check("a new suggestion is not approved", !suggestion.isApproved)
    do {
        _ = try await client.feature(id: suggestion.id)
        await report.fail("reading back your own suggestion", "it was visible")
    } catch let error as VoteFirstError {
        await report.check("its own author cannot read it back yet", error.code == .notFound)
    }
}

// MARK: - The rate limiter

await scenario("The rate limiter, and coming back from it") {
    let client = try freshClient()
    var limited: APIFailure?
    var mints = 0

    for _ in 0..<400 {
        do {
            let one = try freshClient()
            _ = try await one.ensureIdentity()
            mints += 1
        } catch let error as VoteFirstError {
            if error.code == .rateLimited {
                limited = error.failure
                break
            }
            throw error
        }
    }

    guard let limited else {
        await report.note("\(mints) identity mints did not reach the limiter, so recovery was not exercised")
        return
    }

    await report.pass("the limiter answered after \(mints) mints", "status \(limited.status)")
    await report.check("it says how long to wait", limited.retryAfter != nil,
                       "Retry-After \(limited.retryAfter.map { String($0) } ?? "absent")")
    await report.check("the client treats it as worth retrying",
                       VoteFirstError.api(limited).isRetryable)

    let wait = limited.retryAfter ?? 5
    try await Task.sleep(nanoseconds: UInt64((wait + 1) * 1_000_000_000))
    let recovered = try await freshClient().ensureIdentity()
    await report.check("it lets a voter through again after the wait",
                       recovered.voterID.hasPrefix("anon_"))

    // The board, read while the mint bucket is still spent, and the check names
    // what came back rather than the literal true it used to assert: a read held
    // back by the mint limit would have thrown before this line and been reported
    // as the scenario failing, under no name at all.
    let readThrough = try await client.board()
    await report.check("reads were never held back by the mint limit",
                       !readThrough.project.slug.isEmpty, readThrough.project.slug)
}

exit(Int32(await report.summary()))
