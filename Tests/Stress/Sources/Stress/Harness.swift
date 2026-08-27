import Foundation
import VoteFirstKit

#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

let host = URL(string: ProcessInfo.processInfo.environment["VOTEFIRST_HOST"] ?? "http://localhost:18080")!
let project = ProcessInfo.processInfo.environment["VOTEFIRST_PROJECT"] ?? "demo-product"
let key = ProcessInfo.processInfo.environment["VOTEFIRST_KEY"] ?? "vf_pk_31e91b2c1e89d7510461e004f4cb8fe9"

actor Report {
    private var passed = 0
    private var failed: [String] = []
    private var notes: [String] = []

    func pass(_ name: String, _ detail: String = "") {
        passed += 1
        print("  ok   \(name)\(detail.isEmpty ? "" : "  \(detail)")")
    }

    func fail(_ name: String, _ detail: String) {
        failed.append("\(name): \(detail)")
        print("  FAIL \(name)  \(detail)")
    }

    func check(_ name: String, _ condition: Bool, _ detail: String = "") {
        condition ? pass(name, detail) : fail(name, detail)
    }

    func note(_ text: String) {
        notes.append(text)
        print("  note \(text)")
    }

    func summary() -> Int {
        print("")
        if !notes.isEmpty {
            print("What the run found and did not fix:")
            notes.forEach { print("  - \($0)") }
            print("")
        }
        if failed.isEmpty {
            print("\(passed) checks, all clean")
            return 0
        }
        print("\(passed) passed, \(failed.count) FAILED")
        failed.forEach { print("  - \($0)") }
        return 1
    }
}

let report = Report()

func freshClient(store: TokenStore = InMemoryTokenStore()) throws -> VoteFirstClient {
    try VoteFirstClient(project: project, key: key, host: host, tokenStore: store)
}

func scenario(_ title: String, _ body: () async throws -> Void) async {
    print("\n\(title)")
    do {
        try await body()
    } catch {
        await report.fail(title, "threw \(error)")
    }
}

/// A transport that can be switched off, so a run can go offline without unplugging anything.
final class SwitchableTransport: Transport, @unchecked Sendable {
    private let real = URLSessionTransport()
    private let lock = NSLock()
    private var offline = false
    private var sent = 0

    var requestCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return sent
    }

    func goOffline() {
        lock.lock()
        offline = true
        lock.unlock()
    }

    func comeBack() {
        lock.lock()
        offline = false
        lock.unlock()
    }

    private func record() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        sent += 1
        return offline
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        if record() { throw URLError(.notConnectedToInternet) }
        return try await real.send(request)
    }
}

/// Sends every request twice and answers with the first, letting both finish, because cancelling the loser stranded the claimed idempotency key.
final class DoublingTransport: Transport, @unchecked Sendable {
    private let real = URLSessionTransport()

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        async let one = real.send(request)
        async let two = real.send(request)
        let (first, second) = try await (one, two)
        return first.1.statusCode < 400 ? first : second
    }
}

func votableFeature() async throws -> (Feature, Column) {
    let client = try freshClient()
    let board = try await client.board()
    guard let roadmap = board.boards.first(where: { $0.kind == .roadmap }),
          let column = roadmap.columns.first(where: { $0.isVotable })
    else { throw Failure("this project has no votable column") }

    let page = try await client.features(FeatureQuery(sort: .top, column: column.id, perPage: 1))
    guard let feature = page.items.first else { throw Failure("the votable column is empty") }
    return (feature, column)
}

struct Failure: Error, CustomStringConvertible {
    let description: String
    init(_ description: String) { self.description = description }
}

/// Writes an entry straight back into the outbox file, the state a process killed before clearing its queue leaves.
func requeue(_ entry: PendingWrite) {
    guard let url = VoteFirstStorage.directory(project: project)?
        .appendingPathComponent("outbox.json"),
        let data = try? JSONEncoder().encode([entry])
    else { return }
    try? data.write(to: url, options: .atomic)
}
