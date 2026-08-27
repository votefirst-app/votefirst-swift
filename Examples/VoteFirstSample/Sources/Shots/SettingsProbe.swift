@testable import VoteFirstUI
import SwiftUI

/// The settings sheet is hosted directly, because a synthetic tap does not reach a hosted SwiftUI button on this machine.
struct SettingsProbe: View {
    var body: some View {
        VoteFirstScreenProbe { BoardSettingsSheet() }
    }
}

private struct VoteFirstScreenProbe<Content: View>: View {
    @ViewBuilder var content: () -> Content

    var body: some View {
        if let model = SharedModel.current() {
            Wrapped(model: model, content: content)
        } else {
            Text("not configured")
        }
    }
}

private struct Wrapped<Content: View>: View {
    @ObservedObject var model: BoardModel
    @Environment(\.colorScheme) private var scheme
    @ViewBuilder var content: () -> Content

    var body: some View {
        content()
            .environmentObject(model)
            .environment(\.palette, Palette.resolve(
                theme: VoteFirst.theme, board: model.board?.theme, scheme: scheme
            ))
            .task { await model.loadIfNeeded() }
    }
}
