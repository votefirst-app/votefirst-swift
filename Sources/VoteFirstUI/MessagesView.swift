#if canImport(SwiftUI)
import SwiftUI
import VoteFirstKit

/// What the owner wants this reader told, asked for once when the screen appears and once each time the app comes forward.
@MainActor
final class MessagesModel: ObservableObject {
    /// One list for the app, so pushing a screen and coming back does not lose a banner the reader never answered.
    static let shared = MessagesModel()

    @Published private(set) var messages: [Message] = []
    /// The whole document rather than its palette: the banner has to resolve the colours the board resolves, pinned appearance included.
    @Published private(set) var board: Board?
    private var polling = false

    /// Anything that is not an alert is drawn as a banner, so a presentation added later interrupts nobody.
    var banners: [Message] { messages.filter { $0.presentation != .alert } }
    var alert: Message? { messages.first { $0.presentation == .alert } }

    func poll() async {
        guard let client = VoteFirst.client, !polling else { return }
        polling = true
        defer { polling = false }
        if board == nil { board = try? await client.board() }
        guard let page = try? await client.messages() else { return }
        messages = page.items
    }

    func dismiss(_ message: Message) async {
        withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
            messages.removeAll { $0.id == message.id }
        }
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

    var symbol: String {
        switch kind {
        case .warning: return "exclamationmark.triangle.fill"
        case .critical: return "exclamationmark.octagon.fill"
        default: return "megaphone.fill"
        }
    }
}

struct MessageBody: View {
    @Environment(\.palette) private var palette
    let message: Message

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(message.title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(palette.text)
            Text(message.body)
                .font(.footnote)
                .lineSpacing(2)
                .foregroundStyle(palette.secondaryText)
            if let action = message.action {
                Link(action.label, destination: action.url)
                    .font(.footnote.weight(.medium))
                    .tint(palette.accent)
                    .padding(.top, 2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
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
            Image(systemName: message.symbol)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(tint)
                .padding(.top, 2)

            MessageBody(message: message)

            if message.isDismissible {
                Button(action: dismiss) {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(palette.secondaryText)
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Dismiss")
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .glassBackground(shape: RoundedRectangle(cornerRadius: 20, style: .continuous),
                         tint: tint.opacity(0.14), palette: palette, isInteractive: false)
        .transition(.move(edge: .top).combined(with: .opacity))
    }
}

struct VoteFirstMessages: ViewModifier {
    @ObservedObject private var model = MessagesModel.shared
    @Environment(\.colorScheme) private var scheme
    @Environment(\.scenePhase) private var phase

    func body(content: Content) -> some View {
        let pinned = VoteFirst.theme.colorScheme
            ?? (VoteFirst.theme.appearance == .board ? model.board?.display.preferredScheme : nil)
        let palette = Palette.resolve(
            theme: VoteFirst.theme, board: model.board?.theme, scheme: pinned ?? scheme
        )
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
                // The list's own gutter, so the banner and the rows under it line up rather than reading as two pages.
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, 6)
            }
            content
        }
        .environment(\.palette, palette)
        .background(palette.background.ignoresSafeArea())
        // The system's own alert, which is what an interruption looks like on this platform.
        .alert(model.alert?.title ?? "", isPresented: alerting, presenting: model.alert) { message in
            if let action = message.action { Link(action.label, destination: action.url) }
            Button("OK") { Task { await model.dismiss(message) } }
        } message: { message in
            Text(message.body)
        }
        .task { await model.poll() }
        .onChange(of: phase) { newPhase in
            guard newPhase == .active else { return }
            Task { await model.poll() }
        }
    }

    /// Closing is the OK button's job: the owner can mark a message undismissable, and a swipe away would leave it unanswered.
    private var alerting: Binding<Bool> {
        Binding(get: { model.alert != nil }, set: { _ in })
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
