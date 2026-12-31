import OcarinaTerminalContext
import SwiftUI

/// The tab's activity, as a single dot.
///
/// Colour is the whole signal — no glyphs, no labels — so a strip of twenty
/// tabs stays scannable. Idle is lit rather than grey: a tab waiting at a
/// prompt is open and ready, not switched off, and a strip of grey dots was
/// the reason none of them read as meaning anything.
struct StatusDot: View {
    @Environment(\.theme) private var theme
    let activity: TabActivity

    private var color: Color {
        switch activity {
        case .idle: theme.status.idle.color
        case .running: theme.status.running.color
        case .succeeded: theme.status.succeeded.color
        case .needsYou: theme.status.needsYou.color
        case .failed: theme.status.failed.color
        }
    }

    private var label: String {
        switch activity {
        case .idle: "Idle"
        case .running: "Working"
        case .succeeded: "Finished"
        case .needsYou: "Needs you"
        case let .failed(code): "Failed (exit \(code))"
        }
    }

    var body: some View {
        dot
            .frame(width: 9, height: 9)
            .help(label)
    }

    private var dot: some View {
        Circle().fill(color).frame(width: 7, height: 7)
    }
}
