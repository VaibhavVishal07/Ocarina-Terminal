import AppKit
import CoreText

/// Makes the terminal's typeface available to the app.
///
/// JetBrains Mono ships with Ocarina rather than being looked up on the
/// machine, so the terminal looks the same whoever opens it. It is under the
/// SIL Open Font License, and the licence file sits beside it in the bundle.
/// Everything else is set in the system font.
public enum BundledFonts {
    /// JetBrains Mono, and only for the terminal.
    ///
    /// Not a style choice: a terminal lays out on a fixed character cell, and
    /// a proportional face does not look wrong there, it tears — every column
    /// after the first drifts and box-drawing, tables and aligned output come
    /// apart. The sans cannot do this job however much better it reads.
    ///
    /// The roman file only. Terminal italics are rare enough, and synthesised
    /// slant holds the cell where a separate italic file would be another
    /// 300KB for the odd `ls` colour.
    public static let mono = "JetBrains Mono"

    @MainActor private static var registered = false

    /// Called once, before any window is built.
    @MainActor
    public static func register() {
        guard !registered else { return }
        registered = true

        // File names, which for the mono is not the family name: the file
        // ships as `JetBrainsMono[wght].ttf` and is stored here without the
        // axis suffix, since the bundle looks it up by name.
        for name in ["JetBrainsMono"] {
            guard let url = PackagedResources.bundle.url(
                forResource: name,
                withExtension: "ttf",
                subdirectory: "Fonts"
            ) else { continue }
            // Process scope: the font is this app's, not installed for the
            // machine. Nothing is left behind when Ocarina quits.
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
    }

    /// Whether the face resolved. Used by the tests, and worth knowing:
    /// silently falling back is how every theme ended up naming "SF Mono", a
    /// font that does not exist under that name.
    public static var areAvailable: Bool {
        NSFont(name: mono, size: 12)?.isFixedPitch == true
    }
}
