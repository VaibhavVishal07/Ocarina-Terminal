import AppKit

/// The app's menu bar.
///
/// Ocarina had no main menu at all, which is why ⌘W did nothing. AppKit offers
/// a key equivalent to the main menu *before* it reaches the window or the
/// responder chain, so with no menu there was nothing to offer it to — and ⌘Q
/// had no home either. Hidden SwiftUI buttons carrying `.keyboardShortcut` are
/// not a substitute: they only ever see an event that gets as far as the view
/// hierarchy, which a terminal view holding first responder can swallow.
@MainActor
public final class MainMenuController: NSObject {
    public let menu = NSMenu()
    private let model: OcarinaModel

    public init(model: OcarinaModel) {
        self.model = model
        super.init()
        build()
    }

    private func build() {
        // Named from the bundle, so a test build says so in the one menu
        // that is always on screen.
        let app = AppIdentity.name
        menu.addItem(submenu(named: app, items: [
            item("About \(app)", #selector(showAbout)),
            .separator(),
            item("Settings\u{2026}", #selector(showSettings), ","),
            item("Share Feedback\u{2026}", #selector(showFeedback)),
            .separator(),
            chainItem("Hide \(app)", #selector(NSApplication.hide(_:)), "h"),
            .separator(),
            chainItem("Quit \(app)", #selector(NSApplication.terminate(_:)), "q")
        ]))

        menu.addItem(submenu(named: "File", items: [
            item("New Tab", #selector(newTab), "t"),
            item("Close Tab", #selector(closeTab), "w"),
            item("Pin Tab", #selector(togglePin), "d"),
            .separator(),
            item("Reopen Last Session", #selector(reopenLastSession))
        ]))

        // A terminal without ⌘C / ⌘V is not a terminal. These go to whatever
        // holds first responder — SwiftTerm implements them.
        menu.addItem(submenu(named: "Edit", items: [
            chainItem("Cut", #selector(NSText.cut(_:)), "x"),
            chainItem("Copy", #selector(NSText.copy(_:)), "c"),
            // Targeted, not chained: the point is to look at the text before
            // SwiftTerm ever sees it.
            item("Paste", #selector(pasteWithReview), "v"),
            chainItem("Select All", #selector(NSText.selectAll(_:)), "a"),
            .separator(),
            item("Speak", #selector(speak), " ", modifiers: [.command, .shift]),
            item("Save Selection to Notes", #selector(saveSelection), "s",
                 modifiers: [.command, .shift])
        ]))

        // Moving between sessions lives here rather than in a Window menu of
        // its own. Terminal.app and Safari keep tab navigation under Window —
        // but they also keep Minimize and Zoom there, and a Window menu
        // holding nothing but "Next Tab" is more surprising than no Window
        // menu at all.
        menu.addItem(submenu(named: "View", items: [
            item("Hide Tabs", #selector(toggleTabs), "s", modifiers: [.command, .control]),
            item("Hide Notes", #selector(toggleNotes), "0", modifiers: [.command, .option]),
            .separator(),
            item("Tabs on the Left", #selector(tabsLeft)),
            item("Tabs Across the Top", #selector(tabsTop)),
            .separator(),
            // ⇧⌘] and ⇧⌘[ — what Terminal.app, Safari and Chrome all use to
            // walk a row of tabs. They step through the column's own order,
            // not the order sessions were last used: a shortcut that moved you
            // through an order with no representation on screen is one you
            // cannot predict. See `OcarinaModel.selectNextTab`.
            item("Next Tab", #selector(nextSession), "]",
                 modifiers: [.command, .shift]),
            item("Previous Tab", #selector(previousSession), "[",
                 modifiers: [.command, .shift]),
            // Nine of them, in a submenu rather than nine rows in View. The
            // key equivalents work the same either way, and this is a list
            // nobody opens — it is here so ⌘4 has somewhere to be registered.
            goToSubmenu(),
            .separator(),
            item("Clear Terminal", #selector(clearTerminal), "k"),
            .separator(),
            item("Keep This Mac Awake", #selector(toggleSleepGuard)),
            item("Stay Awake with the Lid Closed", #selector(toggleLid))
        ]))
    }

    /// ⌘1 through ⌘9, by position in the column.
    ///
    /// Counting from one, and ⌘9 is the ninth rather than the last. Browsers
    /// make ⌘9 mean "the last one"; terminals do not, and this is a terminal —
    /// somebody who has learned that ⌘3 is the third tab should not find that
    /// the rule stops holding at nine.
    private func goToSubmenu() -> NSMenuItem {
        let holder = NSMenuItem(title: "Go to Tab", action: nil, keyEquivalent: "")
        let sub = NSMenu(title: "Go to Tab")
        for position in 1...9 {
            let row = item("Tab \(position)", #selector(goToSession(_:)), "\(position)")
            row.tag = position
            sub.addItem(row)
        }
        holder.submenu = sub
        return holder
    }

    private func submenu(named title: String, items: [NSMenuItem]) -> NSMenuItem {
        let holder = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        let submenu = NSMenu(title: title)
        items.forEach(submenu.addItem)
        holder.submenu = submenu
        return holder
    }

    /// An item this controller handles itself.
    private func item(
        _ title: String,
        _ action: Selector,
        _ key: String = "",
        modifiers: NSEvent.ModifierFlags = .command
    ) -> NSMenuItem {
        let menuItem = chainItem(title, action, key, modifiers: modifiers)
        menuItem.target = self
        return menuItem
    }

    /// An item with no target, so the action travels the responder chain to
    /// whatever holds first responder. The system commands and the editing
    /// commands both want this — SwiftTerm implements cut/copy/paste itself.
    private func chainItem(
        _ title: String,
        _ action: Selector,
        _ key: String = "",
        modifiers: NSEvent.ModifierFlags = .command
    ) -> NSMenuItem {
        let menuItem = NSMenuItem(title: title, action: action, keyEquivalent: key)
        menuItem.keyEquivalentModifierMask = modifiers
        return menuItem
    }

    // MARK: - Actions

    @objc private func newTab() { model.newTab() }


    @objc private func closeTab() {
        // ⌘W reaches here whichever window is in front.
        if let window = NSApp.keyWindow, window.identifier != OcarinaWindowView.windowIdentifier,
           !window.isSheet {
            return window.performClose(nil)
        }
        guard let tab = model.selectedTab, !tab.isPinned else { return }
        model.closeTab(tab.id)
    }

    @objc private func nextSession() { model.selectNextTab() }

    @objc private func previousSession() { model.selectPreviousTab() }

    @objc private func goToSession(_ sender: NSMenuItem) {
        model.selectTab(at: sender.tag)
    }

    @objc private func clearTerminal() { model.clearSelectedTerminal() }

    @objc private func showSettings() { model.showSettings() }

    @objc private func togglePin() {
        guard let tab = model.selectedTab else { return }
        model.setPinned(!tab.isPinned, for: tab.id)
    }

    @objc private func reopenLastSession() { model.reopenLastSession() }

    @objc private func saveSelection() { model.saveSelectionToNotes() }

    @objc private func speak() {
        model.voice.phase == .listening ? model.sendVoice() : model.startVoice()
    }

    @objc private func toggleTabs() { model.preferences.showsTabs.toggle() }

    @objc private func toggleNotes() { model.preferences.showsNotes.toggle() }

    @objc private func tabsLeft() { place(.left) }

    @objc private func tabsTop() { place(.top) }

    /// Asking where the tabs go is asking to see them.
    private func place(_ placement: Preferences.TabPlacement) {
        model.preferences.tabPlacement = placement
        model.preferences.showsTabs = true
    }

    @objc private func pasteWithReview() {
        // While a tab is being renamed the focused thing is a text field, and
        // the paste belongs to *it*. Routing everything to the terminal meant
        // ⌘V during a rename typed into the shell behind the field — the text
        // went somewhere the user was not looking. `TerminalView` is an
        // `NSView`, not an `NSTextView`, so this tells the two apart.
        if let window = NSApp.keyWindow, window.firstResponder is NSTextView {
            NSApp.sendAction(#selector(NSText.paste(_:)), to: nil, from: nil)
            return
        }
        model.requestPaste(NSPasteboard.general.string(forType: .string))
    }

    @objc private func toggleSleepGuard() { model.sleepGuard.isEnabled.toggle() }

    @objc private func toggleLid() { model.sleepGuard.coversClosedLid.toggle() }

    @objc private func showFeedback() { model.isFeedbackVisible = true }

    @objc private func showAbout() { NSApp.orderFrontStandardAboutPanel(nil) }
}

extension MainMenuController: NSMenuItemValidation {
    public func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        switch menuItem.action {
        case #selector(closeTab):
            if let window = NSApp.keyWindow, window.identifier != OcarinaWindowView.windowIdentifier,
               !window.isSheet { return true }
            // A pinned tab is one you asked to keep. Its own menu closes it.
            return model.selectedTab.map { !$0.isPinned } ?? false
        case #selector(togglePin):
            menuItem.title = model.selectedTab?.isPinned == true ? "Unpin Tab" : "Pin Tab"
            return model.selectedTab != nil
        case #selector(reopenLastSession):
            return model.hasUnopenedSession
        case #selector(saveSelection):
            return model.selectedChat != nil && model.selectedSession?.selectedText != nil
        case #selector(speak):
            menuItem.title = model.voice.phase == .listening ? "Send What I Said" : "Speak"
            return model.selectedSession != nil && model.voice.phase != .finishing
        case #selector(toggleTabs):
            menuItem.title = model.preferences.showsTabs ? "Hide Tabs" : "Show Tabs"
            return !model.tabs.isEmpty
        case #selector(toggleNotes):
            menuItem.title = model.preferences.showsNotes ? "Hide Notes" : "Show Notes"
            return model.isAgentSelected
        case #selector(tabsLeft):
            menuItem.state = model.preferences.tabPlacement == .left ? .on : .off
            return true
        case #selector(tabsTop):
            menuItem.state = model.preferences.tabPlacement == .top ? .on : .off
            return true
        case #selector(clearTerminal):
            return model.selectedTabID != nil
        // Greyed rather than absent. The pair only means anything with
        // somewhere to go, and a live "Next Tab" in a window holding one
        // session is a shortcut that answers by doing nothing.
        case #selector(nextSession), #selector(previousSession):
            return model.tabs.count > 1
        case #selector(goToSession(_:)):
            return menuItem.tag <= model.tabs.count
        case #selector(toggleSleepGuard):
            menuItem.state = model.sleepGuard.isHolding ? .on : .off
            return true
        case #selector(toggleLid):
            menuItem.state = model.sleepGuard.coversClosedLid && model.sleepGuard.isEnabled ? .on : .off
            return true
        default:
            return true
        }
    }
}
