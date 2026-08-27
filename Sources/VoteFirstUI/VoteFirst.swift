#if canImport(SwiftUI)
import Foundation
import SwiftUI
import VoteFirstKit

/// The whole setup surface: one key, which is safe to ship inside a binary.
@MainActor
public enum VoteFirst {
    public private(set) static var client: VoteFirstClient?

    /// Set when start was called with something that is not an embed key; a debug build traps first, at integration.
    public private(set) static var setupError: VoteFirstError?

    public static var theme = Theme()
    public static var config = Configuration()

    /// The key names its own board, so this is the only value an app needs.
    public static func start(_ key: String, host: URL = VoteFirstClient.defaultHost) {
        adopt { try VoteFirstClient(key: key, host: host) }
    }

    /// The same, naming the project as well, which saves the request that would otherwise look it up.
    public static func start(project: String, key: String, host: URL = VoteFirstClient.defaultHost) {
        adopt { try VoteFirstClient(project: project, key: key, host: host) }
    }

    private static func adopt(_ build: () throws -> VoteFirstClient) {
        do {
            client = try build()
            setupError = nil
        } catch let error as VoteFirstError {
            client = nil
            setupError = error
            assertionFailure(error.errorDescription ?? "VoteFirst could not be started")
        } catch {
            client = nil
            setupError = .network(error.localizedDescription)
        }
    }

    static func started() throws -> VoteFirstClient {
        guard let client else { throw setupError ?? .notStarted }
        return client
    }

    static func use(_ replacement: VoteFirstClient) {
        client = replacement
        setupError = nil
    }

    /// Names the person using your app, from a token your own server signs with the project's SSO secret; the secret never ships.
    @discardableResult
    public static func signIn(ssoToken token: String) async throws -> Identity {
        let view = try await started().signIn(ssoToken: token)
        await SharedModel.current()?.reloadIdentity()
        return view
    }

    public static func signOut() async {
        await client?.signOut()
        await SharedModel.current()?.reloadIdentity()
    }

    /// Forgets this device's voter entirely, including anything queued to send.
    public static func forget() async {
        await client?.forget()
        await SharedModel.current()?.reloadIdentity()
    }

    public typealias FeedbackView = VoteFirstUI.FeedbackView
    public typealias FeedbackLink = VoteFirstUI.FeedbackLink
    public typealias RoadmapView = VoteFirstUI.RoadmapView
    public typealias ChangelogView = VoteFirstUI.ChangelogView
    public typealias FeatureDetailView = VoteFirstUI.FeatureDetailView
    public typealias SubmitView = VoteFirstUI.SubmitView

    public typealias ReleaseView = VoteFirstUI.ReleaseView

    /// What the suite currently knows, for a host working out why a board is empty.
    public static var diagnostics: Diagnostics? {
        guard let model = SharedModel.current() else { return nil }
        return Diagnostics(
            project: model.board?.project.slug,
            isLoading: model.isLoading,
            failure: model.failure?.errorDescription,
            pendingWrites: model.pendingWrites
        )
    }

    public struct Diagnostics: Sendable, Equatable {
        public let project: String?
        public let isLoading: Bool
        public let failure: String?
        public let pendingWrites: Int
    }
}
#endif
