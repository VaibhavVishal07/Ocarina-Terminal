import AppKit
import OcarinaTerminalContext

/// What the agent in front of you is doing, in the menu bar beside the Wi-Fi.
///
/// This slot used to hold the token figure, and the two swapped places. The
/// token reading is a question you ask once an hour and it belongs on a card
/// you can look at deliberately, which is where it is again. Whether the thing
/// you asked for is still going is a question you have *while you are looking
/// at something else* — a browser, a design tool, someone else's screen — and
/// the menu bar is the only surface Ocarina owns that is visible from there.
///
/// It replaced a drop out of the notch that said the same thing by taking over
/// the most valuable strip of screen on the Mac for three and a half seconds.
/// A status item says it for as long as it is true and costs nobody a frame of
/// what they were doing.
///
/// What it shows is a system symbol and one or two words in the menu bar's own
/// font, still in every state. The longer line is on the tooltip.
@MainActor
public final class ActivityStatusItem: NSObject, NSMenuDelegate {
    private var item: NSStatusItem?
    /// The last thing we were told, kept because the menu is built from it on
    /// the way open rather than rebuilt every time the reading is refreshed.
    private var reading: Reading?
    public override init() { super.init() }

    /// Everything the item needs, resolved by the caller.
    ///
    /// A struct rather than six arguments because all six change together —
    /// the state, what it is about, and the theme saying it are one reading of
    /// one moment, and an update that took them separately could draw a
    /// Matrix sentence about a task from the tab before last.
    public struct Reading: Equatable {
        /// Nil takes the item out of the menu bar: there is no tab open, so
        /// there is nothing true to say and a menu bar item that says nothing
        /// is the most expensive furniture on the Mac.
        public let activity: TabActivity?
        /// What is being worked on, already summarised. Nil is fine — it only
        /// ever adds detail to a line that reads without it.
        ///
        /// This is the *tooltip's* copy of the task. A tooltip is one line and
        /// has room for one, and the one worth naming there is the one the
        /// face is about. The menu underneath has room for the list.
        public let task: String?
        /// The token window, for the menu underneath. The figure left this
        /// button when the card took it back; it stays one click away rather
        /// than being deleted, because a menu costs nothing until it is opened.
        public let usage: UsageWindow?
        public init(
            activity: TabActivity?,
            task: String?,
            usage: UsageWindow?
        ) {
            self.activity = activity
            self.task = task
            self.usage = usage
        }
    }

    public func update(_ reading: Reading) {
        guard let activity = reading.activity else {
            if let item { NSStatusBar.system.removeStatusItem(item) }
            item = nil
            // Forgotten, not merely hidden: the next item to go up compares
            // its line against this, and a stale one would leave the new item
            // in the menu bar with no title at all.
            self.reading = nil
            return
        }

        let item = self.item ?? make()
        self.item = item

        self.reading = reading

        let words = Self.tooltip(for: activity, reading: reading)
        item.button?.toolTip = words
        item.button?.setAccessibilityLabel(words)
        item.button?.title = Self.title(for: activity)
        item.button?.image = Self.symbol(for: activity)
    }

    /// Built on the way open, not held.
    ///
    /// The reading behind it is refreshed every fifteen seconds and the menu
    /// carries a countdown that has to be right when it is read — so assigning
    /// a freshly built `NSMenu` on each refresh would either show a stale
    /// countdown or swap the menu out from under somebody who has it open.
    /// This is the delegate AppKit provides for exactly that.
    public func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        guard let reading, let activity = reading.activity else { return }
        menu.addItem(Self.row(Self.title(for: activity)))
        if let task = reading.task { menu.addItem(Self.row(task)) }

        guard let usage = reading.usage else { return }
        menu.addItem(.separator())
        menu.addItem(Self.row("\(usage.tokens.formatted()) tokens used"))
        menu.addItem(Self.row("Window opened \(ClockTime.string(from: usage.startedAt))"))
        menu.addItem(Self.row("Resets at \(ClockTime.string(from: usage.resetsAt)), in \(Self.countdown(to: usage.resetsAt, from: Date()))"))
        menu.addItem(.separator())
        // Said out loud rather than left for someone to assume. A meter that
        // looks like it knows the allowance, and does not, is worse than one
        // that admits it.
        menu.addItem(Self.row("Tokens remaining are not shown: nothing on"))
        menu.addItem(Self.row("this Mac records the size of the allowance."))
    }

    // MARK: - The words

    /// What the item says when it is asked — on hover, and to VoiceOver.
    ///
    /// Not the theme's line, and this is the one place that difference is
    /// worth the extra function. The menu bar is the only surface Ocarina
    /// owns that is read from *outside* Ocarina — no window, no icon, no
    /// context — and the two things somebody glancing up wants from it are
    /// which app is talking and what it is doing. A theme being arch there
    /// costs them both: Steel used to put "Under load" in the menu bar, which
    /// reads as a warning about the Mac rather than a report about a build.
    ///
    /// The words are the app's, in the same form for every theme. The
    /// register is not lost — it is one click down, in `menuNeedsUpdate`,
    /// where you have already pressed something belonging to Ocarina and know
    /// whose voice you are reading.
    ///
    /// They answer the question somebody actually has up here, which is not
    /// "what state is this in" but "is the thing I asked for still going, and
    /// is it waiting on me". They were the state's own names for a release —
    /// Working, Idle, Done — and each was a label for a value in an enum
    /// rather than an answer.
    ///
    /// Sentence case, and set in whatever font is asking. It was uppercase in
    /// the app's 5x7 alphabet for as long as it was painted on a board, which
    /// is a constraint the board imposed and not one the words ever had: a
    /// grid with no descenders wants capitals, and VoiceOver does not.
    ///
    /// The app's name is not in front of them, because `tooltip(for:reading:)`
    /// puts it there once and these are what follows the dash.
    ///
    /// - **Still going** — your ask has not come back yet.
    /// - **Back to you** — the agent stopped and it is your move. Not "done":
    ///   the agent stopping does not mean it managed what you asked, and the
    ///   word up here has to be one this can support.
    /// - **Ready** — nothing has been asked in this tab yet.
    /// - **Stopped (n)** — it exited, and here is the number. The face cannot
    ///   draw a number; this is where the number lives.
    nonisolated static func title(for activity: TabActivity) -> String {
        switch activity {
        case .idle: "Ready"
        case .running: "Still going"
        case .succeeded: "Back to you"
        // Not "Needs input", which reads as a form. This is the one state that
        // is about *you* rather than about the run, and the words up here are
        // meant to answer "is it waiting on me" in a glance.
        case .needsYou: "Needs you"
        // Same rule as `line`: the code is appended here, not written by a
        // theme, so a failure in the menu bar always carries its number.
        case let .failed(code): "Stopped (\(code))"
        }
    }

    /// The state as a picture. A plain circle for an agent that has stopped,
    /// not a tick: stopping is not the same as having managed what you asked.
    nonisolated static func symbolName(for activity: TabActivity) -> String {
        switch activity {
        case .idle: "terminal"
        case .running: "ellipsis.circle"
        case .succeeded: "circle"
        case .needsYou: "exclamationmark.circle"
        case .failed: "xmark.circle"
        }
    }

    private static func symbol(for activity: TabActivity) -> NSImage? {
        let image = NSImage(systemSymbolName: symbolName(for: activity), accessibilityDescription: nil)
        // Tinted by the menu bar, like every other item in it.
        image?.isTemplate = true
        return image
    }

    /// The long form, for the tooltip and the accessibility label — the
    /// sentence the face is the short version of, with the task named when
    /// there is one.
    ///
    /// It names the app because this is the one surface Ocarina owns that is
    /// read from outside Ocarina, and a picture of a face has nothing to say
    /// whose it is. That was true of the board too; the board answered it by
    /// being drawn in the app's own alphabet, which a face cannot do.
    nonisolated static func tooltip(for activity: TabActivity, reading: Reading) -> String {
        let line = title(for: activity)
        guard let task = reading.task, !task.isEmpty else { return "Ocarina — \(line)" }
        return "Ocarina — \(line): \(task)"
    }

    // MARK: - The list

    private func make() -> NSStatusItem {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.imagePosition = .imageLeading
        // Empty, and filled by `menuNeedsUpdate` on the way open.
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        return item
    }

    private static func row(_ text: String) -> NSMenuItem {
        let item = NSMenuItem(title: text, action: nil, keyEquivalent: "")
        item.isEnabled = false
        return item
    }

    nonisolated static func countdown(to date: Date, from now: Date) -> String {
        let seconds = max(0, date.timeIntervalSince(now))
        let hours = Int(seconds) / 3600
        let minutes = (Int(seconds) % 3600) / 60
        return hours > 0 ? "\(hours)h \(minutes)m" : "\(minutes)m"
    }
}
