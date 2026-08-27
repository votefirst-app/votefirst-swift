#if canImport(SwiftUI)
import SwiftUI
import VoteFirstKit

/// What this reader has chosen not to see again, hidden by author name, which is the only thing the API says about a writer.
struct SafetyList: Codable, Equatable {
    var blockedAuthors: Set<String> = []
    var hiddenComments: Set<Int> = []
    var hiddenFeatures: Set<Int> = []

    var isEmpty: Bool {
        blockedAuthors.isEmpty && hiddenComments.isEmpty && hiddenFeatures.isEmpty
    }
}

/// A file in the application support directory, written atomically, never user defaults, for the same reason as the token.
struct SafetyStore {
    let url: URL?

    init(project: String) {
        url = VoteFirstStorage.directory(project: project)?.appendingPathComponent("hidden.json")
    }

    func load() -> SafetyList {
        guard let url, let data = try? Data(contentsOf: url) else { return SafetyList() }
        return (try? JSONDecoder().decode(SafetyList.self, from: data)) ?? SafetyList()
    }

    func save(_ list: SafetyList) {
        guard let url, let data = try? JSONEncoder().encode(list) else { return }
        try? data.write(to: url, options: .atomic)
    }
}

/// The report and block controls on every comment and feature; reporting hides the thing at once and offers to tell the team.
struct SafetyMenu: View {
    @EnvironmentObject private var model: BoardModel
    @Environment(\.palette) private var palette
    @Environment(\.openURL) private var openURL

    let subject: SafetySubject
    var extras: [Extra] = []

    struct Extra: Identifiable {
        let id = UUID()
        let title: String
        let isDestructive: Bool
        let action: () -> Void
    }

    @State private var choosingReason = false
    @State private var reported: Reason?

    /// Four words rather than a free text box, because asking for prose asks an annoyed person to write an essay.
    enum Reason: String, CaseIterable, Identifiable {
        case spam = "Spam"
        case abusive = "Abusive or hateful"
        case offTopic = "Off topic"
        case other = "Something else"

        var id: String { rawValue }
    }

    var body: some View {
        Menu {
            ForEach(extras) { extra in
                Button(extra.title, role: extra.isDestructive ? .destructive : nil, action: extra.action)
            }
            Button("Report", role: .destructive) {
                choosingReason = true
            }
            if case let .comment(_, author) = subject {
                Button("Block \(author)", role: .destructive) {
                    model.block(author: author)
                }
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.body)
                .foregroundStyle(palette.secondaryText)
                .frame(width: 28, height: 24, alignment: .trailing)
                .contentShape(Rectangle())
        }
        .menuIndicator(.hidden)
        .confirmationDialog("What is wrong with it?", isPresented: $choosingReason,
                            titleVisibility: .visible) {
            ForEach(Reason.allCases) { reason in
                Button(reason.rawValue, role: .destructive) {
                    model.report(subject)
                    reported = reason
                }
            }
            Button("Cancel", role: .cancel) {}
        }
        .alert("Hidden", isPresented: Binding(get: { reported != nil },
                                              set: { if !$0 { reported = nil } })) {
            if let email = VoteFirst.config.supportEmail, let reason = reported,
               let url = mailto(email, reason: reason) {
                Button("Email the team") { openURL(url) }
            }
            Button("Done", role: .cancel) {}
        } message: {
            Text("You will not see this again on this device.")
        }
    }

    private func mailto(_ address: String, reason: Reason) -> URL? {
        var components = URLComponents(string: "mailto:\(address)")
        components?.queryItems = [
            URLQueryItem(name: "subject", value: "Reported: \(reason.rawValue)"),
            URLQueryItem(name: "body", value: subject.reportBody(project: model.project?.slug ?? "",
                                                                 reason: reason.rawValue))
        ]
        return components?.url
    }
}

enum SafetySubject {
    case feature(Int)
    case comment(Int, author: String)

    func reportBody(project: String, reason: String) -> String {
        switch self {
        case let .feature(id):
            return "Reporting feature \(id) on \(project).\n\nReason: \(reason)"
        case let .comment(id, author):
            return "Reporting comment \(id) by \(author) on \(project).\n\nReason: \(reason)"
        }
    }
}

/// A block with no way back is a trap, so what has been hidden can be looked at and undone.
struct HiddenSheet: View {
    @EnvironmentObject private var model: BoardModel
    @Environment(\.palette) private var palette
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationView {
            List {
                if model.safety.isEmpty {
                    Section {
                        Notice(symbol: "eye", title: "Nothing is hidden",
                               detail: "Anything you report or block turns up here.")
                    }
                    .plainRow()
                }

                if !model.safety.blockedAuthors.isEmpty {
                    Section("Blocked people") {
                        ForEach(model.safety.blockedAuthors.sorted(), id: \.self) { author in
                            HStack {
                                Text(author).foregroundStyle(palette.text)
                                Spacer()
                                Button("Unblock") { model.unblock(author: author) }
                                    .tint(palette.accent)
                            }
                            .font(.subheadline)
                        }
                    }
                    .boardRow(palette)
                }

                let hidden = model.safety.hiddenComments.count + model.safety.hiddenFeatures.count
                if hidden > 0 {
                    Section(hidden == 1 ? "1 reported item" : "\(hidden) reported items") {
                        Button("Show them again") { model.unhideReported() }
                            .font(.subheadline)
                            .tint(palette.accent)
                    }
                    .boardRow(palette)
                }
            }
            .boardListStyle()
            .boardSurface(palette)
            .navigationTitle("Hidden")
            .compactTitle()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .tint(palette.accent)
    }
}
#endif
