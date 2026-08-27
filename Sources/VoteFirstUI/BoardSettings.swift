#if canImport(SwiftUI)
import SwiftUI
import VoteFirstKit

/// What this reader chose to see: every stage the board publishes, which is what the hosted board shows.
struct BoardPreferences: Codable, Equatable {
    var hidden: Set<String> = ["archived"]
    var sort: FeatureQuery.Sort = .top
    /// Empty means every tag, which is what a board with no filter on shows.
    var tags: Set<Int> = []

    /// The orders worth offering a reader, out of the seven the API sorts by.
    static let sorts: [FeatureQuery.Sort] = [.top, .trending, .new, .comments]

    func shows(_ status: FeatureStatus) -> Bool {
        !hidden.contains(status.rawValue)
    }

    mutating func show(_ status: FeatureStatus, _ shown: Bool) {
        if shown {
            hidden.remove(status.rawValue)
        } else {
            hidden.insert(status.rawValue)
        }
    }

    mutating func pick(tag: Int, _ wanted: Bool) {
        if wanted { tags.insert(tag) } else { tags.remove(tag) }
    }
}

/// A file beside the hidden list, and never user defaults, for the same required reason API.
struct PreferenceStore {
    let url: URL?

    init(project: String) {
        url = VoteFirstStorage.directory(project: project)?.appendingPathComponent("view.json")
    }

    func load() -> BoardPreferences {
        guard let url, let data = try? Data(contentsOf: url) else { return BoardPreferences() }
        return (try? JSONDecoder().decode(BoardPreferences.self, from: data)) ?? BoardPreferences()
    }

    func save(_ preferences: BoardPreferences) {
        guard let url, let data = try? JSONEncoder().encode(preferences) else { return }
        try? data.write(to: url, options: .atomic)
    }
}

extension FeatureQuery.Sort {
    var shortTitle: String {
        switch self {
        case .board: return "Board"
        case .top: return "Top"
        case .votes: return "Most voted"
        case .trending: return "Trending"
        case .new: return "Newest"
        case .oldest: return "Oldest"
        case .comments: return "Discussed"
        }
    }
}
#endif
