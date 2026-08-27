#if canImport(SwiftUI)
import SwiftUI
import VoteFirstKit

struct BoardContent: View {
    @EnvironmentObject private var model: BoardModel
    @Environment(\.palette) private var palette
    @StateObject private var pager: FeaturePager

    @State private var boardSlug: String?
    @State private var stage: FeatureStatus?
    @State private var column: Int?
    @State private var search = ""
    @State private var searchTask: Task<Void, Never>?
    @State private var isSuggesting = false

    init(client: VoteFirstClient, slug: String?) {
        _pager = StateObject(wrappedValue: FeaturePager(client: client))
        _boardSlug = State(initialValue: slug)
    }

    var body: some View {
        watching
            .searchable(text: $search, prompt: "Search")
            .toolbar {
                ToolbarItemGroup(placement: .primaryAction) {
                    menu
                    // Both halves: the roadmap's own switch and the capability the submit route enforces are written by two different settings pages.
                    if model.board?.allowsSuggestions == true {
                        Button { isSuggesting = true } label: { Image(systemName: "plus") }
                            .accessibilityLabel("Suggest a feature")
                    }
                }
            }
            .tint(palette.accent)
            .sheet(isPresented: $isSuggesting) {
                SubmitView { reload() }
                    .environmentObject(model)
                    .environment(\.palette, palette)
                    .preferredColorScheme(model.pinnedScheme)
            }
    }

    /// Everything that asks the server again, kept off the body so the type checker meets one chain at a time.
    private var watching: some View {
        feed
            .onChange(of: stage) { _ in reload() }
            .onChange(of: column) { _ in reload() }
            .onChange(of: boardSlug) { _ in
                stage = nil
                column = nil
                reload()
            }
            // A letter at a time is a request at a time, so the typing settles first.
            .onChange(of: search) { _ in
                searchTask?.cancel()
                searchTask = Task {
                    try? await Task.sleep(nanoseconds: 350_000_000)
                    guard !Task.isCancelled else { return }
                    reload()
                }
            }
            .onChange(of: model.preferences) { _ in
                if let stage, !model.preferences.shows(stage) { self.stage = nil } else { reload() }
            }
            .onChange(of: model.board?.slugList) { _ in reload() }
            .onAppear { if pager.items.isEmpty, model.board != nil { reload() } }
    }

    private var feed: some View {
        Feed(pager: pager, refresh: reload, showsStage: stage == nil && column == nil)
    }

    // MARK: - What is in view

    private var scope: FeatureQuery.Scope {
        boardSlug.map { FeatureQuery.Scope.board($0) } ?? .roadmap
    }

    private var onRoadmap: Bool { boardSlug == nil }

    /// Whichever slice of the board is open: the roadmap's stages, or the columns of a custom board.
    @ViewBuilder
    private var slice: some View {
        if onRoadmap {
            Picker("Stage", selection: $stage) {
                Text("All").tag(FeatureStatus?.none)
                ForEach(model.shownStages, id: \.status) { entry in
                    Text(entry.name).tag(FeatureStatus?.some(entry.status))
                }
            }
        } else if let entry = model.board?.boards.first(where: { $0.slug == boardSlug }), !entry.columns.isEmpty {
            Picker("Column", selection: $column) {
                Text("All").tag(Int?.none)
                ForEach(entry.columns) { item in
                    Text(item.name).tag(Int?.some(item.id))
                }
            }
        }
    }

    private var isFiltered: Bool {
        stage != nil || column != nil || !model.preferences.tags.isEmpty
    }

    private var menu: some View {
        Menu {
            Picker("Order", selection: $model.preferences.sort) {
                ForEach(BoardPreferences.sorts, id: \.self) { option in
                    Text(option.shortTitle).tag(option)
                }
            }

            slice

            if !model.customBoards.isEmpty {
                Picker("Board", selection: $boardSlug) {
                    Text(model.roadmap?.name ?? "Roadmap").tag(String?.none)
                    ForEach(model.customBoards) { entry in
                        Text(entry.name).tag(String?.some(entry.slug))
                    }
                }
            }

            if !model.tags.isEmpty {
                Menu("Tags") {
                    ForEach(model.tags) { tag in
                        Toggle(tag.name, isOn: Binding(
                            get: { model.preferences.tags.contains(tag.id) },
                            set: { model.preferences.pick(tag: tag.id, $0) }
                        ))
                    }
                }
            }

            if onRoadmap, !model.stages.isEmpty {
                Menu("Stages shown") {
                    ForEach(model.stages, id: \.status) { entry in
                        Toggle(entry.name, isOn: Binding(
                            get: { model.preferences.shows(entry.status) },
                            set: { model.preferences.show(entry.status, $0) }
                        ))
                        .disabled(model.isLastShown(entry.status))
                    }
                }
            }
        } label: {
            // The circled variant sits inside the circle the toolbar draws around it, which reads as two rings.
            Image(systemName: "line.3.horizontal.decrease")
                .overlay(alignment: .topTrailing) {
                    if isFiltered {
                        Circle().fill(palette.accent).frame(width: 6, height: 6).offset(x: 5, y: -4)
                    }
                }
        }
        .accessibilityLabel("What you see")
    }

    private func reload() {
        let statuses: [FeatureStatus]
        if onRoadmap {
            statuses = stage.map { [$0] } ?? model.shownStages.map(\.status)
        } else {
            statuses = []
        }
        pager.reload(FeatureQuery(
            sort: model.preferences.sort,
            scope: scope,
            column: onRoadmap ? nil : column,
            tagIDs: Array(model.preferences.tags),
            statuses: statuses,
            search: search.trimmingCharacters(in: .whitespacesAndNewlines)
        ))
    }
}

/// The list, the rows, the paging trigger and the three states a list can be in.
struct Feed: View {
    @EnvironmentObject private var model: BoardModel
    @Environment(\.palette) private var palette
    @ObservedObject var pager: FeaturePager
    /// Re-runs the query behind this list, rather than reloading the board document and leaving the features as they were.
    var refresh: () -> Void = {}
    /// A list filtered to one stage says that stage on every row, which is the filter read back to the reader.
    var showsStage = true

    private var visible: [Feature] {
        pager.items.filter { !model.isHidden($0) }
    }

    var body: some View {
        List {
            if let refusal = model.actionFailure {
                Section {
                    ActionNotice(failure: refusal) { model.clearFailure() }
                }
                .boardRow(palette)
            }

            if let failure = model.failure ?? pager.failure, pager.items.isEmpty {
                emptyState { Notice(failure: failure) { Task { await model.load() } } }
            } else if pager.isLoading, pager.items.isEmpty {
                emptyState { Spinner() }
            } else if pager.isEmpty {
                // Only invite a suggestion the project will accept; it read the same either way on a board with no plus.
                emptyState {
                    Notice(symbol: "tray", title: "Nothing here yet",
                           detail: model.board?.allowsSuggestions == true
                               ? "Be the first to suggest something."
                               : "Nothing has been published here yet.")
                }
            }

            if !visible.isEmpty {
                Section {
                    ForEach(visible) { feature in
                        FeatureRow(feature: feature, showsStage: showsStage)
                            // The last row the reader can see, not the last row the page
                            // holds: a tail the reader had hidden is never drawn, so its
                            // onAppear never fired and no further page ever loaded.
                            .onAppear {
                                if pager.isLastVisible(feature, hidden: { model.isHidden($0) }) { pager.loadMore() }
                            }
                    }
                    .cardRow(palette)
                }
            }

            if pager.isPaging || pager.failure != nil || model.pendingWrites > 0 {
                Section {
                    if pager.isPaging { Spinner() }
                    // A page that failed with rows already on screen showed nothing at all and told the reader nothing.
                    if let paging = pager.failure, !pager.items.isEmpty {
                        ActionNotice(failure: paging) { pager.clearFailure() }
                    }
                    if model.pendingWrites > 0 {
                        Text(model.pendingWrites == 1
                             ? "1 change waiting to send"
                             : "\(model.pendingWrites) changes waiting to send")
                            .font(.footnote)
                            .foregroundStyle(palette.secondaryText)
                    }
                }
                .boardRow(palette)
            }

            Section {
                AboutFooter(showBranding: model.project?.showBranding ?? false, config: VoteFirst.config)
                    .plainRow()
            }
        }
        .boardListStyle()
        .boardSurface(palette)
        .softScrollEdge()
        .refreshable {
            await refreshing {
                // Asked for first, so the rows and the board document are in the air together rather than one after the other.
                refresh()
                await model.load()
                // The control belongs to the whole page, so it stays until the rows it asked for are here.
                await pager.settle()
                await model.flushPending()
            }
        }
    }

    /// A whole screen's worth of nothing, which belongs on the page rather than in a card of its own.
    private func emptyState<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        Section {
            content().plainRow()
        }
    }
}

struct FeatureRow: View {
    @EnvironmentObject private var model: BoardModel
    @Environment(\.palette) private var palette
    let feature: Feature
    var showsStage = true

    var body: some View {
        // The link is drawn transparent behind the row, which is what puts the vote
        // button on the trailing edge rather than a disclosure arrow.
        ZStack {
            NavigationLink(destination: FeatureDetailView(feature: feature)) { EmptyView() }
                .opacity(0)

            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        if feature.isPinned {
                            Image(systemName: "pin.fill")
                                .font(.caption2)
                                .foregroundStyle(palette.secondaryText)
                        }
                        Text(feature.heading)
                            .font(.callout.weight(.semibold))
                            .foregroundStyle(palette.text)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                    }

                    if let description = feature.description, !description.isEmpty {
                        Text(description)
                            .font(.footnote)
                            .foregroundStyle(palette.secondaryText)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                    }

                    if let response = feature.developerResponse, !response.isEmpty {
                        ResponseNote(text: response, isDenial: feature.isDenial, lineLimit: 2)
                            .padding(.top, 4)
                            .padding(.bottom, 2)
                    }

                    MetaLine(feature: feature, showsStage: showsStage)
                }

                Spacer(minLength: 8)

                let state = model.state(of: feature)
                VoteButton(count: model.showsVotes ? state.count : nil, hasVoted: state.hasVoted,
                           isEnabled: model.canVote(on: feature)) {
                    Task { await model.toggleVote(on: feature) }
                }
                .buttonStyle(.borderless)
            }
        }
        .padding(.vertical, 4)
    }
}

/// The quiet line under a request: where it is, when it is due, what it is about and how much has been said.
struct MetaLine: View {
    @EnvironmentObject private var model: BoardModel
    @Environment(\.palette) private var palette
    let feature: Feature
    var showsStage = true

    var body: some View {
        HStack(spacing: 10) {
            if showsStage {
                // Fixed, because a stage shortened to Compl... is the one thing on this line nobody can guess.
                StageLabel(column: feature.column, status: feature.status).fixedSize()
            }
            if let due = feature.targetDate, feature.status != .done {
                Stat(symbol: "calendar", value: due.monthAndYear, label: "Due").fixedSize()
            }
            ForEach(feature.tags.prefix(1)) { tag in
                Text(tag.name).lineLimit(1)
            }
            if model.showsComments, let comments = feature.commentCount, comments > 0 {
                Stat(symbol: "bubble.left", value: "\(comments)", label: "Comments").fixedSize()
            }
            if model.showsViews, let views = feature.viewCount, views > 0 {
                Stat(symbol: "eye", value: "\(views)", label: "Views").fixedSize()
            }
            Spacer(minLength: 0)
        }
        .font(.caption)
        .foregroundStyle(palette.secondaryText)
        .lineLimit(1)
    }
}

extension Board {
    /// Enough of the board document to notice that a different one arrived.
    var slugList: String { boards.map(\.slug).joined(separator: ",") }
}
#endif
