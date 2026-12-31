import AppKit
import Testing
@testable import OcarinaUI

@Suite("Dark glass")
struct ThemeTests {
    private let theme = Theme.dark

    /// What text sits on when the lightest possible thing is behind the window:
    /// a white wallpaper, through the system's dark blur and the app's tints.
    /// The blur itself brings white down to about this grey.
    private func ground(tints: [Double]) -> ThemeColor {
        var level = 0.45
        for tint in tints { level = level * (1 - tint) + theme.chrome.bed.red * tint }
        let channel = Int((level * 255).rounded())
        return ThemeColor(hex: String(format: "#%02X%02X%02X", channel, channel, channel))
    }

    @Test("Terminal text can be read over a white wallpaper")
    func terminalContrast() {
        let ground = ground(tints: [GlassEdge.windowTint, GlassEdge.terminalTint])
        #expect(theme.terminal.foreground.contrast(against: ground) >= 7)
        // ANSI black is a colour programs use as a ground, so it may be fainter.
        for (index, colour) in theme.terminal.ansi.enumerated() where index != 0 {
            #expect(colour.contrast(against: ground) >= 4.5, "ansi \(index)")
        }
    }

    @Test("Tab names and notes can be read over a white wallpaper")
    func chromeContrast() {
        let window = ground(tints: [GlassEdge.windowTint])
        #expect(theme.chrome.textPrimary.contrast(against: window) >= 7)
        #expect(theme.chrome.textSecondary.contrast(against: window) >= 4.5)
        #expect(theme.chrome.textTertiary.contrast(against: window) >= 3)
    }

    @Test("There are sixteen terminal colours and a fixed-pitch font")
    @MainActor
    func terminalIsComplete() {
        BundledFonts.register()
        #expect(theme.terminal.ansi.count == 16)
        #expect(theme.terminal.font.isFixedPitch)
    }

    @Test("A malformed colour is grey, not a crash")
    func malformed() {
        #expect(ThemeColor(hex: "nope").red == 0.5)
        #expect(ThemeColor(hex: "#FF0000").red == 1)
    }
}
