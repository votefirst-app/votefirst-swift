#if canImport(SwiftUI)
import SwiftUI
import VoteFirstKit

/// A suggestion is held for the owner before anyone sees it, so this ends in a confirmation and never opens the feature.
public struct SubmitView: View {
    private let onSubmitted: (() -> Void)?

    public init() {
        self.onSubmitted = nil
    }

    init(onSubmitted: @escaping () -> Void) {
        self.onSubmitted = onSubmitted
    }

    public var body: some View {
        VoteFirstScreen { model in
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
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let submitted {
                    confirmation(submitted)
                } else if queued {
                    queuedConfirmation
                } else {
                    form
                }
            }
            .padding(18)
        }
        .background(palette.background.ignoresSafeArea())
    }

    @ViewBuilder
    private var form: some View {
        Text("Suggest a feature")
            .font(.title2.weight(.semibold))
            .foregroundColor(palette.text)

        if model.isBanned {
            Notice(symbol: "hand.raised", title: "You cannot write here",
                   detail: "This project has stopped you writing. You can still read and vote.")
        } else {
            VStack(alignment: .leading, spacing: 6) {
                Field(text: $heading, placeholder: "What should we build?")
                    .focused($headingFocused)
                Counter(count: heading.count, limit: headingLimit)
            }

            VStack(alignment: .leading, spacing: 6) {
                GrowingTextField(text: $detail, placeholder: "Why does it matter to you?", minHeight: 120)
                Counter(count: detail.count, limit: detailLimit)
            }

            if let failure {
                // readerDescription, not the server's own sentence, which names routes and headers under a form a customer is looking at.
                Text(failure.readerDescription)
                    .font(.footnote)
                    .foregroundColor(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Button(action: send) {
                if isSending {
                    ProgressView().frame(maxWidth: .infinity)
                } else {
                    Text("Send it")
                        .frame(maxWidth: .infinity)
                }
            }
            .buttonStyle(.borderedProminent)
            .tint(palette.accent)
            .disabled(!canSend)

            Text("An owner reads every suggestion before it appears on the board.")
                .font(.caption)
                .foregroundColor(palette.secondaryText)
        }

        Button("Cancel") { dismiss() }
            .buttonStyle(.plain)
            .foregroundColor(palette.secondaryText)
            .frame(maxWidth: .infinity)
            .padding(.top, 4)
    }

    /// The suggestion is in the outbox rather than on the board, which is not a failure and must not read as one.
    @ViewBuilder
    private var queuedConfirmation: some View {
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
        .padding(.top, 20)
    }

    private func confirmation(_ feature: Feature) -> some View {
        VStack(spacing: 14) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 40))
                .foregroundColor(palette.accent)
            Text("Thanks, it is with the team")
                .font(.title3.weight(.semibold))
                .foregroundColor(palette.text)
            Text("An owner reads it before it goes on the board, so it is not there yet.")
                .font(.subheadline)
                .foregroundColor(palette.secondaryText)
                .multilineTextAlignment(.center)

            Card {
                VStack(alignment: .leading, spacing: 6) {
                    Text(feature.heading)
                        .font(.headline)
                        .foregroundColor(palette.text)
                    if let description = feature.description, !description.isEmpty {
                        Text(description)
                            .font(.subheadline)
                            .foregroundColor(palette.secondaryText)
                    }
                }
            }

            Button("Done") { dismiss() }
                .buttonStyle(.borderedProminent)
                .tint(palette.accent)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 20)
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

struct Field: View {
    @Environment(\.palette) private var palette
    @Binding var text: String
    let placeholder: String

    var body: some View {
        TextField(placeholder, text: $text)
            .textFieldStyle(.plain)
            .foregroundColor(palette.text)
            .padding(.horizontal, 12)
            .padding(.vertical, 11)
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
