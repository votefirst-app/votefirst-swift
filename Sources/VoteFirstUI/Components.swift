#if canImport(SwiftUI)
import SwiftUI
import VoteFirstKit

struct Card<Content: View>: View {
    @Environment(\.palette) private var palette
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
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

/// The owner's answer, pinned under the request and tinted from the project's accent; there is no declined variant, as on the hosted board.
struct ResponseNote: View {
    @Environment(\.palette) private var palette
    let text: String
    let isDenial: Bool
    var lineLimit: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(isDenial ? "Denial reason" : "Developer response")
                .font(.caption2.weight(.semibold))
                .foregroundColor(palette.accent)
            Text(text)
                .font(.caption)
                .lineSpacing(2)
                .foregroundColor(palette.text)
                .lineLimit(lineLimit)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: palette.cornerRadius, style: .continuous)
                .fill(palette.accent.opacity(0.10))
        )
        .overlay(
            RoundedRectangle(cornerRadius: palette.cornerRadius, style: .continuous)
                .strokeBorder(palette.accent.opacity(0.28), lineWidth: 1)
        )
    }
}

struct Chip: View {
    @Environment(\.palette) private var palette
    let text: String
    var tint: Color?

    var body: some View {
        Text(text)
            .font(.caption)
            .fontWeight(.medium)
            .lineLimit(1)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .foregroundColor(tint ?? palette.secondaryText)
            .background(
                Capsule().fill((tint ?? palette.secondaryText).opacity(0.12))
            )
    }
}

/// The stage reads as one more tag on the feature, sitting beside what the feature is about.
struct StageTag: View {
    @Environment(\.palette) private var palette
    let column: ColumnRef
    var status: FeatureStatus?

    var body: some View {
        Chip(text: column.name,
             tint: Color(hex: column.color) ?? Self.tint(status) ?? palette.accent)
    }

    /// Most boards never set a column colour, so the chip falls back to what the stage means.
    static func tint(_ status: FeatureStatus?) -> Color? {
        switch status {
        case .some(.done): return Color(red: 0.24, green: 0.70, blue: 0.44)
        case .some(.inProgress): return Color(red: 0.20, green: 0.55, blue: 0.95)
        case .some(.planned): return Color(red: 0.61, green: 0.45, blue: 0.93)
        case .some(.denied): return Color(red: 0.85, green: 0.33, blue: 0.31)
        default: return nil
        }
    }
}

/// A number worth reading but not tapping, drawn at the vote button's height so the two read as a pair.
struct CountPill: View {
    @Environment(\.palette) private var palette
    let symbol: String
    let count: Int
    let label: String

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .semibold))
            Text(verbatim: "\(count)")
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
        }
        .foregroundColor(palette.secondaryText)
        .padding(.horizontal, 14)
        .frame(height: 46)
        .background(
            RoundedRectangle(cornerRadius: palette.cornerRadius, style: .continuous)
                .fill(palette.card)
        )
        .overlay(
            RoundedRectangle(cornerRadius: palette.cornerRadius, style: .continuous)
                .strokeBorder(palette.border, lineWidth: 1)
        )
        .accessibilityLabel(label)
        .accessibilityValue("\(count)")
    }
}

struct VoteButton: View {
    @Environment(\.palette) private var palette
    let count: Int?
    let hasVoted: Bool
    let isEnabled: Bool
    let action: () -> Void

    var body: some View {
        if isEnabled {
            Button(action: action) {
                VStack(spacing: 1) {
                    Image(systemName: "chevron.up")
                        .font(.system(size: 11, weight: .bold))
                    if let count {
                        Text(verbatim: "\(count)")
                            .font(.subheadline.weight(.semibold))
                            .monospacedDigit()
                    }
                }
                .frame(minWidth: 46, minHeight: 46)
                .foregroundColor(hasVoted ? .white : palette.accent)
                .background(
                    RoundedRectangle(cornerRadius: palette.cornerRadius, style: .continuous)
                        .fill(hasVoted ? palette.accent : palette.accent.opacity(0.12))
                )
            }
            .buttonStyle(.plain)
            .animation(.easeOut(duration: 0.13), value: hasVoted)
            .accessibilityLabel(hasVoted ? "Remove your upvote" : "Upvote")
            .accessibilityValue(count.map { "\($0) votes" } ?? "")
        } else {
            settled
        }
    }

    /// A closed stage still has a number worth reading, and a button at forty percent reads as broken rather than closed.
    private var settled: some View {
        Text(verbatim: count.map { "\($0)" } ?? "")
            .font(.subheadline.weight(.semibold))
            .monospacedDigit()
            .foregroundColor(palette.secondaryText)
            .frame(minWidth: 46, minHeight: 46)
            .background(
                RoundedRectangle(cornerRadius: palette.cornerRadius, style: .continuous)
                    .fill(palette.border.opacity(0.35))
            )
            .accessibilityLabel(count.map { "\($0) votes, voting closed" } ?? "Voting closed")
    }
}

/// One place for every nothing here yet and that did not work, so the whole suite says it alike.
struct Notice: View {
    @Environment(\.palette) private var palette
    let symbol: String
    let title: String
    var detail: String?
    var retry: (() -> Void)?

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 26))
                .foregroundColor(palette.secondaryText)
            Text(title)
                .font(.headline)
                .foregroundColor(palette.text)
                .multilineTextAlignment(.center)
            if let detail {
                Text(detail)
                    .font(.subheadline)
                    .foregroundColor(palette.secondaryText)
                    .multilineTextAlignment(.center)
            }
            if let retry {
                Button("Try again", action: retry)
                    .buttonStyle(.bordered)
                    .tint(palette.accent)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(28)
    }
}

extension Notice {
    init(failure: VoteFirstError, retry: (() -> Void)? = nil) {
        let offline: Bool
        if case .network = failure { offline = true } else { offline = false }
        self.init(
            symbol: offline ? "wifi.slash" : "exclamationmark.triangle",
            title: offline ? "You are offline" : "That did not work",
            // readerDescription rather than errorDescription, which is the server's sentence and names a route, a header and another company's slug.
            detail: failure.readerDescription,
            retry: retry
        )
    }
}

/// One line above what is already on screen, because a refused write is no reason to take the board away.
struct ActionNotice: View {
    @Environment(\.palette) private var palette
    let failure: VoteFirstError
    let dismiss: () -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "exclamationmark.circle")
            Text(failure.readerDescription)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            Button(action: dismiss) {
                Image(systemName: "xmark")
            }
            .buttonStyle(.plain)
        }
        .font(.footnote)
        .foregroundColor(palette.text)
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.card)
        .cornerRadius(10)
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(palette.border, lineWidth: 1))
    }
}

struct Spinner: View {
    var body: some View {
        ProgressView()
            .frame(maxWidth: .infinity)
            .padding(.vertical, 20)
    }
}

/// The board writes its own footer when the customer has not paid it away, with the host's terms beside it.
struct AboutFooter: View {
    @EnvironmentObject private var model: BoardModel
    @Environment(\.palette) private var palette
    @State private var showingHidden = false
    let showBranding: Bool
    let config: Configuration

    var body: some View {
        let links = links
        VStack(spacing: 8) {
            HStack(spacing: 14) {
                ForEach(links, id: \.title) { link in
                    Link(link.title, destination: link.url)
                }
                if !model.safety.isEmpty {
                    Button("Hidden") { showingHidden = true }
                        .buttonStyle(.plain)
                        .foregroundColor(palette.accent)
                }
            }
            .font(.footnote)
            .tint(palette.accent)
            if showBranding {
                Text("Powered by VoteFirst")
                    .font(.caption)
                    .foregroundColor(palette.secondaryText)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 18)
        .sheet(isPresented: $showingHidden) {
            HiddenSheet()
                .environmentObject(model)
                .environment(\.palette, palette)
        }
    }

    private var links: [(title: String, url: URL)] {
        var found: [(String, URL)] = []
        if let terms = config.termsURL { found.append(("Terms", terms)) }
        if let privacy = config.privacyURL { found.append(("Privacy", privacy)) }
        if let email = config.supportEmail, let url = URL(string: "mailto:\(email)") {
            found.append(("Contact", url))
        }
        return found
    }
}

extension Date {
    /// Built once, on the main actor, which is the only place a view body reads it; a formatter per row is what the wire's date parsing already cost.
    @MainActor
    private static let relative: RelativeDateTimeFormatter = {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .abbreviated
        return formatter
    }()

    @MainActor
    var relativeToNow: String {
        Date.relative.localizedString(for: self, relativeTo: Date())
    }
}
#endif
