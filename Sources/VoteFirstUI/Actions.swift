#if canImport(SwiftUI)
import Foundation
import VoteFirstKit

/// Every route the API has, one call per request, for a host drawing their own interface; the project and voter are never arguments.
public extension VoteFirst {

    // MARK: - Who is voting

    /// The voter this app writes as, minted on first use and kept on the device; a banned voter still reads everything.
    @discardableResult
    static func me() async throws -> Identity {
        try await started().ensureIdentity()
    }

    // MARK: - Reading

    /// The project, its boards and columns, its tags and what it allows, kept after the first call; pass refresh to ask again.
    static func board(refresh: Bool = false) async throws -> Board {
        // The client holds it. A second cache here was never populated by the built
        // in screens and never consulted by them, so a screen and this call were
        // two requests against two caches that could hold different documents.
        try await started().board(refresh: refresh)
    }

    /// A page of features, the roadmap most wanted first, narrowed by FeatureQuery.
    static func features(_ query: FeatureQuery = FeatureQuery()) async throws -> Page<Feature> {
        try await started().features(query)
    }

    static func feature(id: Int) async throws -> Feature {
        try await started().feature(id: id)
    }

    static func comments(featureID: Int, page: Int = 1,
                         perPage: Int = 20) async throws -> Page<Comment> {
        try await started().comments(featureID: featureID, page: page, perPage: perPage)
    }

    static func changelog(page: Int = 1, perPage: Int = 20) async throws -> Page<Release> {
        try await started().changelog(page: page, perPage: perPage)
    }

    static func release(id: Int) async throws -> Release {
        try await started().release(id: id)
    }

    /// What the owner wants this reader told right now. The view modifier draws these; this is for a host drawing its own.
    static func messages(page: Int = 1, perPage: Int = 20) async throws -> Page<Message> {
        try await started().messages(page: page, perPage: perPage)
    }

    /// Puts a message away for this voter everywhere, not only on this device.
    @discardableResult
    static func dismiss(messageID: Int) async throws -> MessageDismissed {
        try await started().dismiss(messageID: messageID)
    }

    // MARK: - Voting

    /// Records this voter's vote; ask the board whether the column allows it, and a vote already there returns hasVoted with no count.
    @discardableResult
    static func upvote(featureID: Int) async throws -> VoteResult {
        adopting(try await started().upvote(featureID: featureID))
    }

    /// Takes this voter's vote back. A vote that is not there is not an error either.
    @discardableResult
    static func unvote(featureID: Int) async throws -> VoteResult {
        adopting(try await started().unvote(featureID: featureID))
    }

    // MARK: - Suggesting and commenting

    /// Files a new feature, heading 254 characters and details 2000, held for the owner to approve before anyone sees it.
    @discardableResult
    static func suggest(_ heading: String, details: String = "") async throws -> Feature {
        try await started().suggest(heading: heading, description: details)
    }

    /// Comments on a feature, or replies when replyingTo names one; 2000 characters, and replies are one level deep.
    @discardableResult
    static func comment(_ text: String, featureID: Int,
                        replyingTo commentID: Int? = nil) async throws -> Comment {
        try await started().comment(featureID: featureID, content: text, parentID: commentID)
    }

    /// One route both likes a comment and takes the like back; LikeResult.hasLiked says which just happened.
    @discardableResult
    static func like(commentID: Int) async throws -> LikeResult {
        try await started().likeComment(id: commentID)
    }

    /// Only a comment this voter wrote can be deleted, and it takes its replies with it.
    @discardableResult
    static func delete(commentID: Int) async throws -> CommentDeleted {
        try await started().deleteComment(id: commentID)
    }

    // MARK: - Writes waiting for a connection

    static var waiting: Int {
        get async { await client?.pendingWrites().count ?? 0 }
    }

    /// Sends the queued writes and answers how many left the queue; the built in screens do it themselves.
    @discardableResult
    static func send() async -> Int {
        await client?.flushOutbox() ?? 0
    }
}

private extension VoteFirst {
    /// Keeps a built in screen already on a tab in step with a vote the host made through these calls.
    static func adopting(_ result: VoteResult) -> VoteResult {
        SharedModel.current()?.adopt(vote: result.featureID,
                                     hasVoted: result.hasVoted, count: result.voteCount)
        return result
    }
}
#endif
