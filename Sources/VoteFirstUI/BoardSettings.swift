#if canImport(SwiftUI)
import SwiftUI
import VoteFirstKit

/// What this reader chose to see: the middle stages start off, because they are the owner's working state.
struct BoardPreferences: Codable, Equatable {
    var hidden: Set<String> = ["planned", "denied", "archived"]
    var sort: FeatureQuery.Sort = .top

    func shows(_ status: FeatureStatus) -> Bool {
        !hidden.contains(status.rawValue)
    }

    mutating func show(_ status: FeatureStatus, _ shown: Bool) {
        if shown {
            hidden.remove(status.rawValue)
        } else {
            hidden.insert(status.rawValue)
        }
    }
}

/// A file beside the hidden list, and never user defaults, for the same required reason API.
struct PreferenceStore {
    let url: URL?

    init(project: String) {
        url = VoteFirstStorage.directory(project: project)?.appendingPathComponent("view.json")
    }

    func load() -> BoardPreferences {
        guard let url, let data = try? Data(contentsOf: url) else { return BoardPreferences() }
        return (try? JSONDecoder().decode(BoardPreferences.self, from: data)) ?? BoardPreferences()
    }

    func save(_ preferences: BoardPreferences) {
        guard let url, let data = try? JSONEncoder().encode(preferences) else { return }
        try? data.write(to: url, options: .atomic)
    }
}

struct BoardSettingsSheet: View {
    @EnvironmentObject private var model: BoardModel
    @Environment(\.palette) private var palette
    @Environment(\.dismiss) private var dismiss

    @State private var showingHidden = false

    static let sorts: [FeatureQuery.Sort] = [.top, .trending, .new, .comments]

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    Text("What you see")
                        .font(.title3.weight(.semibold))
                        .foregroundColor(palette.text)

                    VStack(alignment: .leading, spacing: 10) {
                        heading("Order")
                        Picker("Order", selection: $model.preferences.sort) {
                            ForEach(Self.sorts, id: \.self) { option in
                                Text(option.shortTitle).tag(option)
                            }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                    }

                    if !model.stages.isEmpty {
                        VStack(alignment: .leading, spacing: 14) {
                            heading("Stages")
                            ForEach(model.stages, id: \.status) { stage in
                                HStack {
                                    Text(stage.name)
                                        .font(.subheadline)
                                        .foregroundColor(palette.text)
                                    Spacer()
                                    Toggle("", isOn: Binding(
                                        get: { model.preferences.shows(stage.status) },
                                        set: { model.preferences.show(stage.status, $0) }
                                    ))
                                    .labelsHidden()
                                    .toggleStyle(.switch)
                                    .tint(palette.accent)
                                    .disabled(model.isLastShown(stage.status))
                                }
                            }
                        }
                    }

                    Button {
                        showingHidden = true
                    } label: {
                        HStack {
                            Text("Hidden and blocked")
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                        }
                        .font(.subheadline)
                        .foregroundColor(palette.accent)
                        .frame(maxWidth: .infinity)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                .padding(20)
            }

            Divider().overlay(palette.border)

            Button {
                dismiss()
            } label: {
                Text("Done").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .tint(palette.accent)
            .padding(20)
        }
        .background(palette.background.ignoresSafeArea())
        .sheet(isPresented: $showingHidden) {
            HiddenSheet()
                .environmentObject(model)
                .environment(\.palette, palette)
        }
    }

    private func heading(_ title: String) -> some View {
        Text(title.uppercased())
            .font(.caption.weight(.semibold))
            .tracking(0.6)
            .foregroundColor(palette.secondaryText)
    }
}

struct StageChip: View {
    @Environment(\.palette) private var palette
    let title: String
    let isOn: Bool

    var body: some View {
        Text(title)
            .font(.footnote.weight(.medium))
            .lineLimit(1)
            .foregroundColor(isOn ? .white : palette.text)
            .padding(.horizontal, 12)
            .frame(height: 32)
            .background(Capsule().fill(isOn ? palette.accent : palette.card))
            .overlay(Capsule().strokeBorder(isOn ? Color.clear : palette.border, lineWidth: 1))
    }
}

extension FeatureQuery.Sort {
    var shortTitle: String {
        switch self {
        case .board: return "Board"
        case .top: return "Top"
        case .votes: return "Most voted"
        case .trending: return "Trending"
        case .new: return "Newest"
        case .oldest: return "Oldest"
        case .comments: return "Discussed"
        }
    }
}
#endif
