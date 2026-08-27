#if canImport(SwiftUI)
import SwiftUI
import VoteFirstKit

/// The one line drop in: everything people asked for, ranked, bringing its own navigation, so use inline inside yours.
public struct FeedbackView: View {
    private let slug: String?
    private let title: String
    private let navigates: Bool

    /// Without a board it shows the roadmap, which is the board every project has.
    public init(board slug: String? = nil, title: String = "Feedback") {
        self.init(board: slug, title: title, navigates: true)
    }

    private init(board slug: String?, title: String, navigates: Bool) {
        self.slug = slug
        self.title = title
        self.navigates = navigates
    }

    /// The same board for a screen that already has navigation of its own.
    public var inline: FeedbackView {
        FeedbackView(board: slug, title: title, navigates: false)
    }

    public var body: some View {
        Standalone(title: title, navigates: navigates) {
            VoteFirstScreen { model in
                BoardContent(client: model.client, slug: slug)
            }
        }
    }
}

/// A row for your own settings list, pushing the board into your navigation.
public struct FeedbackLink: View {
    private let title: String
    private let slug: String?
    private let symbol: String?

    public init(_ title: String = "Feedback", board slug: String? = nil, systemImage symbol: String? = "lightbulb") {
        self.title = title
        self.slug = slug
        self.symbol = symbol
    }

    public var body: some View {
        NavigationLink(destination: FeedbackView(board: slug, title: title).inline) {
            if let symbol {
                Label(title, systemImage: symbol)
            } else {
                Text(title)
            }
        }
    }
}
#endif
