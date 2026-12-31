import OcarinaTerminalContext
import SwiftUI

/// What the agent in front has spent, and when its five-hour window refreshes.
///
/// Used, never left: nothing on the machine records the size of the allowance.
struct UsageLine: View {
    @Environment(\.theme) private var theme
    let usage: UsageWindow

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "gauge.with.needle").font(.system(size: 12)).frame(width: 16)
            Text("\(Self.compact(usage.tokens)) tokens").font(theme.uiFont(12))
            Spacer(minLength: 4)
            Label(ClockTime.string(from: usage.resetsAt), systemImage: "arrow.clockwise")
                .labelStyle(.titleAndIcon)
                .font(theme.uiFont(11))
                .foregroundStyle(theme.chrome.textTertiary.color)
        }
        .monospacedDigit()
        .foregroundStyle(theme.chrome.textSecondary.color)
        .padding(.horizontal, 12)
        .frame(height: 34)
        .help("Tokens used in this five-hour window. It refreshes at \(ClockTime.string(from: usage.resetsAt)).")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(Self.compact(usage.tokens)) tokens used, refreshes at \(ClockTime.string(from: usage.resetsAt))")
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


/// Every clock time the app shows: "4:35 PM".
enum ClockTime {
    private static let formatter: DateFormatter = {
        let formatter = DateFormatter()
        // Fixed, or a Mac set to a 24-hour clock rewrites `h:mm a`.
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "h:mm a"
        return formatter
    }()

    static func string(from date: Date) -> String { formatter.string(from: date) }

    /// The time for today, with the day for anything older.
    static func stamp(_ date: Date) -> String {
        guard !Calendar.current.isDateInToday(date) else { return string(from: date) }
        return date.formatted(.dateTime.day().month(.abbreviated)) + ", " + string(from: date)
    }
}
