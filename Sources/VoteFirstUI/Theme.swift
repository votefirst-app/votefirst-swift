#if canImport(SwiftUI)
import SwiftUI
import VoteFirstKit

/// What the host asked for; everything is optional, because anything left alone comes from the platform.
public struct Theme: Sendable, Equatable {
    /// Whether the screens look like the rest of the phone or like the project's own board.
    public enum Appearance: Sendable, Equatable {
        /// The system's own surfaces, materials and glass, with the project's accent for tint. The default.
        case system
        /// The colours the project set on its hosted board, so the app matches the page.
        case board
    }

    public var appearance: Appearance = .system
    public var accent: Color?
    public var background: Color?
    public var card: Color?
    public var text: Color?
    public var secondaryText: Color?
    public var border: Color?
    public var cornerRadius: CGFloat?
    /// Pins light or dark. Left alone the reader's own setting wins, unless the appearance is the board's and the project pinned one.
    public var colorScheme: ColorScheme?

    public init() {}
}

extension DisplaySettings {
    /// The appearance the project pinned on its hosted board, which is nil for a project that follows its reader.
    var preferredScheme: ColorScheme? {
        switch defaultMode {
        case "dark": return .dark
        case "light": return .light
        default: return nil
        }
    }
}

/// What the views draw with, once the host's overrides, the board's palette and the platform's own colours are laid over one another.
public struct Palette: Sendable, Equatable {
    public var accent: Color
    public var background: Color
    public var card: Color
    public var text: Color
    public var secondaryText: Color
    public var border: Color
    public var cornerRadius: CGFloat
    /// True while nothing has overridden the platform's surfaces, which is when a list is left to paint its own.
    public var followsSystem: Bool
}

extension Palette {
    /// System colours rather than fixed ones, so an unthemed board still follows the reader's light and dark setting.
    static let fallback = Palette(
        accent: .accentColor,
        background: Color(nativeColor: .windowBackground),
        card: Color(nativeColor: .cardBackground),
        text: .primary,
        secondaryText: .secondary,
        border: Color(nativeColor: .separator),
        cornerRadius: 16,
        followsSystem: true
    )

    static func resolve(theme: Theme, board: BoardTheme?, scheme: ColorScheme) -> Palette {
        let wire = theme.appearance == .board ? (scheme == .dark ? board?.dark : board?.light) : nil
        var palette = Palette.fallback

        // The accent survives the system appearance: it is the one colour a project chose that is also how a phone tints a control.
        palette.accent = theme.accent ?? Color(hex: (scheme == .dark ? board?.dark : board?.light)?.accent) ?? palette.accent
        palette.background = theme.background ?? Color(hex: wire?.background) ?? palette.background
        palette.card = theme.card ?? Color(hex: wire?.cardBackground) ?? palette.card
        palette.text = theme.text ?? Color(hex: wire?.text) ?? palette.text
        palette.secondaryText = theme.secondaryText ?? Color(hex: wire?.textSecondary) ?? palette.secondaryText
        palette.border = theme.border ?? Color(hex: wire?.border) ?? palette.border
        palette.cornerRadius = theme.cornerRadius ?? CGFloat(pixels: wire == nil ? nil : board?.radius) ?? palette.cornerRadius
        palette.followsSystem = wire == nil && theme.background == nil && theme.card == nil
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
