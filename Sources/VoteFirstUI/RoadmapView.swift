#if canImport(SwiftUI)
import SwiftUI
import VoteFirstKit

/// The board's columns in the order the owner arranged them, each with the features filed in it.
public struct RoadmapView: View {
    private let slug: String?
    private let title: String
    private let navigates: Bool

    public init(board slug: String? = nil, title: String = "Roadmap") {
        self.init(board: slug, title: title, navigates: true)
    }

    private init(board slug: String?, title: String, navigates: Bool) {
        self.slug = slug
        self.title = title
        self.navigates = navigates
    }

    /// The same columns for a screen that already has navigation of its own.
    public var inline: RoadmapView {
        RoadmapView(board: slug, title: title, navigates: false)
    }

    public var body: some View {
        Standalone(title: title, navigates: navigates) {
            VoteFirstScreen { _ in
                RoadmapContent(slug: slug)
            }
        }
    }
}

struct RoadmapContent: View {
    @EnvironmentObject private var model: BoardModel
    @Environment(\.palette) private var palette
    let slug: String?
    @State private var refreshes = 0

    private var entry: BoardEntry? {
        guard let slug else { return model.roadmap }
        return model.board?.boards.first { $0.slug == slug }
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 22) {
                if let refusal = model.actionFailure {
                    ActionNotice(failure: refusal) { model.clearFailure() }
                }
                // Only where there is no board to show. A refresh that failed with
                // the columns already drawn used to replace every one of them with a
                // panel, and their pagers went with the view, so recovering refetched
                // the whole roadmap. The board is still correct; the message goes beside it.
                if let failure = model.failure, model.board == nil {
                    Notice(failure: failure) { Task { await model.load() } }
                } else if let entry {
                    if let failure = model.failure {
                        ActionNotice(failure: failure) { model.clearLoadFailure() }
                    }
                    ForEach(entry.columns) { column in
                        ColumnSection(scope: entry.kind == .roadmap ? .roadmap : .board(entry.slug),
                                      column: column,
                                      client: model.client,
                                      refreshes: refreshes)
                    }
                } else if model.isLoading {
                    Spinner()
                } else if model.board != nil {
                    // The board loaded and this screen's slug names none of its boards, because it was made private or renamed.
                    Notice(symbol: "square.dashed", title: "This board is not here",
                           detail: "The project may have made it private, or given it a new address.")
                }

                AboutFooter(showBranding: model.project?.showBranding ?? false, config: VoteFirst.config)
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
        }
        .background(palette.background.ignoresSafeArea())
        .refreshable {
            await model.load()
            // Each column pages itself and reloads only on first appearance, so pulling down refreshed the document and nothing else.
            refreshes += 1
            await model.flushPending()
        }
    }
}

struct ColumnSection: View {
    @EnvironmentObject private var model: BoardModel
    @Environment(\.palette) private var palette
    @StateObject private var pager: FeaturePager

    private let scope: FeatureQuery.Scope
    private let column: Column
    /// Bumped by a pull to refresh on the screen above.
    private let refreshes: Int

    init(scope: FeatureQuery.Scope, column: Column, client: VoteFirstClient, refreshes: Int = 0) {
        self.scope = scope
        self.column = column
        self.refreshes = refreshes
        _pager = StateObject(wrappedValue: FeaturePager(client: client))
    }

    private func reload() {
        pager.reload(FeatureQuery(sort: .board, scope: scope, column: column.id, perPage: 10))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text(column.name)
                    .font(.title3.weight(.semibold))
                    .foregroundColor(palette.text)
                if pager.total > 0 {
                    Chip(text: "\(pager.total)", tint: Color(hex: column.color) ?? palette.accent)
                }
                Spacer()
                if !column.isVotable {
                    Label("Closed to votes", systemImage: "lock")
                        .font(.caption)
                        .foregroundColor(palette.secondaryText)
                }
            }

            // A column that failed to load said "Nothing in this column yet." with
            // no error and no way back, which is a false statement about the
            // customer's product. The sibling feed grew both branches; this had neither.
            if let failure = pager.failure {
                ActionNotice(failure: failure) { pager.clearFailure() }
            } else if pager.isEmpty {
                Text("Nothing in this column yet.")
                    .font(.subheadline)
                    .foregroundColor(palette.secondaryText)
            }

            ForEach(pager.items.filter { !model.isHidden($0) }) { feature in
                NavigationLink(destination: FeatureDetailView(feature: feature)) {
                    FeatureRow(feature: feature)
                }
                .buttonStyle(.plain)
            }

            if pager.isLoading {
                Spinner()
            } else if pager.hasMore {
                Button("Show more") { pager.loadMore() }
                    .font(.subheadline)
                    .tint(palette.accent)
            }
        }
        .onAppear {
            guard pager.items.isEmpty else { return }
            reload()
        }
        .onChange(of: refreshes) { _ in reload() }
    }
}
#endif
