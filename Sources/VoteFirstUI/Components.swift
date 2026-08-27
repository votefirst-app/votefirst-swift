#if canImport(SwiftUI)
import SwiftUI
import VoteFirstKit

/// The owner's answer, pinned under the request; a refusal says so, in the colour the system uses for one.
struct ResponseNote: View {
    @Environment(\.palette) private var palette
    let text: String
    let isDenial: Bool
    var lineLimit: Int?

    var body: some View {
        let tint = isDenial ? Color.red : palette.accent
        VStack(alignment: .leading, spacing: 5) {
            Text(isDenial ? "Not going ahead" : "From the team")
                .font(.caption.weight(.semibold))
                .foregroundStyle(tint)
            Text(text)
                .font(.footnote)
                .foregroundStyle(palette.text)
                .lineSpacing(2)
                .lineLimit(lineLimit)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(tint.opacity(0.10), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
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
            .foregroundStyle(tint ?? palette.secondaryText)
            .background((tint ?? palette.secondaryText).opacity(0.14), in: Capsule())
    }
}

/// The stage on a list row, where a filled chip on every row is the loudest thing on the screen and says the least.
struct StageLabel: View {
    @Environment(\.palette) private var palette
    let column: ColumnRef
    var status: FeatureStatus?

    var body: some View {
        let tint = Color(hex: column.color) ?? StageTag.tint(status) ?? palette.accent
        HStack(spacing: 5) {
            Circle()
                .fill(tint)
                .frame(width: 7, height: 7)
            Text(column.name)
                .fontWeight(.medium)
                .foregroundStyle(tint)
                .lineLimit(1)
        }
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

    /// Most boards never set a column colour, so the chip falls back to what the stage means, in the system's own colours.
    static func tint(_ status: FeatureStatus?) -> Color? {
        switch status {
        case .some(.done): return .green
        case .some(.inProgress): return .blue
        case .some(.planned): return .purple
        case .some(.denied): return .red
        case .some(.archived): return .gray
        default: return nil
        }
    }
}

/// A number worth reading but not tapping: views, comments, the month something is due.
struct Stat: View {
    @Environment(\.palette) private var palette
    let symbol: String
    let value: String
    let label: String

    // A Label rather than this stack dropped its title and drew the icon alone once the row asked it for its ideal width.
    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: symbol)
            Text(value).monospacedDigit()
        }
        .foregroundStyle(palette.secondaryText)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(value)
    }
}

struct VoteButton: View {
    /// Wide enough for four digits at the text size a row uses, and the width every hairline beside one is measured from.
    nonisolated static let width: CGFloat = 48

    @Environment(\.palette) private var palette
    let count: Int?
    let hasVoted: Bool
    let isEnabled: Bool
    let action: () -> Void

    var body: some View {
        if isEnabled {
            Button(action: action) {
                stack
                    .foregroundStyle(hasVoted ? Color.white : palette.accent)
                    // Untinted until it is pressed, because clear glass is what the system puts over a list.
                    .glassBackground(shape: shape,
                                     tint: hasVoted ? palette.accent : nil,
                                     palette: palette)
            }
            .buttonStyle(.plain)
            .animation(.spring(response: 0.32, dampingFraction: 0.72), value: hasVoted)
            .tapFeedback(on: hasVoted)
            .accessibilityLabel(hasVoted ? "Remove your upvote" : "Upvote")
            .accessibilityValue(count.map { "\($0) votes" } ?? "")
        } else {
            // The same shape in the same place, in grey: a closed stage still has a number worth reading.
            stack
                .foregroundStyle(palette.secondaryText.opacity(0.7))
                .glassBackground(shape: shape,
                                 tint: palette.secondaryText.opacity(0.10),
                                 palette: palette,
                                 isInteractive: false)
                // A list row is a link behind this, and a vote nobody can cast must not open the feature instead.
                .contentShape(shape)
                .onTapGesture {}
                .accessibilityLabel(count.map { "\($0) votes, voting closed" } ?? "Voting closed")
        }
    }

    private var shape: Capsule { Capsule(style: .continuous) }

    private var stack: some View {
        VStack(spacing: 1) {
            Image(systemName: "chevron.up")
                .font(.system(size: 11, weight: .bold))
                .symbolBounce(on: hasVoted)
            if let count {
                Text(verbatim: "\(count)")
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                    .rollingNumber()
            }
        }
        .frame(minWidth: Self.width, minHeight: 48)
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
                .font(.system(size: 30))
                .foregroundStyle(palette.secondaryText)
            Text(title)
                .font(.headline)
                .foregroundStyle(palette.text)
                .multilineTextAlignment(.center)
            if let detail {
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(palette.secondaryText)
                    .multilineTextAlignment(.center)
            }
            if let retry {
                Button("Try again", action: retry)
                    .buttonStyle(.bordered)
                    .capsuleButton()
                    .tint(palette.accent)
                    .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 32)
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
            Image(systemName: "exclamationmark.circle.fill")
                .foregroundStyle(.orange)
            Text(failure.readerDescription)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            Button(action: dismiss) {
                Image(systemName: "xmark")
            }
            .buttonStyle(.plain)
            .foregroundStyle(palette.secondaryText)
        }
        .font(.footnote)
        .foregroundStyle(palette.text)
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
            if let voters = model.project?.voterCount, voters > 0 {
                Text(voters == 1 ? "1 person has voted here" : "\(voters) people have voted here")
                    .font(.caption)
                    .foregroundStyle(palette.secondaryText)
            }
            HStack(spacing: 14) {
                ForEach(links, id: \.title) { link in
                    Link(link.title, destination: link.url)
                }
                if !model.safety.isEmpty {
                    Button("Hidden") { showingHidden = true }
                        .buttonStyle(.plain)
                        .foregroundStyle(palette.accent)
                }
            }
            .font(.footnote)
            .tint(palette.accent)
            if showBranding {
                Text("Powered by VoteFirst")
                    .font(.caption)
                    .foregroundStyle(palette.secondaryText)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .sheet(isPresented: $showingHidden) {
            HiddenSheet()
                .environmentObject(model)
                .environment(\.palette, palette)
                .preferredColorScheme(model.pinnedScheme)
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

    /// A month and a year, which is as precise as a roadmap date is ever worth reading.
    var monthAndYear: String {
        formatted(.dateTime.month(.abbreviated).year())
    }
}
#endif
