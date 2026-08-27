#if canImport(SwiftUI)
import Foundation

public struct Configuration: Sendable, Equatable {
    /// Where a report is sent; without it, reporting still hides the content on this device.
    public var supportEmail: String?

    /// Shown in the About footer when set, since Apple asks a host with user written content to publish terms.
    public var termsURL: URL?
    public var privacyURL: URL?

    /// Hides every view count, whatever the board publishes. Some apps would rather not tell a reader how few people looked.
    public var showsViewCounts = true

    public init() {}
}
#endif
