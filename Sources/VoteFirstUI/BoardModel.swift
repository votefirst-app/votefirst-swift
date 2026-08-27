#if canImport(SwiftUI)
import SwiftUI
import VoteFirstKit

/// The board document, the voter, and the votes this session changed, which is all the screens share.
@MainActor
final class BoardModel: ObservableObject {
    @Published private(set) var board: Board?
    @Published private(set) var identity: Identity?
    /// The board itself could not be loaded, so there is nothing to draw; this failure replaces a screen.
    @Published private(set) var failure: VoteFirstError?
    /// A single refused write, said beside the board rather than instead of it, because the board is still correct.
    @Published private(set) var actionFailure: VoteFirstError?
    @Published private(set) var isLoading = false
    @Published private(set) var pendingWrites = 0

    /// What this session did to a vote, laid over what the server last said.
    @Published private(set) var votes: [Int: (hasVoted: Bool, count: Int?)] = [:]
    @Published private(set) var voting: Set<Int> = []

    @Published private(set) var safety: SafetyList

    @Published var preferences: BoardPreferences {
        didSet { preferenceStore.save(preferences) }
    }

    let client: VoteFirstClient
    private let safetyStore: SafetyStore
    private let preferenceStore: PreferenceStore

    init(client: VoteFirstClient) {
        self.client = client
        self.safetyStore = SafetyStore(project: client.project)
        self.safety = safetyStore.load()
        self.preferenceStore = PreferenceStore(project: client.project)
        self.preferences = preferenceStore.load()
    }

    var project: Project? { board?.project }
    var tags: [Tag] { board?.tags ?? [] }
    var display: DisplaySettings? { board?.display }
    var roadmap: BoardEntry? { board?.boards.first { $0.kind == .roadmap } }
    var customBoards: [BoardEntry] { board?.boards.filter { $0.kind == .custom } ?? [] }
    var isBanned: Bool { identity?.banned ?? false }
    /// A project can turn any of these off on its hosted board, and the app is the same board.
    var showsVotes: Bool { display?.showVotes ?? true }
    var showsComments: Bool { display?.showComments ?? true }
    var showsProgress: Bool { display?.showProgress ?? true }
    var showsViews: Bool { VoteFirst.config.showsViewCounts && (display?.showViews ?? false) }
    var scoreIsWeighted: Bool { display?.scoreIsWeighted ?? false }
    /// What the host pinned. The board's own light or dark setting only applies when the host asked for the board's look as well.
    var pinnedScheme: ColorScheme? {
        VoteFirst.theme.colorScheme ?? (VoteFirst.theme.appearance == .board ? display?.preferredScheme : nil)
    }

    /// The stages this board has, named as the owner named them, ordered from shipped to only asked for.
    var stages: [(status: FeatureStatus, name: String)] {
        let order: [FeatureStatus] = [.done, .inProgress, .planned, .open, .denied]
        let columns = roadmap?.columns ?? []
        return order.compactMap { status in
            if status == .denied, board?.display.showDenied == false { return nil }
            return columns.first { $0.status == status.rawValue }.map { (status, $0.name) }
        }
    }

    var shownStages: [(status: FeatureStatus, name: String)] {
        stages.filter { preferences.shows($0.status) }
    }

    /// Turning the last stage off would ask for no stage, which the server answers with every stage.
    func isLastShown(_ status: FeatureStatus) -> Bool {
        preferences.shows(status) && shownStages.count == 1
    }

    func loadIfNeeded() async {
        guard board == nil, !isLoading else { return }
        await load()
    }

    func load() async {
        isLoading = true
        failure = nil
        actionFailure = nil
        do {
            // Always asked again: this is the first load or a deliberate refresh, and the client holds the copy every other caller reads.
            board = try await client.board(refresh: true)
        } catch let error as VoteFirstError {
            failure = error
        } catch {
            failure = VoteFirstError.shown(error) ?? failure
        }

        // Separately, and never into the field that replaces the screen, or a 429
        // draws an error over a loaded board. The guard is this load's own outcome
        // rather than board != nil: on a refresh the assignment above does not
        // happen when the fetch throws, so board still held the previous document
        // and the guard passed on a load that had just failed, firing a second
        // doomed request and drawing two panels saying the same sentence.
        if failure == nil {
            do {
                identity = try await client.ensureIdentity()
                var seeded: [Int: (hasVoted: Bool, count: Int?)] = [:]
                for id in identity?.votedFeatureIDs ?? [] {
                    // Not the uniqueKeysWithValues initialiser, which traps on a duplicate the server can legitimately produce.
                    seeded[id] = (true, nil)
                }
                votes = seeded
            } catch let error as VoteFirstError {
                actionFailure = error
            } catch {
                actionFailure = VoteFirstError.shown(error) ?? actionFailure
            }
        }
        isLoading = false
        await refreshPending()
    }

    /// Anything left from a launch with no network goes out as soon as one call has succeeded.
    func flushPending() async {
        // The count is asked of the client, because a write queued elsewhere never touched this model.
        guard await !client.pendingWrites().isEmpty else { return }
        _ = await client.flushOutbox()
        await refreshPending()
    }

    private func refreshPending() async {
        pendingWrites = await client.pendingWrites().count
    }

    /// What this session knows about a vote, over the server's last word; the count falls back to the feature's own.
    func state(of feature: Feature) -> (hasVoted: Bool, count: Int?) {
        guard let local = votes[feature.id] else { return (feature.hasVoted, feature.voteCount) }
        return (local.hasVoted, local.count ?? feature.voteCount)
    }

    func canVote(on feature: Feature) -> Bool {
        board?.allowsVoting(on: feature) ?? false
    }

    func toggleVote(on feature: Feature) async {
        guard !voting.contains(feature.id) else { return }
        voting.insert(feature.id)
        defer { voting.remove(feature.id) }

        let before = state(of: feature)
        votes[feature.id] = (!before.hasVoted, before.count.map { before.hasVoted ? $0 - 1 : $0 + 1 })

        do {
            let result = before.hasVoted
                ? try await client.unvote(featureID: feature.id)
                : try await client.upvote(featureID: feature.id)
            votes[feature.id] = (result.hasVoted, result.voteCount ?? before.count)
            actionFailure = nil
        } catch let error as VoteFirstError {
            votes[feature.id] = before
            actionFailure = error
        } catch {
            votes[feature.id] = before
            actionFailure = VoteFirstError.shown(error) ?? actionFailure
        }
        await refreshPending()
    }

    /// A vote the host made through the actions rather than the board, so a screen already open redraws.
    func adopt(vote featureID: Int, hasVoted: Bool, count: Int?) {
        votes[featureID] = (hasVoted, count)
    }

    func clearFailure() {
        actionFailure = nil
    }

    /// Puts away a message about a refresh that failed while the board was already on screen.
    func clearLoadFailure() {
        failure = nil
    }

    /// Re-reads who this device is, after a sign in, a sign out or a forget.
    ///
    /// The screens seed their lit vote buttons and their ban state from the
    /// identity they loaded with, and nothing reloaded it: a reader who signed in
    /// kept the anonymous voter's votes lit, and a ban followed the wrong person.
    func reloadIdentity() async {
        do {
            identity = try await client.ensureIdentity()
            var seeded: [Int: (hasVoted: Bool, count: Int?)] = [:]
            for id in identity?.votedFeatureIDs ?? [] {
                seeded[id] = (true, nil)
            }
            votes = seeded
        } catch let error as VoteFirstError {
            actionFailure = error
        } catch {
            actionFailure = VoteFirstError.shown(error) ?? actionFailure
        }
        await refreshPending()
    }

    // MARK: - What this reader has hidden

    func isHidden(_ feature: Feature) -> Bool {
        safety.hiddenFeatures.contains(feature.id)
    }

    func isHidden(_ comment: Comment) -> Bool {
        safety.hiddenComments.contains(comment.id) || safety.blockedAuthors.contains(comment.authorName)
    }

    func report(_ subject: SafetySubject) {
        switch subject {
        case let .feature(id): safety.hiddenFeatures.insert(id)
        case let .comment(id, _): safety.hiddenComments.insert(id)
        }
        safetyStore.save(safety)
    }

    func block(author: String) {
        safety.blockedAuthors.insert(author)
        safetyStore.save(safety)
    }

    func unblock(author: String) {
        safety.blockedAuthors.remove(author)
        safetyStore.save(safety)
    }

    func unhideReported() {
        safety.hiddenComments = []
        safety.hiddenFeatures = []
        safetyStore.save(safety)
    }
}
#endif
