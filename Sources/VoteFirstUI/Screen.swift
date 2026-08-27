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
        content(model)
            .environmentObject(model)
            .environment(\.palette, Palette.resolve(
                theme: VoteFirst.theme, board: model.board?.theme, scheme: scheme
            ))
            .task {
                await model.loadIfNeeded()
                await model.flushPending()
            }
    }
}

/// A public view's outer shell: its title, and navigation to carry it unless the host has some of their own.
struct Standalone<Content: View>: View {
    let title: String
    let navigates: Bool
    @ViewBuilder var content: () -> Content

    var body: some View {
        if navigates {
            content().navigationTitle(title).withNavigation()
        } else {
            content().navigationTitle(title)
        }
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
