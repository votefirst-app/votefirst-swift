#if canImport(SwiftUI)
import SwiftUI
import VoteFirstKit

@MainActor
final class CommentThread: ObservableObject {
    @Published private(set) var comments: [Comment] = []
    @Published private(set) var total = 0
    @Published private(set) var isLoading = false
    @Published private(set) var hasMore = false
    /// The thread itself could not be loaded, so there is nothing to draw.
    @Published private(set) var failure: VoteFirstError?
    /// One refused write, the comment, the like or the delete, said beside a thread that is still there and still correct.
    @Published private(set) var actionFailure: VoteFirstError?
    /// A comment that went into the outbox rather than out; it is waiting, not lost, and saying so stops a second Send.
    @Published private(set) var queued = false
    /// Comments written here since the screen opened, so the count beside the heading moves when the reader adds one.
    @Published private(set) var written = 0
    @Published var replyingTo: Comment?
    @Published var sort: CommentSort = .newest {
        didSet { if sort != oldValue { reload() } }
    }

    private let client: VoteFirstClient
    private let featureID: Int
    private var page = 1
    private var run = 0
    private var task: Task<Void, Never>?

    init(client: VoteFirstClient, featureID: Int) {
        self.client = client
        self.featureID = featureID
    }

    // Tagged and cancelled like the feature pager, or an older request appends page one to itself and duplicates ids.
    func reload() {
        page = 1
        queued = false
        task?.cancel()
        run += 1
        let ticket = run
        task = Task { await fetch(ticket: ticket, replacing: true) }
    }

    func loadMore() {
        guard hasMore, !isLoading else { return }
        isLoading = true
        page += 1
        run += 1
        let ticket = run
        task = Task { await fetch(ticket: ticket, replacing: false) }
    }

    func post(_ content: String) async -> Bool {
        let parent = replyingTo
        do {
            let posted = try await client.comment(featureID: featureID, content: content, parentID: parent?.id)
            insert(posted, under: parent)
            written += 1
            replyingTo = nil
            actionFailure = nil
            // Or "Waiting to send" stays under the composer for the life of this
            // thread, including after the queued one has gone out and a second has posted.
            queued = false
            return true
        } catch let error as VoteFirstError {
            // A write refused for want of a network is already in the outbox, and
            // telling somebody it failed makes them press Send again: two entries
            // under two idempotency keys, and the comment posts twice when the
            // network comes back. The composer clears and the thread says it is waiting.
            if case .network = error {
                replyingTo = nil
                actionFailure = nil
                queued = true
                return true
            }
            actionFailure = error
            return false
        } catch {
            actionFailure = VoteFirstError.shown(error) ?? actionFailure
            return false
        }
    }

    func toggleLike(_ comment: Comment) async {
        do {
            let result = try await client.likeComment(id: comment.id)
            replace(comment.id) {
                var updated = $0
                updated.hasLiked = result.hasLiked
                updated.likeCount = result.likeCount
                return updated
            }
        } catch let error as VoteFirstError {
            actionFailure = error
        } catch {
            actionFailure = VoteFirstError.shown(error) ?? actionFailure
        }
    }

    func delete(_ comment: Comment) async {
        // total is the server's count of top level comments, so a reply leaves it alone.
        let isReply = !comments.contains { $0.id == comment.id }
        do {
            _ = try await client.deleteComment(id: comment.id)
            remove(comment.id)
            if !isReply { total = max(0, total - 1) }
        } catch let error as VoteFirstError {
            actionFailure = error
        } catch {
            actionFailure = VoteFirstError.shown(error) ?? actionFailure
        }
    }

    func clearFailure() { failure = nil }
    func clearActionFailure() { actionFailure = nil }

    /// Waits for the request in flight, so a pull to refresh ends on the comments rather than on the asking.
    func settle() async { await task?.value }

    private func insert(_ comment: Comment, under parent: Comment?) {
        guard let parent else {
            comments.insert(comment, at: 0)
            total += 1
            return
        }
        replace(parent.id) {
            var updated = $0
            updated.replies.append(comment)
            return updated
        }
    }

    private func replace(_ id: Int, _ transform: (Comment) -> Comment) {
        comments = comments.map { top in
            if top.id == id { return transform(top) }
            guard top.replies.contains(where: { $0.id == id }) else { return top }
            var updated = top
            updated.replies = top.replies.map { $0.id == id ? transform($0) : $0 }
            return updated
        }
    }

    private func remove(_ id: Int) {
        comments = comments.filter { $0.id != id }.map {
            var updated = $0
            updated.replies = $0.replies.filter { $0.id != id }
            return updated
        }
    }

    private func fetch(ticket: Int, replacing: Bool) async {
        isLoading = true
        do {
            let result = try await client.comments(featureID: featureID, page: page, perPage: 20, sort: sort)
            guard ticket == run else { return }
            // Posting a comment puts it at the top and the server returns it first
            // too, so page two begins with what page one ended on. Two rows with
            // one id is what SwiftUI will not draw.
            var seen = Set(comments.map(\.id))
            comments = replacing ? result.items : comments + result.items.filter { seen.insert($0.id).inserted }
            total = result.meta.total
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

extension CommentSort {
    var title: String {
        switch self {
        case .newest: return "Newest"
        case .oldest: return "Oldest"
        case .top: return "Most liked"
        }
    }
}

struct CommentRow: View {
    @EnvironmentObject private var model: BoardModel
    @Environment(\.palette) private var palette
    @ObservedObject var thread: CommentThread
    let comment: Comment
    var isReply = false

    @State private var confirmingDelete = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text(comment.authorName)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(palette.text)
                    .lineLimit(1)
                // Owner or editor, which the server only sets for somebody who speaks for the project.
                if comment.authorRole != nil { Chip(text: "Dev team", tint: palette.accent) }
                if comment.isOwn { Chip(text: "You") }
                Text(comment.createdAt.relativeToNow)
                    .font(.caption)
                    .foregroundStyle(palette.secondaryText)
                Spacer(minLength: 0)
                menu
            }

            Text(comment.content)
                .font(.subheadline)
                .foregroundStyle(palette.text)
                .fixedSize(horizontal: false, vertical: true)
                .multilineTextAlignment(.leading)

            HStack(spacing: 18) {
                Button {
                    Task { await thread.toggleLike(comment) }
                } label: {
                    // A Label puts its own gap between the icon and the number, and at this size that gap reads as two controls.
                    HStack(spacing: 4) {
                        Image(systemName: comment.hasLiked ? "heart.fill" : "heart")
                        Text(verbatim: "\(comment.likeCount)").monospacedDigit()
                    }
                    .font(.caption)
                    .foregroundStyle(comment.hasLiked ? palette.accent : palette.secondaryText)
                }
                .buttonStyle(.plain)
                .disabled(model.board?.capabilities.canLike != true)
                .accessibilityLabel(comment.hasLiked ? "Remove your like" : "Like")

                if !isReply, model.board?.capabilities.canComment == true {
                    Button {
                        thread.replyingTo = comment
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "arrowshape.turn.up.left")
                            Text("Reply")
                        }
                        .font(.caption)
                        .foregroundStyle(palette.secondaryText)
                    }
                    .buttonStyle(.plain)
                }
            }

            ForEach(comment.replies.filter { !model.isHidden($0) }) { reply in
                CommentRow(thread: thread, comment: reply, isReply: true)
                    .padding(.leading, 14)
                    .overlay(alignment: .leading) {
                        Capsule().fill(palette.border).frame(width: 2)
                    }
            }
        }
        .padding(.vertical, 4)
        .confirmationDialog("Delete this comment?", isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                Task { await thread.delete(comment) }
            }
            Button("Keep it", role: .cancel) {}
        }
    }

    @ViewBuilder
    private var menu: some View {
        SafetyMenu(
            subject: .comment(comment.id, author: comment.authorName),
            extras: comment.isOwn
                ? [SafetyMenu.Extra(title: "Delete", isDestructive: true) { confirmingDelete = true }]
                : []
        )
    }
}

/// The bar along the bottom of a thread, which is where a comment is written from wherever the reader has scrolled to.
struct CommentComposer: View {
    @Environment(\.palette) private var palette
    @ObservedObject var thread: CommentThread
    /// Held by the screen, which is what lets a tap on the thread behind the bar put the bar down.
    @FocusState.Binding var isFocused: Bool

    @State private var text = ""
    @State private var isSending = false

    /// The height of the writing bar and of the circle inside it, which is what makes the two read as one control.
    private static let height: CGFloat = 46
    private static let circle: CGFloat = 36
    private let limit = 2000

    var body: some View {
        stack
            .padding(.horizontal, 12)
            .padding(.top, 6)
            .padding(.bottom, 6)
            // The thread runs on under the glass, and without this it reads straight through the field.
            .background(alignment: .bottom) { scrim }
            .animation(.spring(response: 0.3, dampingFraction: 0.85), value: thread.replyingTo?.id)
            // Tapping Reply thirty comments down has to bring the bar's field up with it, or the tap does nothing the reader can see.
            .onChange(of: thread.replyingTo?.id) { parent in
                if parent != nil { isFocused = true }
            }
    }

    private var scrim: some View {
        VStack(spacing: 0) {
            LinearGradient(colors: [palette.background.opacity(0), palette.background],
                           startPoint: .top, endPoint: .bottom)
                .frame(height: 28)
            palette.background
        }
        .padding(.top, -28)
        .ignoresSafeArea(edges: .bottom)
        .allowsHitTesting(false)
    }

    /// Glass pieces near one another belong in a container, which is what lets the quoted reply and the bar blend as they meet.
    @ViewBuilder
    private var stack: some View {
        if #available(iOS 26.0, macOS 26.0, *) {
            GlassEffectContainer(spacing: 8) { pieces }
        } else {
            pieces
        }
    }

    private var pieces: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let parent = thread.replyingTo { replyBanner(parent) }

            bar

            // Only near the limit, because a counter under an empty box counts to a number nobody is near.
            if text.count > limit - 200 {
                Counter(count: text.count, limit: limit)
                    .padding(.horizontal, 8)
            }
        }
    }

    /// The search field this phone draws everywhere else, with the way to send it at the trailing end.
    private var bar: some View {
        HStack(alignment: .bottom, spacing: 6) {
            ProseField(placeholder: thread.replyingTo == nil ? "Add a comment" : "Write a reply", text: $text)
                .focused($isFocused)
                .padding(.leading, 12)
                .frame(minHeight: Self.circle)

            Button(action: send) {
                if isSending {
                    ProgressView()
                        .controlSize(.small)
                        .frame(width: Self.circle, height: Self.circle)
                } else {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(canSend ? Color.white : palette.secondaryText)
                        .frame(width: Self.circle, height: Self.circle)
                        .background(canSend ? palette.accent : palette.secondaryText.opacity(0.16), in: Circle())
                }
            }
            .buttonStyle(.plain)
            .disabled(!canSend)
            .animation(.spring(response: 0.3, dampingFraction: 0.8), value: canSend)
            .accessibilityLabel("Send")
        }
        .padding(5)
        .frame(minHeight: Self.height)
        .composerField(palette)
    }

    /// What the reply answers, quoted the way the phone quotes it: a rule in the accent colour and the line being replied to.
    private func replyBanner(_ parent: Comment) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Text("Replying to \(parent.authorName)")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(palette.accent)
                Text(parent.content)
                    .font(.caption)
                    .foregroundStyle(palette.secondaryText)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            Button {
                thread.replyingTo = nil
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(palette.secondaryText)
                    .frame(width: 26, height: 26)
                    .background(palette.secondaryText.opacity(0.16), in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Stop replying")
        }
        .padding(.leading, 14)
        .padding(.trailing, 6)
        .padding(.vertical, 7)
        .glassBackground(shape: RoundedRectangle(cornerRadius: 20, style: .continuous),
                         tint: palette.accent.opacity(0.10), palette: palette, isInteractive: false)
        // A bare shape beside the text would have no height of its own and would stretch the whole bar.
        .overlay(alignment: .leading) {
            Capsule().fill(palette.accent).frame(width: 3).padding(.vertical, 7).padding(.leading, 5)
        }
        .transition(.opacity)
    }

    private var canSend: Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return !trimmed.isEmpty && trimmed.count <= limit && !isSending
    }

    private func send() {
        let content = text.trimmingCharacters(in: .whitespacesAndNewlines)
        isSending = true
        Task {
            if await thread.post(content) {
                text = ""
                isFocused = false
            }
            isSending = false
        }
    }
}

/// TextField only grows with a line count on iOS 16, so a TextEditor with its own placeholder is what iOS 15 leaves.
struct GrowingTextField: View {
    @Environment(\.palette) private var palette
    @Binding var text: String
    let placeholder: String
    var minHeight: CGFloat = 64

    var body: some View {
        ZStack(alignment: .topLeading) {
            if text.isEmpty {
                Text(placeholder)
                    .foregroundColor(palette.secondaryText)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 8)
                    .allowsHitTesting(false)
            }
            TextEditor(text: $text)
                .frame(minHeight: minHeight)
                .foregroundColor(palette.text)
                .modifier(TransparentEditorBackground())
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 2)
        .background(
            RoundedRectangle(cornerRadius: palette.cornerRadius, style: .continuous)
                .fill(palette.card)
        )
        .overlay(
            RoundedRectangle(cornerRadius: palette.cornerRadius, style: .continuous)
                .strokeBorder(palette.border, lineWidth: 1)
        )
    }
}

/// TextEditor paints its own background and the modifier that turns it off arrived in iOS 16, so below that the view is asked directly.
private struct TransparentEditorBackground: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 16.0, macOS 13.0, *) {
            content.scrollContentBackground(.hidden).background(Color.clear)
        } else {
            content.onAppear {
                #if canImport(UIKit)
                UITextView.appearance().backgroundColor = .clear
                #endif
            }
        }
    }
}
#endif
