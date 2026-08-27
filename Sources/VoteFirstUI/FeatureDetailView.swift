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

    private let client: VoteFirstClient
    private let id: Int

    init(client: VoteFirstClient, id: Int, known: Feature?) {
        self.client = client
        self.id = id
        _thread = StateObject(wrappedValue: CommentThread(client: client, featureID: id))
        _feature = State(initialValue: known)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                if let refusal = model.actionFailure {
                    ActionNotice(failure: refusal) { model.clearFailure() }
                }
                if let stale = refreshFailure, feature != nil {
                    ActionNotice(failure: stale) { refreshFailure = nil }
                }
                if let feature {
                    header(feature)
                    comments(feature)
                } else if let failure {
                    Notice(failure: failure) { Task { await load() } }
                } else {
                    Spinner()
                }
            }
            .padding(16)
        }
        .background(palette.background.ignoresSafeArea())
        .task {
            await load()
            thread.reload()
        }
        .refreshable {
            await load()
            thread.reload()
        }
    }

    @ViewBuilder
    private func header(_ feature: Feature) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 8) {
                Text(feature.heading)
                    .font(.title2.weight(.semibold))
                    .foregroundColor(palette.text)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                SafetyMenu(subject: .feature(feature.id))
                    .padding(.top, 4)
            }

            HStack(spacing: 6) {
                StageTag(column: feature.column, status: feature.status)
                ForEach(feature.tags) { tag in
                    Chip(text: tag.name)
                }
            }
            .padding(.top, 12)

            HStack(spacing: 10) {
                let state = model.state(of: feature)
                VoteButton(count: state.count, hasVoted: state.hasVoted,
                           isEnabled: model.canVote(on: feature)) {
                    Task { await model.toggleVote(on: feature) }
                }
                if model.board?.display.showComments == true {
                    CountPill(symbol: "bubble.left", count: thread.total, label: "Comments")
                }
            }
            .padding(.top, 18)

            if !model.canVote(on: feature), model.board?.display.allowVoting == true {
                Text("This stage does not take votes.")
                    .font(.caption)
                    .foregroundColor(palette.secondaryText)
                    .padding(.top, 10)
            }

            if let description = feature.description, !description.isEmpty {
                Text(description)
                    .font(.callout)
                    .lineSpacing(3)
                    .foregroundColor(palette.text)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 20)
            }

            if let response = feature.developerResponse, !response.isEmpty {
                ResponseNote(text: response, isDenial: feature.status == .denied)
                    .padding(.top, 18)
            }

            if let progress = feature.progress, progress > 0 {
                ProgressView(value: Double(progress), total: 100)
                    .tint(palette.accent)
                    .padding(.top, 18)
            }

            HStack(spacing: 14) {
                if let release = feature.release {
                    Label(release.name, systemImage: "shippingbox")
                }
                Text(feature.createdAt.relativeToNow)
            }
            .font(.caption)
            .foregroundColor(palette.secondaryText)
            .padding(.top, 16)
        }
    }

    @ViewBuilder
    private func comments(_ feature: Feature) -> some View {
        if model.board?.display.showComments == true {
            VStack(alignment: .leading, spacing: 12) {
                Divider()
                    .overlay(palette.border)
                    .padding(.bottom, 4)

                Text("Comments")
                    .font(.headline)
                    .foregroundColor(palette.text)

                if model.board?.capabilities.canComment == true {
                    if model.isBanned {
                        Text("This project has stopped you writing here. You can still read and vote.")
                            .font(.caption)
                            .foregroundColor(palette.secondaryText)
                    } else {
                        CommentComposer(thread: thread)
                    }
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
                        .foregroundColor(palette.secondaryText)
                }

                ForEach(thread.comments.filter { !model.isHidden($0) }) { comment in
                    Card {
                        CommentRow(thread: thread, comment: comment)
                    }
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
                        .foregroundColor(palette.secondaryText)
                }
            }
        }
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
