#if canImport(SwiftUI)
import SwiftUI

/// Everything that is one thing on the newest system and another below it, kept here so the screens read as one design.
extension View {
    /// A list paints its own surface, and is only told otherwise when the host asked for the board's colours.
    @ViewBuilder
    func boardSurface(_ palette: Palette) -> some View {
        if palette.followsSystem {
            self
        } else if #available(iOS 16.0, macOS 13.0, *) {
            scrollContentBackground(.hidden).background(palette.background.ignoresSafeArea())
        } else {
            background(palette.background.ignoresSafeArea())
        }
    }

    /// The same for one row: nil leaves the system's own, which is what makes an inset list look like the phone's.
    func boardRow(_ palette: Palette) -> some View {
        listRowBackground(palette.followsSystem ? nil : palette.card)
    }

    /// A row that is not a row: no separator, no card behind it, for the panels a list carries rather than lists.
    @ViewBuilder
    func plainRow() -> some View {
        if #available(iOS 15.0, macOS 13.0, *) {
            listRowSeparator(.hidden).listRowBackground(Color.clear)
        } else {
            listRowBackground(Color.clear)
        }
    }

    /// One block rather than a stack of rows, for a section whose parts are all one thing.
    @ViewBuilder
    func joinedRows() -> some View {
        if #available(iOS 15.0, macOS 13.0, *) { listRowSeparator(.hidden) } else { self }
    }

    /// The inset grouped list is the phone's own idea of a list of things; the Mac's is its own.
    @ViewBuilder
    func boardListStyle() -> some View {
        #if os(iOS)
        listStyle(.insetGrouped)
        #else
        listStyle(.inset)
        #endif
    }

    /// A capsule is the shape a button has on the phone, and the Mac only learned it in Sonoma.
    @ViewBuilder
    func capsuleButton() -> some View {
        #if os(iOS)
        buttonBorderShape(.capsule)
        #else
        if #available(macOS 14.0, *) { buttonBorderShape(.capsule) } else { self }
        #endif
    }

    /// Content slides under the bars behind a fade rather than a hard edge, which is how the system draws it now.
    @ViewBuilder
    func softScrollEdge() -> some View {
        if #available(iOS 26.0, macOS 26.0, *) {
            scrollEdgeEffectStyle(.soft, for: [.top, .bottom])
        } else {
            self
        }
    }

    /// One rounded card per row, rather than one block of rows with rules drawn between them.
    @ViewBuilder
    func cardRow(_ palette: Palette) -> some View {
        let card = listRowBackground(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(palette.card)
                .padding(.vertical, 4)
        )
        if #available(iOS 15.0, macOS 13.0, *) {
            card.listRowSeparator(.hidden)
        } else {
            card
        }
    }

    /// A number that changes rolls to the new one rather than being swapped for it.
    @ViewBuilder
    func rollingNumber() -> some View {
        if #available(iOS 16.0, macOS 13.0, *) {
            contentTransition(.numericText())
        } else {
            self
        }
    }

    /// The symbol answers the press the way every system control does.
    @ViewBuilder
    func symbolBounce<V: Equatable>(on value: V) -> some View {
        if #available(iOS 17.0, macOS 14.0, *) {
            symbolEffect(.bounce, value: value)
        } else {
            self
        }
    }

    /// A vote is a small thing to be felt as well as seen, which is what the system does for its own switches.
    @ViewBuilder
    func tapFeedback<V: Equatable>(on value: V) -> some View {
        #if os(iOS)
        if #available(iOS 17.0, *) {
            sensoryFeedback(.impact(weight: .light), trigger: value)
        } else {
            self
        }
        #else
        self
        #endif
    }

    /// Dragging the thread puts the keyboard away, which is the only way down from a field with no Return key.
    @ViewBuilder
    func dismissKeyboardOnScroll() -> some View {
        if #available(iOS 16.0, macOS 13.0, *) {
            scrollDismissesKeyboard(.interactively)
        } else {
            self
        }
    }

    /// Glass where there is glass, and the flat fill the same control had before it.
    @ViewBuilder
    func glassBackground(shape: some Shape, tint: Color?, palette: Palette, isInteractive: Bool = true) -> some View {
        if #available(iOS 26.0, macOS 26.0, *) {
            // Interactive glass answers a touch, so a control that does nothing must ask for the still kind.
            glassEffect(tint.map { .regular.tint($0).interactive(isInteractive) } ?? .regular.interactive(isInteractive),
                        in: shape)
        } else {
            background(shape.fill(tint ?? palette.secondaryText.opacity(0.14)))
        }
    }

    /// The writing bar, shaped like the search field the same phone draws. Below iOS 16 the growing field brings its own box.
    @ViewBuilder
    func composerField(_ palette: Palette) -> some View {
        let shape = RoundedRectangle(cornerRadius: 23, style: .continuous)
        if #available(iOS 26.0, macOS 26.0, *) {
            glassEffect(.regular, in: shape)
        } else if #available(iOS 16.0, macOS 13.0, *) {
            background(shape.fill(palette.card))
                .overlay(shape.strokeBorder(palette.border.opacity(0.6), lineWidth: 1))
                .shadow(color: .black.opacity(0.10), radius: 8, y: 2)
        } else {
            self
        }
    }
}

/// A pull answered in a blink has its control taken away mid gesture, so the control is held long enough to read as one.
@MainActor
func refreshing(_ work: () async -> Void) async {
    let held = Task { try? await Task.sleep(nanoseconds: 700_000_000) }
    await work()
    await held.value
}

/// A field that grows with what is typed. The system learned to do that in iOS 16; below it a text editor stands in.
struct ProseField: View {
    @Environment(\.palette) private var palette
    let placeholder: String
    @Binding var text: String
    var minLines = 1

    var body: some View {
        if #available(iOS 16.0, macOS 13.0, *) {
            TextField(placeholder, text: $text, axis: .vertical)
                .lineLimit(minLines...)
                .foregroundStyle(palette.text)
        } else {
            GrowingTextField(text: $text, placeholder: placeholder, minHeight: CGFloat(minLines) * 22 + 16)
        }
    }
}

#endif
