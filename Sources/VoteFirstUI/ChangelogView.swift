#if canImport(SwiftUI)
import SwiftUI
import VoteFirstKit

/// What shipped, newest first, with the features each release carried.
public struct ChangelogView: View {
    private let title: String?
    private let navigates: Bool

    public init(title: String? = nil) {
        self.init(title: title, navigates: true)
    }

    private init(title: String?, navigates: Bool) {
        self.title = title
        self.navigates = navigates
    }

    /// The same releases for a screen that already has navigation of its own.
    public var inline: ChangelogView {
        ChangelogView(title: title, navigates: false)
    }

    public var body: some View {
        Standalone(title: title ?? "What's new", navigates: navigates) { model in
            ChangelogContent(client: model.client)
        }
    }
}

struct ChangelogContent: View {
    @EnvironmentObject private var model: BoardModel
    @Environment(\.palette) private var palette
    @StateObject private var releases: ReleasePager

    init(client: VoteFirstClient) {
        _releases = StateObject(wrappedValue: ReleasePager(client: client))
    }

    var body: some View {
        List {
            if let failure = releases.failure, releases.items.isEmpty {
                Section { Notice(failure: failure) { releases.reload() } }.plainRow()
            } else if releases.items.isEmpty && !releases.isLoading {
                Section {
                    Notice(symbol: "shippingbox", title: "Nothing has shipped yet",
                           detail: "Releases show up here as they go out.")
                }
                .plainRow()
            }

            if !releases.items.isEmpty {
                Section {
                    ForEach(releases.items) { release in
                        NavigationLink(destination: ReleaseContent(release: release)) {
                            ReleaseRow(release: release)
                        }
                        .onAppear { releases.loadMoreIfNeeded(after: release) }
                    }
                }
                .boardRow(palette)
            }

            // A page that failed with releases already on screen said nothing at all; the feed grew this branch and the changelog never did.
            if let paging = releases.failure, !releases.items.isEmpty {
                Section { ActionNotice(failure: paging) { releases.clearFailure() } }.boardRow(palette)
            }

            if releases.isLoading {
                Section { Spinner() }.plainRow()
            }

            Section {
                AboutFooter(showBranding: model.project?.showBranding ?? false, config: VoteFirst.config)
                    .plainRow()
            }
        }
        .boardListStyle()
        .boardSurface(palette)
        .softScrollEdge()
        .tint(palette.accent)
        .refreshable {
            await refreshing {
                releases.reload()
                await releases.settle()
            }
        }
        .onAppear { if releases.items.isEmpty { releases.reload() } }
    }
}

struct ReleaseRow: View {
    @EnvironmentObject private var model: BoardModel
    @Environment(\.palette) private var palette
    let release: Release

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(release.name)
                    .font(.callout.weight(.semibold))
                    .foregroundColor(palette.text)
                if release.isFeatured {
                    Chip(text: "Featured", tint: palette.accent)
                }
                Spacer(minLength: 8)
                if let published = release.publishedAt {
                    Text(published.relativeToNow)
                        .font(.caption)
                        .foregroundColor(palette.secondaryText)
                }
            }

            if let body = release.body, !body.isEmpty {
                // The summary is markdown like the release itself, and the list drew its asterisks.
                Text(body.firstProse.inlineMarkdown)
                    .font(.footnote)
                    .foregroundColor(palette.secondaryText)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
            }

            HStack(spacing: 12) {
                if !release.features.isEmpty {
                    Text(release.features.count == 1
                         ? "1 feature"
                         : "\(release.features.count) features")
                }
                if model.showsViews, let views = release.viewCount, views > 0 {
                    Stat(symbol: "eye", value: "\(views)", label: "Views")
                }
            }
            .font(.caption)
            .foregroundStyle(palette.secondaryText)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 4)
    }
}

/// One release on its own, which is what the changelog pushes to.
public struct ReleaseView: View {
    private let release: Release

    public init(release: Release) {
        self.release = release
    }

    public var body: some View {
        VoteFirstScreen { _ in
            ReleaseContent(release: release)
        }
    }
}

struct ReleaseContent: View {
    @Environment(\.palette) private var palette
    let release: Release

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        Text(release.name)
                            .font(.title2.weight(.semibold))
                            .foregroundStyle(palette.text)
                        if release.isFeatured { Chip(text: "Featured", tint: palette.accent) }
                    }
                    if let published = release.publishedAt {
                        Text(published.formatted(date: .abbreviated, time: .omitted))
                            .font(.subheadline)
                            .foregroundStyle(palette.secondaryText)
                    }
                }
                .padding(.vertical, 4)

                if let body = release.body, !body.isEmpty {
                    MarkdownText(source: body).font(.body)
                }
            }
            .boardRow(palette)

            if !release.features.isEmpty {
                Section("In this release") {
                    ForEach(release.features) { feature in
                        HStack(spacing: 8) {
                            if let kind = feature.changelogType {
                                Chip(text: kind.capitalized, tint: palette.accent)
                            }
                            Text(feature.heading)
                                .font(.subheadline)
                                .foregroundStyle(palette.text)
                            Spacer(minLength: 0)
                            if let votes = feature.voteCount {
                                Text("\(votes)")
                                    .font(.caption)
                                    .monospacedDigit()
                                    .foregroundStyle(palette.secondaryText)
                            }
                        }
                    }
                }
                .boardRow(palette)
            }
        }
        .boardListStyle()
        .boardSurface(palette)
        .softScrollEdge()
        .navigationTitle(release.name)
        .compactTitle()
    }
}

@MainActor
final class ReleasePager: ObservableObject {
    @Published private(set) var items: [Release] = []
    @Published private(set) var isLoading = false
    @Published private(set) var failure: VoteFirstError?
    @Published private(set) var hasMore = false

    private let client: VoteFirstClient
    private var page = 1
    private var run = 0
    private var task: Task<Void, Never>?

    init(client: VoteFirstClient) {
        self.client = client
    }

    // Tagged and cancelled like the feature pager, or a refresh landing mid flight appends page one to itself.
    func reload() {
        page = 1
        task?.cancel()
        run += 1
        let ticket = run
        task = Task { await fetch(ticket: ticket, replacing: true) }
    }

    func loadMoreIfNeeded(after release: Release) {
        guard hasMore, !isLoading, items.last?.id == release.id else { return }
        isLoading = true
        page += 1
        run += 1
        let ticket = run
        task = Task { await fetch(ticket: ticket, replacing: false) }
    }

    /// Puts away a message about a page that failed while releases were already on screen.
    func clearFailure() { failure = nil }

    /// Waits for the request in flight, so a pull to refresh ends on the releases rather than on the asking.
    func settle() async { await task?.value }

    private func fetch(ticket: Int, replacing: Bool) async {
        isLoading = true
        do {
            let result = try await client.changelog(page: page, perPage: 20)
            guard ticket == run else { return }
            // A release published between two page requests shifts the list, and two rows with one id is what SwiftUI will not draw.
            var seen = Set(items.map(\.id))
            items = replacing ? result.items : items + result.items.filter { seen.insert($0.id).inserted }
            hasMore = result.hasMore
            failure = nil
        } catch let error as VoteFirstError {
            guard ticket == run else { return }
            stepBack(replacing)
            failure = error
        } catch {
            guard ticket == run else { return }
            stepBack(replacing)
            failure = VoteFirstError.shown(error) ?? failure
        }
        if ticket == run { isLoading = false }
    }

    /// The page number is raised before the request, so a page that failed was skipped for ever rather than asked for again.
    private func stepBack(_ replacing: Bool) {
        if !replacing { page = max(page - 1, 1) }
    }
}
#endif
