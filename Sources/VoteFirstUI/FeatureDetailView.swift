#if canImport(SwiftUI)
import SwiftUI
import VoteFirstKit

/// One feature, everything said about it, and the way to say something back.
public struct FeatureDetailView: View {
    private let id: Int
    private let known: Feature?

    public init(id: Int) {
        self.id = id
        self.known = nil
    }

    init(feature: Feature) {
        self.id = feature.id
        self.known = feature
    }

    public var body: some View {
        VoteFirstScreen { model in
            FeatureDetailContent(client: model.client, id: id, known: known)
        }
    }
}

struct FeatureDetailContent: View {
    @EnvironmentObject private var model: BoardModel
    @Environment(\.palette) private var palette
    @StateObject private var thread: CommentThread

    @State private var feature: Feature?
    @State private var failure: VoteFirstError?
    /// A refresh that failed while a feature is already on screen.
    @State private var refreshFailure: VoteFirstError?
    @FocusState private var writing: Bool

    private let client: VoteFirstClient
    private let id: Int

    init(client: VoteFirstClient, id: Int, known: Feature?) {
        self.client = client
        self.id = id
        _thread = StateObject(wrappedValue: CommentThread(client: client, featureID: id))
        _feature = State(initialValue: known)
    }

    var body: some View {
        list
            .boardListStyle()
            .boardSurface(palette)
            // Tapping the thread puts the bar down, the way tapping away from a field does everywhere else.
            .overlay { if writing || thread.replyingTo != nil { standDown } }
            .softScrollEdge()
            .dismissKeyboardOnScroll()
            .tint(palette.accent)
            // Wherever the reader has scrolled to, the way to say something is under their thumb.
            .safeAreaInset(edge: .bottom, spacing: 0) { composer }
            // The heading is the first thing on the page in full, so the bar repeating it is one title too many.
            .navigationTitle("")
            .compactTitle()
            .toolbar {
                ToolbarItem(placement: .primaryAction) { SafetyMenu(subject: .feature(id)) }
            }
            .task {
                await load()
                thread.reload()
            }
            .refreshable {
                await refreshing {
                    // Asked for first, so the feature and its thread are in the air together rather than one after the other.
                    thread.reload()
                    await load()
                    await thread.settle()
                }
            }
    }

    @ViewBuilder
    private var composer: some View {
        if feature != nil, model.showsComments, model.board?.allowsComments == true, !model.isBanned {
            CommentComposer(thread: thread, isFocused: $writing)
        }
    }

    /// The whole thread, taking the tap that ends the writing rather than the tap that opens a row.
    private var standDown: some View {
        Color.clear
            .contentShape(Rectangle())
            .onTapGesture {
                writing = false
                thread.replyingTo = nil
            }
    }

    private var list: some View {
        List {
            if let refusal = model.actionFailure {
                Section { ActionNotice(failure: refusal) { model.clearFailure() } }.boardRow(palette)
            }
            if let stale = refreshFailure, feature != nil {
                Section { ActionNotice(failure: stale) { refreshFailure = nil } }.boardRow(palette)
            }

            if let feature {
                headline(feature)
                facts(feature)
                comments(feature)
            } else if let failure {
                Section { Notice(failure: failure) { Task { await load() } } }.plainRow()
            } else {
                Section { Spinner() }.plainRow()
            }
        }
    }

    // MARK: - What the feature is

    @ViewBuilder
    private func headline(_ feature: Feature) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 10) {
                // The vote button sits where it sits in the list, so the same control is in the same place on both screens.
                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(feature.heading)
                            .font(.title2.weight(.semibold))
                            .foregroundStyle(palette.text)
                            .fixedSize(horizontal: false, vertical: true)

                        HStack(spacing: 6) {
                            StageTag(column: feature.column, status: feature.status)
                            ForEach(feature.tags) { tag in Chip(text: tag.name) }
                        }
                    }

                    Spacer(minLength: 8)

                    let state = model.state(of: feature)
                    VoteButton(count: model.showsVotes ? state.count : nil, hasVoted: state.hasVoted,
                               isEnabled: model.canVote(on: feature)) {
                        Task { await model.toggleVote(on: feature) }
                    }
                    .buttonStyle(.borderless)
                }

                // Numbers to read, on their own line, rather than crowded against the one number that is a button.
                HStack(spacing: 14) {
                    if model.showsComments {
                        // The board's own count, replies included, so the list and this screen say the same number.
                        Stat(symbol: "bubble.left", value: "\((feature.commentCount ?? thread.total) + thread.written)",
                             label: "Comments")
                    }
                    if model.showsViews, let views = feature.viewCount {
                        Stat(symbol: "eye", value: "\(views)", label: "Views")
                    }
                    if model.showsVotes, model.scoreIsWeighted, let score = feature.score {
                        Stat(symbol: "chart.bar", value: "\(score)", label: "Demand")
                    }
                }
                .font(.footnote)

                if !model.canVote(on: feature), model.board?.display.allowVoting == true {
                    Text("This stage does not take votes.")
                        .font(.caption)
                        .foregroundStyle(palette.secondaryText)
                }

                // All of it in one row: a list gives every row of its own padding, and split up this read as four panels.
                if let description = feature.description, !description.isEmpty {
                    Text(description)
                        .font(.callout)
                        .lineSpacing(3)
                        .foregroundStyle(palette.text)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 2)
                }

                if let response = feature.developerResponse, !response.isEmpty {
                    ResponseNote(text: response, isDenial: feature.isDenial)
                        .padding(.top, 6)
                        .padding(.bottom, 2)
                }

                if model.showsProgress, let progress = feature.progress, progress > 0, feature.status != .done {
                    VStack(alignment: .leading, spacing: 6) {
                        ProgressView(value: Double(progress), total: 100)
                            .tint(palette.accent)
                        Text("\(progress)% done")
                            .font(.caption)
                            .foregroundStyle(palette.secondaryText)
                    }
                    .padding(.top, 4)
                }
            }
            .padding(.vertical, 6)
        }
        .joinedRows()
        .boardRow(palette)
    }

    /// The dates, the release and the feature this one was folded into: everything the board publishes and nothing was showing.
    @ViewBuilder
    private func facts(_ feature: Feature) -> some View {
        let rows = factRows(feature)
        if !rows.isEmpty || feature.linkedFeature != nil {
            Section("Details") {
                ForEach(rows, id: \.label) { row in
                    HStack {
                        Text(row.label).foregroundStyle(palette.secondaryText)
                        Spacer(minLength: 12)
                        Text(row.value).foregroundStyle(palette.text).multilineTextAlignment(.trailing)
                    }
                    .font(.subheadline)
                }

                if let linked = feature.linkedFeature {
                    NavigationLink(destination: FeatureDetailView(id: linked.id)) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Folded into").font(.caption).foregroundStyle(palette.secondaryText)
                            Text(linked.heading).font(.subheadline).foregroundStyle(palette.text)
                        }
                    }
                }
            }
            .boardRow(palette)
        }
    }

    private func factRows(_ feature: Feature) -> [(label: String, value: String)] {
        var rows: [(String, String)] = []
        if let start = feature.startDate { rows.append(("Started", start.monthAndYear)) }
        if let due = feature.targetDate { rows.append((feature.status == .done ? "Was due" : "Due", due.monthAndYear)) }
        if let release = feature.release { rows.append(("Released in", release.name)) }
        if let kind = feature.changelogType, !kind.isEmpty { rows.append(("Kind", kind.capitalized)) }
        rows.append(("Asked for", feature.createdAt.monthAndYear))
        return rows
    }

    // MARK: - What people said about it

    @ViewBuilder
    private func comments(_ feature: Feature) -> some View {
        if model.showsComments {
            Section {
                if model.board?.allowsComments == true, model.isBanned {
                    Text("This project has stopped you writing here. You can still read and vote.")
                        .font(.caption)
                        .foregroundStyle(palette.secondaryText)
                }

                // The thread could not be loaded: a panel with a button that retries the read.
                if let failure = thread.failure {
                    Notice(failure: failure) { thread.reload() }
                }
                // A write was refused, said beside the thread and put away rather than retried, which could file a comment twice.
                if let refusal = thread.actionFailure {
                    ActionNotice(failure: refusal) { thread.clearActionFailure() }
                }
                // Not a failure: it is in the outbox and goes out with the network.
                if thread.queued {
                    Text("Waiting to send")
                        .font(.footnote)
                        .foregroundStyle(palette.secondaryText)
                }

                ForEach(thread.comments.filter { !model.isHidden($0) }) { comment in
                    CommentRow(thread: thread, comment: comment)
                }

                if thread.isLoading {
                    Spinner()
                } else if thread.hasMore {
                    Button("Show more comments") { thread.loadMore() }
                        .font(.subheadline)
                        .tint(palette.accent)
                } else if thread.comments.isEmpty {
                    Text("No comments yet.")
                        .font(.subheadline)
                        .foregroundStyle(palette.secondaryText)
                }
            } header: {
                HStack {
                    Text("Comments")
                    Spacer()
                    if thread.total > 1 { sortMenu }
                }
            }
            .boardRow(palette)
        }
    }

    private var sortMenu: some View {
        Menu {
            Picker("Order", selection: $thread.sort) {
                ForEach(CommentSort.allCases, id: \.self) { option in
                    Text(option.title).tag(option)
                }
            }
        } label: {
            HStack(spacing: 3) {
                Text(thread.sort.title)
                Image(systemName: "chevron.up.chevron.down").font(.caption2)
            }
            .font(.caption)
            .foregroundStyle(palette.accent)
        }
        .accessibilityLabel("Order the comments")
    }

    private func load() async {
        do {
            feature = try await client.feature(id: id)
            failure = nil
            refreshFailure = nil
        } catch let error as VoteFirstError {
            // A refresh that fails on a feature opened from the list used to be shown nowhere, leaving a stale card.
            if feature == nil { failure = error } else { refreshFailure = error }
        } catch is CancellationError {
            // SwiftUI cancels a view's task when the screen goes away or a pull to
            // refresh is dragged off, and this catch-all turned that into
            // .network(error.localizedDescription), which readerDescription prints
            // verbatim: "The operation couldn't be completed. (Swift.CancellationError
            // error 1.)", in a panel, to a customer's customer.
            return
        } catch {
            // Both sides, like the VoteFirstError branch above. With no feature and
            // no failure set, the screen holds its spinner for ever with nothing
            // for the reader to press.
            if feature == nil {
                failure = VoteFirstError.shown(error) ?? failure
            } else {
                refreshFailure = VoteFirstError.shown(error) ?? refreshFailure
            }
        }
    }
}
#endif
