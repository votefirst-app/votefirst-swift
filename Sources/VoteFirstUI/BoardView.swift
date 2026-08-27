#if canImport(SwiftUI)
import SwiftUI
import VoteFirstKit

struct BoardContent: View {
    @EnvironmentObject private var model: BoardModel
    @Environment(\.palette) private var palette
    @StateObject private var pager: FeaturePager

    @State private var stage: FeatureStatus?
    @State private var isSuggesting = false
    @State private var isConfiguring = false

    private let scope: FeatureQuery.Scope

    init(client: VoteFirstClient, slug: String?) {
        _pager = StateObject(wrappedValue: FeaturePager(client: client))
        scope = slug.map { FeatureQuery.Scope.board($0) } ?? .roadmap
    }

    var body: some View {
        VStack(spacing: 0) {
            ControlBar(
                stage: $stage,
                showsStages: showsStages,
                settings: { isConfiguring = true },
                add: { isSuggesting = true }
            )
            .padding(.horizontal, 16)
            .padding(.vertical, 10)

            Feed(pager: pager, refresh: reload)
        }
        .background(palette.background.ignoresSafeArea())
        .onChange(of: stage) { _ in reload() }
        .onChange(of: model.preferences) { _ in
            if let stage, !model.preferences.shows(stage) { self.stage = nil } else { reload() }
        }
        .onChange(of: model.board?.slugList) { _ in reload() }
        .onAppear { if pager.items.isEmpty, model.board != nil { reload() } }
        .sheet(isPresented: $isSuggesting) {
            SubmitView { reload() }
                .environmentObject(model)
                .environment(\.palette, palette)
        }
        .sheet(isPresented: $isConfiguring) {
            BoardSettingsSheet()
                .environmentObject(model)
                .environment(\.palette, palette)
        }
    }

    /// A custom board has columns of its own, so sending the roadmap's stages filtered it by the underlying feature type.
    private var showsStages: Bool {
        if case .board = scope { return false }
        return true
    }

    private func reload() {
        pager.reload(FeatureQuery(
            sort: model.preferences.sort,
            scope: scope,
            statuses: showsStages ? (stage.map { [$0] } ?? model.shownStages.map(\.status)) : []
        ))
    }
}

/// The whole of the board's chrome: which stage is in view and the two things a reader can do about it.
struct ControlBar: View {
    @EnvironmentObject private var model: BoardModel
    @Environment(\.palette) private var palette
    @Binding var stage: FeatureStatus?
    /// A custom board draws none, because the chips it would draw are the roadmap's.
    var showsStages = true
    let settings: () -> Void
    let add: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    if showsStages {
                        Button { stage = nil } label: {
                            StageChip(title: "All", isOn: stage == nil)
                        }
                        .buttonStyle(.plain)

                        ForEach(model.shownStages, id: \.status) { entry in
                            Button { stage = entry.status } label: {
                                StageChip(title: entry.name, isOn: stage == entry.status)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(.horizontal, 1)
            }
            .mask(
                LinearGradient(
                    stops: [.init(color: .black, location: 0.9), .init(color: .clear, location: 1)],
                    startPoint: .leading, endPoint: .trailing
                )
            )

            IconButton(symbol: "slider.horizontal.3", label: "What you see", action: settings)

            // Both halves: the roadmap's own switch and the capability the submit route enforces are written by two different settings pages.
            if model.board?.allowsSuggestions == true {
                IconButton(symbol: "plus", label: "Suggest a feature", action: add)
            }
        }
    }
}

struct IconButton: View {
    @Environment(\.palette) private var palette
    let symbol: String
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(palette.accent)
                .frame(width: 34, height: 32)
                .background(Capsule().fill(palette.accent.opacity(0.12)))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// The scroll, the rows, the paging trigger and the three states a list can be in.
struct Feed: View {
    @EnvironmentObject private var model: BoardModel
    @Environment(\.palette) private var palette
    @ObservedObject var pager: FeaturePager
    /// Re-runs the query behind this list, rather than reloading the board document and leaving the features as they were.
    var refresh: () -> Void = {}

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 8) {
                if let refusal = model.actionFailure {
                    ActionNotice(failure: refusal) { model.clearFailure() }
                }
                if let failure = model.failure ?? pager.failure, pager.items.isEmpty {
                    Notice(failure: failure) { Task { await model.load() } }
                } else if pager.isEmpty {
                    // Only invite a suggestion the project will accept; it read the same either way on a board with no plus.
                    Notice(symbol: "tray", title: "Nothing here yet",
                           detail: model.board?.allowsSuggestions == true
                               ? "Be the first to suggest something."
                               : "Nothing has been published here yet.")
                }

                ForEach(pager.items.filter { !model.isHidden($0) }) { feature in
                    NavigationLink(destination: FeatureDetailView(feature: feature)) {
                        FeatureRow(feature: feature)
                    }
                    .buttonStyle(.plain)
                    // The last row the reader can see, not the last row the page
                    // holds: a tail the reader had hidden is never drawn, so its
                    // onAppear never fired and no further page ever loaded.
                    .onAppear {
                        if pager.isLastVisible(feature, hidden: { model.isHidden($0) }) { pager.loadMore() }
                    }
                }

                if pager.isLoading { Spinner() }

                // A page that failed with rows already on screen showed nothing at all and told the reader nothing.
                if let paging = pager.failure, !pager.items.isEmpty {
                    ActionNotice(failure: paging) { pager.clearFailure() }
                }

                if model.pendingWrites > 0 {
                    Text(model.pendingWrites == 1
                         ? "1 change waiting to send"
                         : "\(model.pendingWrites) changes waiting to send")
                        .font(.footnote)
                        .foregroundColor(palette.secondaryText)
                }

                AboutFooter(showBranding: model.project?.showBranding ?? false, config: VoteFirst.config)
            }
            .padding(.horizontal, 16)
        }
        .refreshable {
            await model.load()
            refresh()
            await model.flushPending()
        }
    }
}

struct FeatureRow: View {
    @EnvironmentObject private var model: BoardModel
    @Environment(\.palette) private var palette
    let feature: Feature

    var body: some View {
        Card {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(feature.heading)
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(palette.text)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)

                    if let description = feature.description, !description.isEmpty {
                        Text(description)
                            .font(.caption)
                            .foregroundColor(palette.secondaryText)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                    }

                    if let response = feature.developerResponse, !response.isEmpty {
                        ResponseNote(text: response,
                                     isDenial: feature.status == .denied,
                                     lineLimit: 3)
                            .padding(.vertical, 6)
                    }

                    HStack(spacing: 6) {
                        StageTag(column: feature.column, status: feature.status)
                        ForEach(feature.tags.prefix(2)) { tag in
                            Chip(text: tag.name)
                        }
                        if let comments = feature.commentCount, comments > 0 {
                            Label { Text(verbatim: "\(comments)") } icon: { Image(systemName: "bubble.left") }
                                .font(.caption)
                                .foregroundColor(palette.secondaryText)
                                .padding(.leading, 2)
                        }
                    }
                    .padding(.top, 2)
                }

                Spacer(minLength: 0)

                let state = model.state(of: feature)
                VoteButton(count: state.count, hasVoted: state.hasVoted,
                           isEnabled: model.canVote(on: feature)) {
                    Task { await model.toggleVote(on: feature) }
                }
            }
        }
    }
}

extension Board {
    /// Enough of the board document to notice that a different one arrived.
    var slugList: String { boards.map(\.slug).joined(separator: ",") }
}
#endif
