import SwiftUI
import VoteFirst

@main
struct VoteFirstSampleApp: App {
    init() {
        VoteFirst.start(
            project: ProcessInfo.processInfo.environment["VOTEFIRST_PROJECT"] ?? "demo-product",
            key: ProcessInfo.processInfo.environment["VOTEFIRST_KEY"] ?? "vf_pk_31e91b2c1e89d7510461e004f4cb8fe9",
            host: URL(string: ProcessInfo.processInfo.environment["VOTEFIRST_HOST"] ?? "http://localhost:18080")!
        )
        VoteFirst.config.supportEmail = "support@example.com"
        VoteFirst.config.termsURL = URL(string: "https://example.com/terms")
        VoteFirst.config.privacyURL = URL(string: "https://example.com/privacy")
    }

    var body: some Scene {
        WindowGroup("VoteFirst Sample") {
            ContentView()
        }
    }
}

struct ContentView: View {
    var body: some View {
        NavigationView {
            Sidebar()
            VoteFirst.FeedbackView().inline
        }
        .frame(minWidth: 940, minHeight: 680)
    }
}

struct Sidebar: View {
    @State private var forgetting = false

    var body: some View {
        List {
            Section("Views") {
                NavigationLink("Board") { VoteFirst.FeedbackView().inline }
                NavigationLink("Roadmap") { VoteFirst.RoadmapView().inline }
                NavigationLink("Changelog") { VoteFirst.ChangelogView().inline }
                NavigationLink("One feature") { VoteFirst.FeatureDetailView(id: 21519) }
                NavigationLink("Suggest") { VoteFirst.SubmitView() }
            }

            Section("Theme") {
                Button("Pink accent") { VoteFirst.theme.accent = .pink }
                Button("Square corners") { VoteFirst.theme.cornerRadius = 0 }
                Button("Back to the board's own") {
                    VoteFirst.theme = Theme()
                }
            }

            Section("This device") {
                if let state = VoteFirst.diagnostics {
                    Text(state.project.map { "Project \($0)" } ?? "Loading")
                        .font(.caption)
                    if state.pendingWrites > 0 {
                        Text("\(state.pendingWrites) waiting to send")
                            .font(.caption)
                    }
                }
                Button("Forget this voter") { forgetting = true }
            }
        }
        .listStyle(.sidebar)
        .frame(minWidth: 200)
        .confirmationDialog("Forget this voter?", isPresented: $forgetting, titleVisibility: .visible) {
            Button("Forget", role: .destructive) {
                Task { await VoteFirst.forget() }
            }
            Button("Keep it", role: .cancel) {}
        } message: {
            Text("The next vote or comment starts a new voter with no history.")
        }
    }
}
