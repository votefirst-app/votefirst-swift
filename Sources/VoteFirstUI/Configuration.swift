#if canImport(SwiftUI)
import Foundation

public struct Configuration: Sendable, Equatable {
    /// Where a report is sent; without it, reporting still hides the content on this device.
    public var supportEmail: String?

    /// Shown in the About footer when set, since Apple asks a host with user written content to publish terms.
    public var termsURL: URL?
    public var privacyURL: URL?

    public init() {}
}
#endif
