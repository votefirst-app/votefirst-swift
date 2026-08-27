import SwiftUI
import VoteFirst

// Point these at your own board. The host is only here because the default is a stack running on this Mac.
private let project = "demo-product"
private let key = "vf_pk_31e91b2c1e89d7510461e004f4cb8fe9"

// A phone is not this Mac, so localhost would be the phone itself. This name is the Mac, on any network it joins.
private let host = URL(string: "http://Jachyms-MacBook-Pro.local:18080")!

@main
struct SampleApp: App {
    init() {
        VoteFirst.start(project: project, key: key, host: host)
    }

    var body: some Scene {
        WindowGroup {
            Home()
        }
    }
}

struct Home: View {
    var body: some View {
        // Outside the navigation stack, so a banner stays put while a feature is opened and closed.
        NavigationView {
            VoteFirst.FeedbackView().inline
        }
        .navigationViewStyle(.stack)
        .voteFirstMessages()
    }
}
