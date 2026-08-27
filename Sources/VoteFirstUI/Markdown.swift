#if canImport(SwiftUI)
import SwiftUI

/// Text understands only inline markdown, so the block level shapes are laid out here and only the runs go to Text.
struct MarkdownText: View {
    @Environment(\.palette) private var palette
    let source: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(Block.parse(source).enumerated()), id: \.offset) { _, block in
                switch block {
                case let .heading(level, text):
                    Text(text.inlineMarkdown)
                        .font(level == 1 ? .title3.weight(.semibold) : .headline)
                        .foregroundColor(palette.text)
                        .padding(.top, 4)
                case let .paragraph(text):
                    Text(text.inlineMarkdown)
                        .foregroundColor(palette.text)
                        .fixedSize(horizontal: false, vertical: true)
                case let .item(marker, text):
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(marker)
                            .foregroundColor(palette.secondaryText)
                        Text(text.inlineMarkdown)
                            .foregroundColor(palette.text)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                case .rule:
                    Rectangle()
                        .fill(palette.border)
                        .frame(height: 1)
                        .padding(.vertical, 4)
                }
            }
        }
        .multilineTextAlignment(.leading)
    }
}

enum Block {
    case heading(level: Int, text: String)
    case paragraph(String)
    case item(marker: String, text: String)
    case rule

    static func parse(_ source: String) -> [Block] {
        var blocks: [Block] = []
        var paragraph: [String] = []

        func flush() {
            guard !paragraph.isEmpty else { return }
            blocks.append(.paragraph(paragraph.joined(separator: " ")))
            paragraph = []
        }

        for raw in source.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)

            if line.isEmpty {
                flush()
            } else if line.allSatisfy({ $0 == "-" }) && line.count >= 3 {
                flush()
                blocks.append(.rule)
            } else if let hashes = line.prefix(while: { $0 == "#" }).count as Int?, hashes > 0, hashes <= 6,
                      line.dropFirst(hashes).first == " " {
                flush()
                blocks.append(.heading(level: hashes,
                                       text: String(line.dropFirst(hashes + 1)).trimmingCharacters(in: .whitespaces)))
            } else if let bullet = line.first, "-*+".contains(bullet), line.dropFirst().first == " " {
                flush()
                blocks.append(.item(marker: "•", text: String(line.dropFirst(2))))
            } else if let dot = line.firstIndex(of: "."),
                      line[line.startIndex..<dot].allSatisfy(\.isNumber),
                      line.index(after: dot) < line.endIndex,
                      line[line.index(after: dot)] == " " {
                flush()
                blocks.append(.item(marker: String(line[line.startIndex...dot]),
                                    text: String(line[line.index(dot, offsetBy: 2)...])))
            } else {
                paragraph.append(line)
            }
        }
        flush()
        return blocks
    }
}

extension String {
    var inlineMarkdown: AttributedString {
        (try? AttributedString(
            markdown: self,
            options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        )) ?? AttributedString(self)
    }

    /// A one line taste of a release for the list, skipping whatever heading it opens with.
    var firstProse: String {
        for block in Block.parse(self) {
            if case let .paragraph(text) = block { return text }
            if case let .item(_, text) = block { return text }
        }
        return self
    }
}
#endif
