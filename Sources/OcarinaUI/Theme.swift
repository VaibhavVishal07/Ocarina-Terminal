import AppKit
import SwiftTerm
import SwiftUI

/// A colour written as hex: `"#38C2FF"`.
///
/// Everything downstream — SwiftUI, AppKit, SwiftTerm — wants a different
/// colour type, so the conversions live here rather than at each
/// call site.
public struct ThemeColor: Sendable, Equatable, Hashable {
    public let hex: String
    public let red: Double
    public let green: Double
    public let blue: Double

    public init(hex: String) {
        self.hex = hex
        var value = hex.trimmingCharacters(in: .whitespaces)
        if value.hasPrefix("#") { value.removeFirst() }
        // A malformed colour resolves to mid-grey rather than throwing. A
        // typo in one swatch of a user's theme should not stop the app from
        // opening — the contrast report will point at it.
        guard value.count == 6, let packed = UInt32(value, radix: 16) else {
            red = 0.5; green = 0.5; blue = 0.5
            return
        }
        red = Double((packed >> 16) & 0xFF) / 255
        green = Double((packed >> 8) & 0xFF) / 255
        blue = Double(packed & 0xFF) / 255
    }

    /// Qualified: SwiftTerm exports a `Color` of its own, and this file has to
    /// speak to both.
    public var color: SwiftUI.Color { SwiftUI.Color(nsColor: nsColor) }

    public var nsColor: NSColor {
        NSColor(srgbRed: red, green: green, blue: blue, alpha: 1)
    }

    /// WCAG relative luminance. Used by the contrast floor, which is the one
    /// thing standing between a pretty theme and unreadable error text.
    public var luminance: Double {
        func channel(_ c: Double) -> Double {
            c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * channel(red) + 0.7152 * channel(green) + 0.0722 * channel(blue)
    }

    /// WCAG contrast ratio, 1...21.
    public func contrast(against other: ThemeColor) -> Double {
        let a = luminance, b = other.luminance
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }
}

/// The app's one look: dark glass.
///
/// The panes are translucent, so `chrome.bed` is a tint laid over the blur and
/// not a background. Contrast is checked against it in `ThemeTests`.
public struct Theme: Sendable, Equatable {
    public let terminal: Terminal
    public let chrome: Chrome
    public let status: Status

    public struct Terminal: Sendable, Equatable {
        public let foreground: ThemeColor
        public let cursor: ThemeColor
        public let selection: ThemeColor
        /// The eight ANSI colours, then their bright variants.
        public let ansi: [ThemeColor]
        public let fontSize: Double

        var font: NSFont {
            NSFont(name: BundledFonts.mono, size: fontSize)
                ?? .monospacedSystemFont(ofSize: fontSize, weight: .regular)
        }
    }

    public struct Chrome: Sendable, Equatable {
        /// Something raised over the panes: a banner, a sheet.
        public let panelTop: ThemeColor
        /// Tints the glass behind text.
        public let bed: ThemeColor
        public let rowHover: ThemeColor
        public let rowSelected: ThemeColor
        public let border: ThemeColor
        public let textPrimary: ThemeColor
        public let textSecondary: ThemeColor
        public let textTertiary: ThemeColor
        public let accent: ThemeColor
    }

    /// What a tab is doing.
    public struct Status: Sendable, Equatable {
        public let idle: ThemeColor
        public let running: ThemeColor
        public let succeeded: ThemeColor
        public let failed: ThemeColor
        public let needsYou: ThemeColor
    }

    public static let dark = Theme(
        terminal: Terminal(
            foreground: ThemeColor(hex: "#E4E4E4"),
            cursor: ThemeColor(hex: "#E4E4E4"),
            selection: ThemeColor(hex: "#4A5560"),
            ansi: [
                "#7A7A7A", "#F2777A", "#7CC48A", "#DDB56A",
                "#7AAEEB", "#C79BE0", "#6FC3CF", "#E4E4E4",
                "#979797", "#FF9A9C", "#9BDBA7", "#F0CC88",
                "#9CC5F5", "#DAB7EE", "#93DAE4", "#FFFFFF",
            ].map(ThemeColor.init(hex:)),
            fontSize: 13
        ),
        chrome: Chrome(
            panelTop: ThemeColor(hex: "#1C1C1E"),
            bed: ThemeColor(hex: "#0C0C0E"),
            rowHover: ThemeColor(hex: "#FFFFFF"),
            rowSelected: ThemeColor(hex: "#FFFFFF"),
            border: ThemeColor(hex: "#FFFFFF"),
            textPrimary: ThemeColor(hex: "#F2F2F2"),
            textSecondary: ThemeColor(hex: "#C4C4C6"),
            textTertiary: ThemeColor(hex: "#A6A6AA"),
            accent: ThemeColor(hex: "#3F92F7")
        ),
        status: Status(
            idle: ThemeColor(hex: "#6B6B6B"),
            running: ThemeColor(hex: "#3F92F7"),
            succeeded: ThemeColor(hex: "#5DB075"),
            failed: ThemeColor(hex: "#EC6A5E"),
            needsYou: ThemeColor(hex: "#F0A53A")
        )
    )

    /// A chrome font: the system's, one point up from the size asked for, which
    /// puts a row label asked for at 12 on the system's own 13.
    func uiFont(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .system(size: size + 1, weight: weight)
    }

    /// The hairline between two parts of a pane.
    var separator: SwiftUI.Color { chrome.border.color.opacity(0.12) }
}

public extension ThemeColor {
    /// SwiftTerm keeps sixteen bits per channel; `red8:` scales an 8-bit value.
    var swiftTermColor: SwiftTerm.Color {
        SwiftTerm.Color(
            red8: UInt16(red * 255),
            green8: UInt16(green * 255),
            blue8: UInt16(blue * 255)
        )
    }
}

private struct ThemeKey: EnvironmentKey {
    static let defaultValue = Theme.dark
}

public extension EnvironmentValues {
    /// Read by every view that draws anything.
    var theme: Theme {
        get { self[ThemeKey.self] }
        set { self[ThemeKey.self] = newValue }
    }
}
