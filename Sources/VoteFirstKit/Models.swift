import Foundation

public struct Project: Codable, Sendable, Equatable {
    public var name: String
    public var slug: String
    public var description: String?
    /// Strings rather than URLs, because the server stores whatever the owner pasted and a bad one would fail the whole document's decode.
    public var logoURL: String?
    public var bannerURL: String?
    public var currencySymbol: String?
    public var showBranding: Bool
    public var voterCount: Int

    enum CodingKeys: String, CodingKey {
        case name, slug, description
        case logoURL = "logo_url"
        case bannerURL = "banner_url"
        case currencySymbol = "currency_symbol"
        case showBranding = "show_branding"
        case voterCount = "voter_count"
    }
}

public struct Tag: Codable, Sendable, Equatable, Identifiable {
    public var id: Int
    public var name: String
}

/// Not an enum: the server can add a value, and an enum would fail the whole decode rather than the one field.
public struct BoardKind: RawRepresentable, Codable, Sendable, Hashable {
    public var rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }

    public static let roadmap = BoardKind(rawValue: "roadmap")
    public static let custom = BoardKind(rawValue: "custom")
}

public struct BoardRef: Codable, Sendable, Equatable, Identifiable {
    public var id: Int
    public var slug: String
    public var name: String
    public var kind: BoardKind
}

public struct Column: Codable, Sendable, Equatable, Identifiable {
    public var id: Int
    public var name: String
    public var color: String?
    public var position: Int
    public var status: String?
    public var isVotable: Bool

    enum CodingKeys: String, CodingKey {
        case id, name, color, position, status
        case isVotable = "is_votable"
    }
}

public struct ColumnRef: Codable, Sendable, Equatable, Identifiable {
    public var id: Int
    public var name: String
    public var color: String?
}

public struct BoardEntry: Codable, Sendable, Equatable, Identifiable {
    public var id: Int
    public var slug: String
    public var name: String
    public var kind: BoardKind
    public var columns: [Column]
}

public struct DisplaySettings: Codable, Sendable, Equatable {
    public var showVotes: Bool
    public var showViews: Bool
    public var showComments: Bool
    public var showProgress: Bool
    public var showDenied: Bool
    public var showArchived: Bool
    public var allowVoting: Bool
    public var allowComments: Bool
    public var allowSuggestions: Bool
    public var scoreIsWeighted: Bool
    public var defaultMode: String

    enum CodingKeys: String, CodingKey {
        case showVotes = "show_votes"
        case showViews = "show_views"
        case showComments = "show_comments"
        case showProgress = "show_progress"
        case showDenied = "show_denied"
        case showArchived = "show_archived"
        case allowVoting = "allow_voting"
        case allowComments = "allow_comments"
        case allowSuggestions = "allow_suggestions"
        case scoreIsWeighted = "score_is_weighted"
        case defaultMode = "default_mode"
    }
}

public struct Capabilities: Codable, Sendable, Equatable {
    public var canVote: Bool
    public var canComment: Bool
    public var canSuggest: Bool
    public var canLike: Bool

    enum CodingKeys: String, CodingKey {
        case canVote = "can_vote"
        case canComment = "can_comment"
        case canSuggest = "can_suggest"
        case canLike = "can_like"
    }
}

public struct ThemePalette: Codable, Sendable, Equatable {
    public var background: String
    public var text: String
    public var textSecondary: String
    public var accent: String
    public var cardBackground: String
    public var border: String

    enum CodingKeys: String, CodingKey {
        case background, text, accent, border
        case textSecondary = "text_secondary"
        case cardBackground = "card_background"
    }
}

public struct BoardTheme: Codable, Sendable, Equatable {
    public var dark: ThemePalette
    public var light: ThemePalette
    public var font: String?
    public var radius: String?
}

public struct Board: Codable, Sendable, Equatable {
    public var project: Project
    public var boards: [BoardEntry]
    public var tags: [Tag]
    public var display: DisplaySettings
    public var theme: BoardTheme
    public var capabilities: Capabilities
}

public struct FeatureStatus: RawRepresentable, Codable, Sendable, Hashable, CaseIterable {
    public var rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }

    public static let open = FeatureStatus(rawValue: "open")
    public static let planned = FeatureStatus(rawValue: "planned")
    public static let inProgress = FeatureStatus(rawValue: "in_progress")
    public static let done = FeatureStatus(rawValue: "done")
    public static let denied = FeatureStatus(rawValue: "denied")
    public static let archived = FeatureStatus(rawValue: "archived")

    public static let allCases: [FeatureStatus] = [.open, .planned, .inProgress, .done, .denied, .archived]
}

public struct FeatureRef: Codable, Sendable, Equatable, Identifiable {
    public var id: Int
    public var heading: String
}

public struct ReleaseRef: Codable, Sendable, Equatable, Identifiable {
    public var id: Int
    public var name: String
}

public struct Feature: Codable, Sendable, Equatable, Identifiable {
    public var id: Int
    public var heading: String
    public var description: String?
    /// The owner's own answer to this feature, nil when there is none.
    public var developerResponse: String?
    /// Whether that answer is a refusal. Optional because a server older than the field says nothing, and then the status answers instead.
    public var responseIsDenial: Bool?
    public var status: FeatureStatus
    public var board: BoardRef
    public var column: ColumnRef
    public var tags: [Tag]
    public var progress: Int?
    public var voteCount: Int?
    public var score: Int?
    public var scoreIsWeighted: Bool
    public var hasVoted: Bool
    public var viewCount: Int?
    public var commentCount: Int?
    public var isPinned: Bool
    public var isApproved: Bool
    public var targetDate: Date?
    public var startDate: Date?
    public var release: ReleaseRef?
    public var changelogType: String?
    public var linkedFeature: FeatureRef?
    public var createdAt: Date
    public var updatedAt: Date

    enum CodingKeys: String, CodingKey {
        case id, heading, description, status, board, column, tags, progress, score, release
        case developerResponse = "developer_response"
        case responseIsDenial = "response_is_denial"
        case voteCount = "vote_count"
        case scoreIsWeighted = "score_is_weighted"
        case hasVoted = "has_voted"
        case viewCount = "view_count"
        case commentCount = "comment_count"
        case isPinned = "is_pinned"
        case isApproved = "is_approved"
        case targetDate = "target_date"
        case startDate = "start_date"
        case changelogType = "changelog_type"
        case linkedFeature = "linked_feature"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
    }
}

public struct Comment: Codable, Sendable, Equatable, Identifiable {
    public var id: Int
    public var parentID: Int?
    public var featureID: Int
    public var content: String
    public var authorName: String
    public var authorRole: String?
    public var isOwn: Bool
    public var likeCount: Int
    public var hasLiked: Bool
    public var createdAt: Date
    public var replies: [Comment]

    enum CodingKeys: String, CodingKey {
        case id, content, replies
        case parentID = "parent_id"
        case featureID = "feature_id"
        case authorName = "author_name"
        case authorRole = "author_role"
        case isOwn = "is_own"
        case likeCount = "like_count"
        case hasLiked = "has_liked"
        case createdAt = "created_at"
    }
}

public struct ReleaseFeature: Codable, Sendable, Equatable, Identifiable {
    public var id: Int
    public var heading: String
    public var voteCount: Int?
    public var changelogType: String?

    enum CodingKeys: String, CodingKey {
        case id, heading
        case voteCount = "vote_count"
        case changelogType = "changelog_type"
    }
}

public struct Release: Codable, Sendable, Equatable, Identifiable {
    public var id: Int
    public var name: String
    public var slug: String
    public var body: String?
    public var bodyHTML: String?
    public var publishedAt: Date?
    public var isFeatured: Bool
    public var viewCount: Int?
    public var features: [ReleaseFeature]

    enum CodingKeys: String, CodingKey {
        case id, name, slug, body, features
        case bodyHTML = "body_html"
        case publishedAt = "published_at"
        case isFeatured = "is_featured"
        case viewCount = "view_count"
    }
}

/// Not an enum, for the same reason BoardKind is not: the server can add a value and an enum would fail the whole decode.
public struct MessageKind: RawRepresentable, Codable, Sendable, Hashable {
    public var rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }

    public static let info = MessageKind(rawValue: "info")
    public static let warning = MessageKind(rawValue: "warning")
    public static let critical = MessageKind(rawValue: "critical")
}

public struct MessagePresentation: RawRepresentable, Codable, Sendable, Hashable {
    public var rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }

    public static let banner = MessagePresentation(rawValue: "banner")
    public static let alert = MessagePresentation(rawValue: "alert")
}

/// Something the project's owner wants this reader told, written after the app shipped and withdrawn without another release.
public struct Message: Codable, Sendable, Equatable, Identifiable {
    public var id: Int
    public var title: String
    /// Plain text. A server that could send markup to a native client would be a security surface, so it never does.
    public var body: String
    public var kind: MessageKind
    /// A hint about how to show it, not a command; a host is free to render either one its own way.
    public var presentation: MessagePresentation
    public var actionLabel: String?
    public var actionURL: String?
    public var isDismissible: Bool
    public var priority: Int
    public var startsAt: Date?
    public var endsAt: Date?
    public var createdAt: Date
    public var updatedAt: Date

    enum CodingKeys: String, CodingKey {
        case id, title, body, kind, presentation, priority
        case actionLabel = "action_label"
        case actionURL = "action_url"
        case isDismissible = "is_dismissible"
        case startsAt = "starts_at"
        case endsAt = "ends_at"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
    }
}

public struct MessageDismissed: Codable, Sendable, Equatable {
    public var messageID: Int
    public var dismissed: Bool

    enum CodingKeys: String, CodingKey {
        case dismissed
        case messageID = "message_id"
    }
}

public extension Message {
    /// The action, only when both halves of it arrived and the address is one a client should open.
    var action: (label: String, url: URL)? {
        guard let actionLabel, !actionLabel.isEmpty, let actionURL, let url = URL(string: actionURL),
              let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http"
        else { return nil }
        return (actionLabel, url)
    }
}

public struct IdentityKind: RawRepresentable, Codable, Sendable, Hashable {
    public var rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }

    public static let anonymous = IdentityKind(rawValue: "anonymous")
    public static let sso = IdentityKind(rawValue: "sso")
}

public struct Identity: Codable, Sendable, Equatable {
    public var voterID: String
    public var kind: IdentityKind
    public var anonToken: String?
    public var displayName: String
    public var banned: Bool
    public var votedFeatureIDs: [Int]

    enum CodingKeys: String, CodingKey {
        case kind, banned
        case voterID = "voter_id"
        case anonToken = "anon_token"
        case displayName = "display_name"
        case votedFeatureIDs = "voted_feature_ids"
    }
}

public struct VoteResult: Codable, Sendable, Equatable {
    public var featureID: Int
    public var hasVoted: Bool
    public var voteCount: Int?
    public var score: Int?

    enum CodingKeys: String, CodingKey {
        case score
        case featureID = "feature_id"
        case hasVoted = "has_voted"
        case voteCount = "vote_count"
    }
}

public struct LikeResult: Codable, Sendable, Equatable {
    public var commentID: Int
    public var hasLiked: Bool
    public var likeCount: Int

    enum CodingKeys: String, CodingKey {
        case commentID = "comment_id"
        case hasLiked = "has_liked"
        case likeCount = "like_count"
    }
}

public struct CommentDeleted: Codable, Sendable, Equatable {
    public var featureID: Int
    public var deleted: Bool
    public var commentCount: Int?

    enum CodingKeys: String, CodingKey {
        case deleted
        case featureID = "feature_id"
        case commentCount = "comment_count"
    }
}

public extension Feature {
    /// Whether the owner's answer turned this feature down, which archiving it would otherwise hide from the status.
    var isDenial: Bool { responseIsDenial ?? (status == .denied) }

    /// The same feature carrying the vote just recorded, for a host that holds features of its own.
    func applying(_ result: VoteResult) -> Feature {
        guard result.featureID == id else { return self }
        var updated = self
        updated.hasVoted = result.hasVoted
        if let count = result.voteCount { updated.voteCount = count }
        if let score = result.score { updated.score = score }
        return updated
    }
}

public extension Comment {
    func applying(_ result: LikeResult) -> Comment {
        guard result.commentID == id else { return self }
        var updated = self
        updated.hasLiked = result.hasLiked
        updated.likeCount = result.likeCount
        return updated
    }
}

public extension Board {
    /// Whether a vote on this feature would be accepted, since an owner can close one column; an unknown board is treated as votable.
    func allowsVoting(on feature: Feature) -> Bool {
        guard display.allowVoting, capabilities.canVote else { return false }
        guard let entry = boards.first(where: { $0.slug == feature.board.slug }),
              let column = entry.columns.first(where: { $0.id == feature.column.id })
        else { return true }
        return column.isVotable
    }

    var allowsComments: Bool { display.allowComments && capabilities.canComment }

    var allowsSuggestions: Bool { display.allowSuggestions && capabilities.canSuggest }
}
