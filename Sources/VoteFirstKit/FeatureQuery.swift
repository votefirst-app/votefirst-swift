import Foundation

/// The order a thread is read in. Replies stay oldest first whichever of these is asked for.
public enum CommentSort: String, Codable, Sendable, CaseIterable {
    case newest
    case oldest
    /// Most liked first, which is the closest a thread gets to what everybody agreed on.
    case top
}

public struct FeatureQuery: Sendable, Equatable {
    public enum Sort: String, Codable, Sendable, CaseIterable {
        /// The order the owner arranged, which is what the hosted board draws.
        case board
        case top
        /// The plain headcount, whatever the project weights by, which is the order a share of voters is measured in.
        case votes
        case trending
        case new
        case oldest
        case comments
    }

    /// Which features are in view at all, as three cases rather than a shape that can express what the server refuses.
    public enum Scope: Sendable, Hashable {
        case roadmap
        case board(String)
        /// Every public feature regardless of the board it is filed on, which is what a most wanted list asks.
        case everyBoard
    }

    public var sort: Sort
    public var scope: Scope
    /// One column of whichever board is in view; minus one is the roadmap's archive and is not sent elsewhere.
    public var column: Int?
    public var tagIDs: [Int]
    public var statuses: [FeatureStatus]
    public var search: String?
    public var page: Int
    public var perPage: Int

    public init(
        sort: Sort = .top,
        scope: Scope = .roadmap,
        column: Int? = nil,
        tagIDs: [Int] = [],
        statuses: [FeatureStatus] = [],
        search: String? = nil,
        page: Int = 1,
        perPage: Int = 20
    ) {
        self.sort = sort
        self.scope = scope
        self.column = column
        self.tagIDs = tagIDs
        self.statuses = statuses
        self.search = search
        self.page = page
        self.perPage = perPage
    }

    var queryItems: [URLQueryItem] {
        var items = [URLQueryItem(name: "sort", value: sort.rawValue)]
        switch scope {
        case .roadmap:
            break
        case let .board(slug):
            items.append(URLQueryItem(name: "board", value: slug))
        case .everyBoard:
            items.append(URLQueryItem(name: "scope", value: "project"))
        }
        if scope != .everyBoard, let column {
            items.append(URLQueryItem(name: "column", value: String(column)))
        }
        items += tagIDs.map { URLQueryItem(name: "tag", value: String($0)) }
        items += statuses.map { URLQueryItem(name: "status", value: $0.rawValue) }
        if let search, !search.isEmpty { items.append(URLQueryItem(name: "q", value: search)) }
        items.append(URLQueryItem(name: "page", value: String(max(page, 1))))
        items.append(URLQueryItem(name: "per_page", value: String(min(max(perPage, 1), 100))))
        return items
    }

    public func page(_ number: Int) -> FeatureQuery {
        var copy = self
        copy.page = number
        return copy
    }
}
