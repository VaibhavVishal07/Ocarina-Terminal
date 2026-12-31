import AppKit
import SwiftUI

/// The window is one sheet of glass. The tabs sit straight on it, and the
/// terminal and the notes are panels floating in it.
extension View {
    /// A small raised thing on the glass: a tile, a chip, a sheet.
    ///
    /// Liquid Glass where the system has it. Before macOS 26 it is a material
    /// with a lit edge, which is the same idea without the refraction.
    @ViewBuilder
    func glass(cornerRadius: CGFloat, tint: Color? = nil, isInteractive: Bool = false) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        if #available(macOS 26, *) {
            glassEffect(.regular.tint(tint).interactive(isInteractive), in: shape)
        } else {
            background {
                shape.fill(.ultraThinMaterial)
                    .overlay { if let tint { shape.fill(tint) } }
                    .overlay { shape.strokeBorder(GlassEdge.light, lineWidth: 1) }
            }
        }
    }

    /// One of the window's panels: a tint over the window's own blur, rather
    /// than a second blur on top of the first.
    func glassPanel(_ theme: Theme, opacity: Double) -> some View {
        let shape = RoundedRectangle(cornerRadius: GlassEdge.panelCorner, style: .continuous)
        return background(theme.chrome.bed.color.opacity(opacity))
            .clipShape(shape)
            .overlay { shape.strokeBorder(GlassEdge.light, lineWidth: 1).allowsHitTesting(false) }
            .shadow(color: .black.opacity(0.28), radius: 10, y: 3)
    }
}

enum GlassEdge {
    /// How dark the glass is: the window itself, then the panes on it. The
    /// terminal is the darkest, being the pane you read all day.
    static let windowTint = 0.46
    static let notesTint = 0.34
    static let terminalTint = 0.62
    static let panelCorner: CGFloat = 12
    static let gap: CGFloat = 8
    /// Brighter along the top, where light catches a pane.
    static let light = LinearGradient(
        colors: [.white.opacity(0.26), .white.opacity(0.07)],
        startPoint: .top, endPoint: .bottom
    )
}
