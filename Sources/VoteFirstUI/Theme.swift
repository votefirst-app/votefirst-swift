#if canImport(SwiftUI)
import SwiftUI
import VoteFirstKit

/// What the host asked for; everything is optional, because anything left alone comes from the board's own settings.
public struct Theme: Sendable, Equatable {
    public var accent: Color?
    public var background: Color?
    public var card: Color?
    public var text: Color?
    public var secondaryText: Color?
    public var border: Color?
    public var cornerRadius: CGFloat?

    public init() {}
}

/// What the views draw with, once the host's overrides, the board's palette and the fallbacks are laid over one another.
public struct Palette: Sendable, Equatable {
    public var accent: Color
    public var background: Color
    public var card: Color
    public var text: Color
    public var secondaryText: Color
    public var border: Color
    public var cornerRadius: CGFloat
}

extension Palette {
    /// System colours rather than fixed ones, so an unthemed board still follows the reader's light and dark setting.
    static let fallback = Palette(
        accent: .accentColor,
        background: Color(nativeColor: .windowBackground),
        card: Color(nativeColor: .cardBackground),
        text: Color(nativeColor: .label),
        secondaryText: Color(nativeColor: .secondaryLabel),
        border: Color(nativeColor: .separator),
        cornerRadius: 10
    )

    static func resolve(theme: Theme, board: BoardTheme?, scheme: ColorScheme) -> Palette {
        let wire = scheme == .dark ? board?.dark : board?.light
        var palette = Palette.fallback

        palette.accent = theme.accent ?? Color(hex: wire?.accent) ?? palette.accent
        palette.background = theme.background ?? Color(hex: wire?.background) ?? palette.background
        palette.card = theme.card ?? Color(hex: wire?.cardBackground) ?? palette.card
        palette.text = theme.text ?? Color(hex: wire?.text) ?? palette.text
        palette.secondaryText = theme.secondaryText ?? Color(hex: wire?.textSecondary) ?? palette.secondaryText
        palette.border = theme.border ?? Color(hex: wire?.border) ?? palette.border
        palette.cornerRadius = theme.cornerRadius ?? CGFloat(pixels: board?.radius) ?? palette.cornerRadius
        return palette
    }
}

private struct PaletteKey: EnvironmentKey {
    static let defaultValue = Palette.fallback
}

extension EnvironmentValues {
    var palette: Palette {
        get { self[PaletteKey.self] }
        set { self[PaletteKey.self] = newValue }
    }
}

extension Color {
    /// `#RGB`, `#RRGGBB` and `#RRGGBBAA`, which is every shape the board settings can hold.
    init?(hex: String?) {
        guard var text = hex?.trimmingCharacters(in: .whitespaces), !text.isEmpty else { return nil }
        if text.hasPrefix("#") { text.removeFirst() }

        if text.count == 3 {
            text = text.map { "\($0)\($0)" }.joined()
        }
        guard text.count == 6 || text.count == 8, let value = UInt64(text, radix: 16) else { return nil }

        let hasAlpha = text.count == 8
        let red = Double((value >> (hasAlpha ? 24 : 16)) & 0xFF) / 255
        let green = Double((value >> (hasAlpha ? 16 : 8)) & 0xFF) / 255
        let blue = Double((value >> (hasAlpha ? 8 : 0)) & 0xFF) / 255
        let alpha = hasAlpha ? Double(value & 0xFF) / 255 : 1

        self.init(.sRGB, red: red, green: green, blue: blue, opacity: alpha)
    }
}

extension CGFloat {
    /// The board writes its corner radius the way CSS does, as `"8px"`.
    init?(pixels: String?) {
        guard let pixels else { return nil }
        let digits = pixels.prefix { $0.isNumber || $0 == "." }
        guard let value = Double(digits) else { return nil }
        self.init(value)
    }
}

#if canImport(UIKit)
import UIKit
private typealias NativeColor = UIColor
private extension UIColor {
    static let windowBackground = UIColor.systemGroupedBackground
    static let cardBackground = UIColor.secondarySystemGroupedBackground
}
#elseif canImport(AppKit)
import AppKit
private typealias NativeColor = NSColor
private extension NSColor {
    static let windowBackground = NSColor.windowBackgroundColor
    static let cardBackground = NSColor.controlBackgroundColor
    static let label = NSColor.labelColor
    static let secondaryLabel = NSColor.secondaryLabelColor
    static let separator = NSColor.separatorColor
}
#endif

private extension Color {
    init(nativeColor: NativeColor) {
        #if canImport(UIKit)
        self.init(uiColor: nativeColor)
        #else
        self.init(nsColor: nativeColor)
        #endif
    }
}
#endif
