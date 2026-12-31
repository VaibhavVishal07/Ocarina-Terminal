import OcarinaTerminalContext
import SwiftUI

/// The small card under the task panel: what this agent has spent, and how
/// long the window it is spending from has left to run.
///
/// It says *used*, not *left*, and that is not a hedge — see the note on
/// `TokenUsageSource`. Nothing on the machine records the size of the
/// allowance, and the only way to find out would be to spend the user's own
/// credentials on a request they did not make.
struct UsageCardView: View {
    @Environment(\.theme) private var theme
    /// Nil until something has been spent. A five-hour window only exists
    /// once there is a request in it, so the first minutes of a session have
    /// no window to report — and the card used to answer that by not being
    /// drawn, which left the panel beside the terminal ending in a blank.
    /// It has an empty state now; see `nothingYet`.
    let usage: UsageWindow?
    /// Passed in rather than read from the clock, so the countdown ticks with
    /// the view's own timer and the card is trivially previewable.
    let now: Date
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            if let usage {
                spent(usage)
            } else {
                nothingYet
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .help(helpText)
    }

    /// The card with a window behind it: what has been spent, and when the
    /// window comes back.
    ///
    /// ## Why there is no percentage
    ///
    /// A card like this wants to say *67% used* with a bar under it, the way
    /// every other usage meter does, and this one cannot. **Nothing on the
    /// machine records the size of the allowance.** The transcript Claude Code
    /// writes carries `message.usage` — input, output, cache — and no limit, no
    /// tier ceiling, no reset quota. `/usage` inside Claude Code asks the API
    /// live and never writes the answer down.
    ///
    /// Several denominators were tried here and all of them were inventions: a
    /// high-water mark of your own history, a plan you declare in a picker, a
    /// ratio against the clock. Each produced a confident number that looked
    /// like the one people wanted and was not it. **A wrapper does not get to
    /// make up the figure the thing it wraps declines to give.**
    ///
    /// So: what was spent, which is true, and when the window resets, which is
    /// also true. The meter measures the window's own five hours — time, not
    /// tokens — and the hairline says these are two readings rather than one
    /// sentence.
    @ViewBuilder
    private func spent(_ usage: UsageWindow) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Text(Self.compact(usage.tokens))
                    .font(theme.uiFont(17, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(theme.chrome.textPrimary.color)
                Text("tokens")
                    .font(theme.uiFont(10.5, weight: .medium))
                    .foregroundStyle(theme.chrome.textTertiary.color)
                Spacer(minLength: 4)
                Text(countdown(to: usage.resetsAt) + " left")
                    .font(theme.uiFont(10.5, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(theme.chrome.textTertiary.color)
            }

            WindowBar(elapsed: usage.elapsedFraction(at: now))

            HStack(spacing: 8) {
                Text("Refreshes at")
                    .font(theme.uiFont(10.5, weight: .medium))
                    .foregroundStyle(theme.chrome.textTertiary.color)
                Spacer(minLength: 4)
                Text(ClockTime.string(from: usage.resetsAt))
                    .font(theme.uiFont(10.5, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(theme.chrome.textSecondary.color)
            }
        }
    }

    /// The card with nothing behind it yet, saying so in words: a bare zero
    /// cannot be told apart from a meter that has broken.
    private var nothingYet: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("No tokens used yet")
                .font(theme.uiFont(12))
                .foregroundStyle(theme.chrome.textSecondary.color)
            Text("Counting starts with this agent’s first request.")
                .font(theme.uiFont(10.5))
                .foregroundStyle(theme.chrome.textTertiary.color)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func countdown(to resetsAt: Date) -> String {
        let seconds = max(0, resetsAt.timeIntervalSince(now))
        guard seconds > 0 else { return "ended" }
        let hours = Int(seconds) / 3600
        let minutes = (Int(seconds) % 3600) / 60
        return hours > 0 ? "\(hours)h \(minutes)m" : "\(minutes)m"
    }

    private var helpText: String {
        guard let usage else {
            return """
            Nothing has been spent yet, so there is no five-hour window to \
            report. One opens on this agent's first request.
            """
        }
        return """
        Tokens this agent has sent and received in the five-hour window that \
        opened at \(ClockTime.string(from: usage.startedAt)), which resets at \
        \(ClockTime.string(from: usage.resetsAt)). Ocarina cannot show how \
        much is left: nothing written to disk says how big the allowance is.
        """
    }

    /// 1_432_000 -> "1.4M". A card this size cannot hold a grouped integer, and
    /// the exact figure is not what anybody reads it for.
    static func compact(_ tokens: Int) -> String {
        switch tokens {
        case ..<1_000:
            return "\(tokens)"
        case ..<1_000_000:
            let thousands = Double(tokens) / 1_000
            return thousands < 10
                ? String(format: "%.1fK", thousands)
                : "\(Int(thousands.rounded()))K"
        default:
            return String(format: "%.1fM", Double(tokens) / 1_000_000)
        }
    }
}

/// How far through the five-hour window you are.
///
/// **Time, not tokens**, which is why the card has no percentage: see
/// `UsageCardView.spent(_:)`.
struct WindowBar: View {
    @Environment(\.theme) private var theme
    /// 0 at the top of the window, 1 at the end of it.
    var elapsed: Double

    var body: some View {
        let reading = min(max(elapsed, 0), 1)
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(theme.chrome.border.color.opacity(0.12))
                // Never thinner than the capsule is tall: an open window that
                // draws nothing looks like a meter that failed to read.
                Capsule()
                    .fill(theme.chrome.textSecondary.color)
                    .frame(width: max(reading > 0 ? 4 : 0, geometry.size.width * reading))
            }
        }
        .frame(height: 4)
        .accessibilityElement()
        .accessibilityLabel("\(Int((reading * 100).rounded())) per cent through this window")
    }
}
