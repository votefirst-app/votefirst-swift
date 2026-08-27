#if canImport(SwiftUI)
import SwiftUI
import VoteFirstKit

/// What the owner wants this reader told, asked for once when the screen appears and once each time the app comes forward.
@MainActor
final class MessagesModel: ObservableObject {
    @Published private(set) var messages: [Message] = []
    @Published private(set) var theme: BoardTheme?
    private var polling = false

    /// Anything that is not an alert is drawn as a banner, so a presentation added later interrupts nobody.
    var banners: [Message] { messages.filter { $0.presentation != .alert } }
    var alert: Message? { messages.first { $0.presentation == .alert } }

    func poll() async {
        guard let client = VoteFirst.client, !polling else { return }
        polling = true
        defer { polling = false }
        if theme == nil { theme = try? await client.board().theme }
        guard let page = try? await client.messages() else { return }
        messages = page.items
    }

    func dismiss(_ message: Message) async {
        messages.removeAll { $0.id == message.id }
        // A refused dismissal is not worth a panel over somebody's own screen, and offline it is queued and goes out later.
        _ = try? await VoteFirst.client?.dismiss(messageID: message.id)
    }
}

/// The three tones, as colour rather than as a name, because the server sends no colours and the client decides what each one looks like.
extension Message {
    var tint: Color {
        switch kind {
        case .warning: return Color(red: 0.85, green: 0.58, blue: 0.14)
        case .critical: return Color(red: 0.85, green: 0.33, blue: 0.31)
        default: return Color.accentColor
        }
    }
}

struct MessageBody: View {
    @Environment(\.palette) private var palette
    let message: Message
    let centred: Bool

    var body: some View {
        VStack(alignment: centred ? .center : .leading, spacing: 6) {
            Text(message.title)
                .font(.subheadline.weight(.semibold))
                .foregroundColor(palette.text)
            Text(message.body)
                .font(.footnote)
                .lineSpacing(2)
                .foregroundColor(palette.secondaryText)
            if let action = message.action {
                Link(action.label, destination: action.url)
                    .font(.footnote.weight(.medium))
                    .tint(palette.accent)
                    .padding(.top, 2)
            }
        }
        .multilineTextAlignment(centred ? .center : .leading)
        .frame(maxWidth: .infinity, alignment: centred ? .center : .leading)
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// A banner sits at the top of the screen and can be ignored.
struct MessageBanner: View {
    @Environment(\.palette) private var palette
    let message: Message
    let dismiss: () -> Void

    var body: some View {
        let tint = message.kind == .info ? palette.accent : message.tint
        HStack(alignment: .top, spacing: 10) {
            MessageBody(message: message, centred: false)
            if message.isDismissible {
                Button(action: dismiss) {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(palette.secondaryText)
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Dismiss")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: palette.cornerRadius, style: .continuous)
                .fill(tint.opacity(0.12))
        )
        .overlay(
            RoundedRectangle(cornerRadius: palette.cornerRadius, style: .continuous)
                .strokeBorder(tint.opacity(0.30), lineWidth: 1)
        )
    }
}

/// An alert interrupts, so it is drawn over the screen rather than above it.
struct MessageAlert: View {
    @Environment(\.palette) private var palette
    let message: Message
    let dismiss: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.35)
                .ignoresSafeArea()
            VStack(spacing: 14) {
                MessageBody(message: message, centred: true)
                if message.isDismissible {
                    Button("OK", action: dismiss)
                        .buttonStyle(.borderedProminent)
                        .tint(message.kind == .info ? palette.accent : message.tint)
                }
            }
            .padding(20)
            .frame(maxWidth: 320)
            .background(
                RoundedRectangle(cornerRadius: palette.cornerRadius, style: .continuous)
                    .fill(palette.card)
            )
            .overlay(
                RoundedRectangle(cornerRadius: palette.cornerRadius, style: .continuous)
                    .strokeBorder(palette.border, lineWidth: 1)
            )
            .padding(24)
        }
    }
}

struct VoteFirstMessages: ViewModifier {
    @StateObject private var model = MessagesModel()
    @Environment(\.colorScheme) private var scheme
    @Environment(\.scenePhase) private var phase

    func body(content: Content) -> some View {
        // A stack rather than safeAreaInset: a navigation bar owns the top safe area, so an inset drew the banner over the title.
        VStack(spacing: 0) {
            if !model.banners.isEmpty {
                VStack(spacing: 8) {
                    ForEach(model.banners) { message in
                        MessageBanner(message: message) {
                            Task { await model.dismiss(message) }
                        }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.top, 8)
                .padding(.bottom, 4)
            }
            content
        }
            .overlay {
                if let alert = model.alert {
                    MessageAlert(message: alert) {
                        Task { await model.dismiss(alert) }
                    }
                }
            }
            .environment(\.palette, Palette.resolve(
                theme: VoteFirst.theme, board: model.theme, scheme: scheme
            ))
            .task { await model.poll() }
            .onChange(of: phase) { newPhase in
                guard newPhase == .active else { return }
                Task { await model.poll() }
            }
    }
}

public extension View {
    /// Shows this project's messages over your own screen: banners along the top, and one alert when the owner chose to interrupt.
    ///
    /// One request when the screen appears and one each time the app comes
    /// forward. Anything more often is somebody else's battery.
    func voteFirstMessages() -> some View {
        modifier(VoteFirstMessages())
    }
}
#endif
