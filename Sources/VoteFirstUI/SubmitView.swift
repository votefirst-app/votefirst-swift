#if canImport(SwiftUI)
import SwiftUI
import VoteFirstKit

/// A suggestion is held for the owner before anyone sees it, so this ends in a confirmation and never opens the feature.
public struct SubmitView: View {
    private let onSubmitted: (() -> Void)?
    private let navigates: Bool

    public init() {
        self.init(onSubmitted: nil, navigates: true)
    }

    init(onSubmitted: @escaping () -> Void) {
        self.init(onSubmitted: onSubmitted, navigates: true)
    }

    private init(onSubmitted: (() -> Void)?, navigates: Bool) {
        self.onSubmitted = onSubmitted
        self.navigates = navigates
    }

    /// The same form for a screen that already has navigation of its own.
    public var inline: SubmitView {
        SubmitView(onSubmitted: onSubmitted, navigates: false)
    }

    public var body: some View {
        Standalone(title: "Suggest a feature", navigates: navigates) { _ in
            SubmitContent(onSubmitted: onSubmitted)
        }
    }
}

struct SubmitContent: View {
    @EnvironmentObject private var model: BoardModel
    @Environment(\.palette) private var palette
    @Environment(\.dismiss) private var dismiss

    @State private var heading = ""
    @State private var detail = ""
    @State private var isSending = false
    @State private var failure: VoteFirstError?
    @State private var submitted: Feature?
    @State private var queued = false
    @FocusState private var headingFocused: Bool

    let onSubmitted: (() -> Void)?

    private let headingLimit = 254
    private let detailLimit = 2000

    var body: some View {
        Form {
            if let submitted {
                confirmation(submitted)
            } else if queued {
                queuedConfirmation
            } else {
                form
            }
        }
        .boardListStyle()
        .boardSurface(palette)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                if submitted == nil, !queued {
                    Button("Cancel") { dismiss() }
                }
            }
            ToolbarItem(placement: .confirmationAction) {
                if submitted != nil || queued {
                    Button("Done") { dismiss() }
                } else if isSending {
                    ProgressView()
                } else {
                    Button("Send") { send() }.disabled(!canSend)
                }
            }
        }
        .tint(palette.accent)
    }

    @ViewBuilder
    private var form: some View {
        if model.isBanned {
            Section {
                Notice(symbol: "hand.raised", title: "You cannot write here",
                       detail: "This project has stopped you writing. You can still read and vote.")
            }
            .plainRow()
        } else {
            Section {
                ProseField(placeholder: "What should we build?", text: $heading)
                    .focused($headingFocused)
            } header: {
                Text("The idea")
            } footer: {
                // An empty field counting to a limit nobody is near is one more number on a form.
                if !heading.isEmpty { Counter(count: heading.count, limit: headingLimit) }
            }
            .boardRow(palette)

            Section {
                ProseField(placeholder: "Why does it matter to you?", text: $detail, minLines: 5)
            } header: {
                Text("Why it matters")
            } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    if !detail.isEmpty { Counter(count: detail.count, limit: detailLimit) }
                    if let failure {
                        // readerDescription, not the server's own sentence, which names routes and headers under a form a customer is looking at.
                        Text(failure.readerDescription)
                            .foregroundStyle(.red)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Text("An owner reads every suggestion before it appears on the board.")
                }
            }
            .boardRow(palette)
        }
    }

    /// The suggestion is in the outbox rather than on the board, which is not a failure and must not read as one.
    @ViewBuilder
    private var queuedConfirmation: some View {
        Section {
        VStack(spacing: 14) {
            Image(systemName: "clock.arrow.circlepath")
                .font(.system(size: 40))
                .foregroundColor(palette.accent)
            Text("Saved, and waiting to send")
                .font(.title3.weight(.semibold))
                .foregroundColor(palette.text)
            Text("There is no connection right now. It goes out on its own as soon as there is one.")
                .font(.subheadline)
                .foregroundColor(palette.secondaryText)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 20)
        }
        .plainRow()
    }

    private func confirmation(_ feature: Feature) -> some View {
        Section {
            VStack(spacing: 14) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 44))
                    .foregroundStyle(palette.accent)
                Text("Thanks, it is with the team")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(palette.text)
                Text("An owner reads it before it goes on the board, so it is not there yet.")
                    .font(.subheadline)
                    .foregroundStyle(palette.secondaryText)
                    .multilineTextAlignment(.center)
                Text(feature.heading)
                    .font(.headline)
                    .foregroundStyle(palette.text)
                    .multilineTextAlignment(.center)
                    .padding(.top, 4)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 20)
        }
        .plainRow()
    }

    /// The server requires both, so the button knows it too rather than spending a round trip to say so.
    private var canSend: Bool {
        let title = heading.trimmingCharacters(in: .whitespacesAndNewlines)
        let why = detail.trimmingCharacters(in: .whitespacesAndNewlines)
        return !title.isEmpty && !why.isEmpty
            && title.count <= headingLimit && why.count <= detailLimit && !isSending
    }

    private func send() {
        isSending = true
        failure = nil
        Task {
            do {
                submitted = try await model.client.suggest(
                    heading: heading.trimmingCharacters(in: .whitespacesAndNewlines),
                    description: detail.trimmingCharacters(in: .whitespacesAndNewlines)
                )
                onSubmitted?()
            } catch let error as VoteFirstError {
                // Already in the outbox: saying it failed leaves the sheet open with
                // the words still in it, and a second Send files the suggestion twice.
                if case .network = error {
                    queued = true
                    onSubmitted?()
                } else {
                    failure = error
                }
            } catch {
                failure = VoteFirstError.shown(error) ?? failure
            }
            isSending = false
        }
    }
}

struct Counter: View {
    @Environment(\.palette) private var palette
    let count: Int
    let limit: Int

    var body: some View {
        Text(verbatim: "\(count)/\(limit)")
            .font(.caption)
            .monospacedDigit()
            .foregroundColor(count > limit ? .red : palette.secondaryText)
            .frame(maxWidth: .infinity, alignment: .trailing)
    }
}
#endif
