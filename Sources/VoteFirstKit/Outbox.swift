import Foundation

public struct PendingWrite: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let method: String
    public let path: String
    public let body: Data?
    public let queuedAt: Date
    /// Whether the reader was signed in when this write was made, since an SSO token is gone after a relaunch.
    public var signedIn: Bool = false

    /// The voter this write was made as, because a replay under a different voter never finds the server's stored answer.
    public var voterID: String = ""

    public init(id: String, method: String, path: String, body: Data?, queuedAt: Date,
                signedIn: Bool = false, voterID: String = "") {
        self.id = id
        self.method = method
        self.path = path
        self.body = body
        self.queuedAt = queuedAt
        self.signedIn = signedIn
        self.voterID = voterID
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(String.self, forKey: .id)
        method = try values.decode(String.self, forKey: .method)
        path = try values.decode(String.self, forKey: .path)
        body = try values.decodeIfPresent(Data.self, forKey: .body)
        queuedAt = try values.decode(Date.self, forKey: .queuedAt)
        // Absent in a queue written by an earlier version, where every entry went out as whoever the next launch was.
        signedIn = try values.decodeIfPresent(Bool.self, forKey: .signedIn) ?? false
        // Absent for the same reason, and an entry that cannot say who made it is replayed on the older rule.
        voterID = try values.decodeIfPresent(String.self, forKey: .voterID) ?? ""
    }

    /// The identifier the server keys its stored response on, minted once and carried for the write's whole life.
    public var idempotencyKey: String { id }
}

/// Writes that were attempted while the network was gone, kept across launches.
actor Outbox {
    private let url: URL?
    private var entries: [PendingWrite] = []
    private var loaded = false

    init(project: String) {
        url = VoteFirstStorage.directory(project: project)?
            .appendingPathComponent("outbox.json")
    }

    func pending() -> [PendingWrite] {
        load()
        return entries
    }

    func append(_ write: PendingWrite) {
        load()
        guard !entries.contains(where: { $0.id == write.id }) else { return }
        entries.append(write)
        save()
    }

    func remove(id: String) {
        load()
        let before = entries.count
        entries.removeAll { $0.id == id }
        if entries.count != before { save() }
    }

    /// Drops what can no longer be sent. queuedAt has been recorded since this
    /// file was written and read by nothing.
    func expire(olderThan lifetime: TimeInterval) {
        load()
        let cutoff = Date().addingTimeInterval(-lifetime)
        let before = entries.count
        entries.removeAll { $0.queuedAt < cutoff }
        if entries.count != before { save() }
    }

    func clear() {
        load()
        guard !entries.isEmpty else { return }
        entries = []
        save()
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        guard let url, let data = try? Data(contentsOf: url) else { return }
        entries = (try? JSONDecoder().decode([PendingWrite].self, from: data)) ?? []
    }

    private func save() {
        guard let url else { return }
        guard let data = try? JSONEncoder().encode(entries) else { return }
        try? data.write(to: url, options: .atomic)
    }
}
