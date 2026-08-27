#if canImport(SwiftUI)
import SwiftUI
import VoteFirstKit

/// One board model per configured client, so a board and a changelog on two tabs fetch the document once.
@MainActor
enum SharedModel {
    private static var cached: BoardModel?

    static func current() -> BoardModel? {
        guard let client = VoteFirst.client else {
            cached = nil
            return nil
        }
        if let cached, cached.client === client { return cached }
        let model = BoardModel(client: client)
        cached = model
        return model
    }
}

/// What every public view is wrapped in: the shared model, the resolved palette, and an honest screen when unconfigured.
struct VoteFirstScreen<Content: View>: View {
    @ViewBuilder var content: (BoardModel) -> Content

    var body: some View {
        if let model = SharedModel.current() {
            Themed(model: model, content: content)
        } else {
            Notice(
                symbol: "key.slash",
                title: "VoteFirst is not set up",
                detail: VoteFirst.setupError?.errorDescription
                    ?? "Call VoteFirst.start with your embed key before showing this view."
            )
        }
    }
}

private struct Themed<Content: View>: View {
    @ObservedObject var model: BoardModel
    @Environment(\.colorScheme) private var scheme
    @ViewBuilder var content: (BoardModel) -> Content

    var body: some View {
        let pinned = model.pinnedScheme
        let palette = Palette.resolve(
            theme: VoteFirst.theme, board: model.board?.theme, scheme: pinned ?? scheme
        )
        content(model)
            .environmentObject(model)
            .environment(\.palette, palette)
            // One surface for the whole screen, navigation bar included, or the bar keeps the window's colour while the board carries the project's.
            .background(palette.background.ignoresSafeArea())
            .preferredColorScheme(pinned)
            .task {
                await model.loadIfNeeded()
                await model.flushPending()
            }
    }
}

/// A public view's outer shell: its title, and navigation to carry it unless the host has some of their own.
struct Standalone<Content: View>: View {
    /// nil leaves the bar empty, because the app around these screens has already said whose board this is.
    let title: String?
    let navigates: Bool
    @ViewBuilder var content: (BoardModel) -> Content

    private var screen: some View {
        VoteFirstScreen { model in
            content(model)
                .navigationTitle(title ?? "")
                .compactTitle()
        }
    }

    var body: some View {
        if navigates {
            screen.withNavigation()
        } else {
            screen
        }
    }
}

extension View {
    /// A large title spends a third of a phone on one word, and the board under it is what the reader came for.
    @ViewBuilder
    func compactTitle() -> some View {
        #if os(iOS)
        navigationBarTitleDisplayMode(.inline)
        #else
        self
        #endif
    }
}

public extension View {
    /// For a host with no navigation of their own; NavigationStack wherever it exists, because a one child NavigationView is a Mac sidebar.
    @ViewBuilder
    func withNavigation() -> some View {
        if #available(iOS 16.0, macOS 13.0, *) {
            NavigationStack { self }
        } else {
            #if os(iOS)
            NavigationView { self }.navigationViewStyle(.stack)
            #else
            NavigationView {
                self
                Text("Pick something on the left")
                    .foregroundColor(.secondary)
            }
            #endif
        }
    }
}
#endif
