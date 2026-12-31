import SwiftUI

/// The app's name in the lettering of its icon. It holds still.
struct Wordmark: View {
    @Environment(\.theme) private var theme
    /// From one dot's centre to the next.
    let pitch: CGFloat

    static let letters = [
        [".###.", "#...#", "#...#", "#...#", "#...#", "#...#", ".###."], // O
        [".###.", "#...#", "#....", "#....", "#....", "#...#", ".###."], // C
        [".###.", "#...#", "#...#", "#####", "#...#", "#...#", "#...#"], // A
        ["####.", "#...#", "#...#", "####.", "#.#..", "#..#.", "#...#"], // R
        ["###", ".#.", ".#.", ".#.", ".#.", ".#.", "###"], // I
        ["#...#", "##..#", "#.#.#", "#..##", "#...#", "#...#", "#...#"], // N
        [".###.", "#...#", "#...#", "#####", "#...#", "#...#", "#...#"], // A
    ]
    private static let columns = letters.map { $0[0].count + 1 }.reduce(-1, +)

    var body: some View {
        Canvas { context, _ in
            // Small, the dots have to touch or the letters fall apart.
            let dot = pitch * (pitch < 3 ? 1 : 0.8)
            var lit = Path(), left = 0
            for letter in Self.letters {
                for (row, line) in letter.enumerated() {
                    for (column, mark) in line.enumerated() where mark == "#" {
                        lit.addEllipse(in: CGRect(
                            x: CGFloat(left + column) * pitch, y: CGFloat(row) * pitch, width: dot, height: dot
                        ))
                    }
                }
                left += letter[0].count + 1
            }
            context.fill(lit, with: .color(theme.chrome.textPrimary.color))
        }
        .frame(width: CGFloat(Self.columns) * pitch, height: 7 * pitch)
        .accessibilityElement()
        .accessibilityLabel("Ocarina")
        .accessibilityAddTraits(.isHeader)
    }
}
