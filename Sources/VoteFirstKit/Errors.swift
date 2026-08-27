import Foundation

#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Every error code API v3 can return, taken from the Go constants because two of them are missing from the published OpenAPI document.
public enum ErrorCode: String, Sendable, Equatable {
    case notFound = "not_found"
    case missingKey = "missing_key"
    case invalidKey = "invalid_key"
    case keyWrongProject = "key_wrong_project"
    case identityRequired = "identity_required"
    case identityInvalid = "identity_invalid"
    case notAllowed = "not_allowed"
    case voterBanned = "voter_banned"
    case validationFailed = "validation_failed"
    case alreadyExists = "already_exists"
    /// An earlier copy of this same write is still running. Safe to send again.
    case idempotencyInProgress = "idempotency_in_progress"
    /// This idempotency key was used for a different route, so it may not be reused.
    case idempotencyMismatch = "idempotency_mismatch"
    case rateLimited = "rate_limited"
    case tooLarge = "too_large"
    case originNotAllowed = "origin_not_allowed"
    case serverFault = "internal"
    case unrecognised = ""
}

public struct APIFailure: Error, Sendable, Equatable {
    public let code: ErrorCode
    public let rawCode: String
    public let message: String
    public let field: String?
    public let status: Int
    public let requestID: String?
    public let retryAfter: TimeInterval?
}

public enum VoteFirstError: Error, Sendable {
    /// The credential does not carry the publishable prefix, refused at construction because a key opening API v2 must never ship.
    case secretCredentialRefused
    /// A call was made before the key was handed over.
    case notStarted
    case api(APIFailure)
    case network(String)
    case decoding(String)
    case invalidResponse

    public var failure: APIFailure? {
        if case let .api(failure) = self { return failure }
        return nil
    }

    public var code: ErrorCode? {
        failure?.code
    }

    public var isRetryable: Bool {
        switch self {
        case .network:
            return true
        case let .api(failure):
            if failure.code == .rateLimited || failure.status >= 500 { return true }
            // An idempotency conflict has a code of its own now; a plain 409 means the vote already stands, and Retry-After covers older servers.
            if failure.code == .idempotencyInProgress { return true }
            return failure.code == .alreadyExists && failure.retryAfter != nil
        default:
            return false
        }
    }
}

extension VoteFirstError {
    /// A URLError's own description is written for a developer, and a hand made one has none, so a sentence is supplied.
    static func network(_ error: Error) -> VoteFirstError {
        guard let url = error as? URLError else { return .network(error.localizedDescription) }

        switch url.code {
        case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed,
             .internationalRoamingOff, .callIsActive:
            return .network("There is no connection right now.")
        case .timedOut:
            return .network("The server took too long to answer.")
        case .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed:
            return .network("Could not reach the server.")
        case .secureConnectionFailed, .serverCertificateUntrusted,
             .serverCertificateHasBadDate, .serverCertificateNotYetValid:
            return .network("The connection to the server is not secure.")
        default:
            return .network(url.localizedDescription)
        }
    }
}

extension VoteFirstError {
    /// What a reader of the host's app is shown, without the route, header name or project slug errorDescription hands a developer.
    public var readerDescription: String {
        switch self {
        case .secretCredentialRefused, .notStarted:
            return "This feature is not set up correctly."
        case let .network(detail):
            return detail
        case .decoding, .invalidResponse:
            return "Something went wrong. Please try again."
        case let .api(failure):
            switch failure.code {
            case .voterBanned:
                return "You cannot post here."
            case .identityRequired, .identityInvalid:
                return "Something went wrong. Please try again."
            case .notAllowed:
                return "That is not allowed here."
            case .notFound:
                return "That is no longer here."
            case .validationFailed:
                // The only server message written for whoever typed something.
                return failure.message
            case .alreadyExists:
                return "That has already been done."
            case .idempotencyInProgress:
                return "Still sending. Give it a moment."
            case .idempotencyMismatch:
                return "Something went wrong. Please try again."
            case .rateLimited:
                return "Too many requests. Try again in a moment."
            case .tooLarge:
                return "That is too long."
            case .missingKey, .invalidKey, .keyWrongProject, .originNotAllowed:
                return "This feature is not set up correctly."
            case .serverFault, .unrecognised:
                return "Something went wrong. Please try again."
            }
        }
    }
}

public extension VoteFirstError {
    /// The failure worth showing a reader, or nil when there is none.
    ///
    /// SwiftUI cancels a view's task when the screen goes away and when a pull to
    /// refresh is dragged off, and a CancellationError put in front of a reader
    /// reads as "The operation couldn't be completed. (Swift.CancellationError
    /// error 1.)" — in a panel, on somebody's customer's phone. Every catch-all
    /// in the interface goes through this rather than each remembering.
    static func shown(_ error: Error) -> VoteFirstError? {
        if error is CancellationError { return nil }
        if let failure = error as? VoteFirstError { return failure }
        return .network(error.localizedDescription)
    }
}

extension VoteFirstError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .secretCredentialRefused:
            return "That is a secret API key. Use the project's embed key, which starts with vf_pk_."
        case .notStarted:
            return "VoteFirst.start has not been called yet."
        case let .api(failure):
            return failure.message
        case let .network(detail):
            return detail
        case let .decoding(detail):
            return "The server sent something this version does not understand. \(detail)"
        case .invalidResponse:
            return "The server sent a response that was not HTTP."
        }
    }
}
