import SwiftUI
import VoteFirst

/// The release body is the one place a raw markdown block would be visible, so it is rendered on its own.
struct ReleaseProbe: View {
    @State private var release: Release?

    var body: some View {
        Group {
            if let release {
                VoteFirst.ReleaseView(release: release)
            } else {
                Color.clear
            }
        }
        .task {
            release = try? await VoteFirst.client?.changelog(perPage: 1).items.first
        }
    }
}
