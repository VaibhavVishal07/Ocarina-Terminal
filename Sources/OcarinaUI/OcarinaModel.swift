import AppKit
import Foundation
import OcarinaTerminalContext
import Observation

/// What the tab strip draws for one tab.
@MainActor
@Observable
public final class TabItem: Identifiable {
    public let id: UUID
    /// The title the naming layer settled on: a hand-typed one, or the word
    /// filter's reading of the prompt. On screen from the first poll.
    public var generatedTitle: String
    /// The text the title was made from: a prompt when a conversation named the
    /// tab, the command line when a running program did. Nil at a bare prompt.
    public var activeTask: String?
    /// Whether that text is something a person said to an agent.
    ///
    /// Only a prompt is worth rewriting. `npm run dev` is already the clearest
    /// form of itself, and putting a command line through a model that writes
    /// to-do items turns "Dev Server" into "Run the development server" — a
    /// worse name, bought with a subprocess and a slice of the allowance.
    public var isConversation = false
    /// `Claude Code · ~/Projects/checkout` — secondary everywhere.
    public var subtitle: String?
    /// What is running in the tab, for the icon. Nil at a bare prompt.
    public var processName: String?
    public var isManuallyNamed: Bool = false
    /// Busy, done, or failed — drawn as the status dot.
    public var activity: TabActivity = .idle
    /// This tab rang while you were somewhere else.
    ///
    /// Held on the tab rather than folded into `activity`, because the two
    /// come from different places and would fight: activity is rewritten from
    /// the naming service's stream every time the pty moves, and a ring set
    /// there would be gone on the next update. `OcarinaModel.reported` puts
    /// them together on the way out. See `TabActivity.needsYou`.
    public var needsAttention: Bool = false

    /// What the column should draw for this tab.
    ///
    /// The ring wins over what the pty is doing, and loses to a failure. This
    /// is the sidebar's version of `OcarinaModel.reported` — it has no
    /// transcript to consult, because none is read for a tab nobody is looking
    /// at, so what is left is the pty's own reading and whether this tab has
    /// asked for you.
    public var displayActivity: TabActivity {
        if case .failed = activity { return activity }
        return needsAttention ? .needsYou : activity
    }

    /// The folder this tab is working in, prettied for the column — "Ocarina",
    /// "Xstream Suite". Nil at a path that is not a project, which is where the
    /// old name stands in.
    ///
    /// Live rather than fixed at launch: a `cd` into another repo is a change
    /// of project, and the shell reports its directory on every prompt.
    public var project: String?
    /// Set when another open tab is in the same folder, so the column does not
    /// show the same word twice. See `OcarinaModel.renumberProjects`.
    public var projectOrdinal: Int?

    /// The title says what the tab is for: a conversation's own name, or the
    /// program running in it. See `TabContext.isNamedForWork`.
    public var isNamedForWork = false

    /// Kept at the front of the list, and left alone by ⌘W.
    public var isPinned = false

    /// The tab's name: what it is for, and the folder when nothing says.
    ///
    /// It was the folder alone for a while, because naming a tab after each
    /// prompt gave it a new name every time you asked for something. Neither
    /// held up: ten conversations started from one folder all had the same
    /// name with a number after it. A conversation's own title is what makes
    /// this work. The agent writes it knowing what the conversation is about,
    /// and it stays put.
    public var title: String {
        guard !isManuallyNamed, !isNamedForWork else { return generatedTitle }
        guard let project else { return generatedTitle }
        guard let ordinal = projectOrdinal else { return project }
        return "\(project) \(ordinal)"
    }

    /// The folder, for under the name, when the name is not already it.
    public var detail: String? {
        guard isManuallyNamed || isNamedForWork, project != title else { return nil }
        return project
    }

    /// An icon chosen by hand, which nothing automatic replaces.
    public var chosenIcon: String?
    /// The icon and label Claude picked for this title.
    public var style: TabStylist.Style?

    /// What to draw for this tab.
    public var symbol: String {
        if let chosenIcon { return chosenIcon }
        if let style { return style.icon }
        if let program = TabIcon.symbol(for: processName) { return program }
        return isConversation || conversation != nil ? "bubble.left" : "terminal"
    }

    /// The name for a tile, which has room for a word.
    public var shortTitle: String {
        isManuallyNamed ? title : style?.label ?? title
    }

    // MARK: What is kept between launches

    /// Files the notes of a chat with no conversation id of its own.
    var noteID = UUID().uuidString
    /// The Claude conversation in this tab, while there is one.
    var conversation: SavedSession.Conversation?
    /// The process that conversation was read from.
    @ObservationIgnored var conversationProcess: Int32?
    /// The conversation is to be resumed the first time the tab is looked at.
    @ObservationIgnored var awaitsResume = false
    /// The name it had last time, worn until the conversation is back.
    @ObservationIgnored var restoredTitle: String?
    /// Resuming takes a moment, and until then the shell is in front.
    @ObservationIgnored var resumingUntil: Date?

    init(id: UUID, title: String) {
        self.id = id
        self.generatedTitle = title
    }
}

/// Owns the open tabs and keeps their titles in step with what they are doing.
@MainActor
@Observable
public final class OcarinaModel {
    public private(set) var tabs: [TabItem] = []
    public var selectedTabID: UUID? {
        didSet {
            guard oldValue != selectedTabID else { return }
            resumeSelectedConversation()
            saveSession()
        }
    }
    public var isSkillsVisible = false

    /// Keeps the Mac awake while Ocarina is open. On by default.
    public let sleepGuard: SleepGuard

    @ObservationIgnored private var sessions: [UUID: TerminalSession] = [:]
    @ObservationIgnored private let namingService: TabNamingService
    @ObservationIgnored private var updateTask: Task<Void, Never>?

    /// Whether this app has ever been launched on this machine.
    ///
    /// One bit, and the only thing Ocarina remembers about you between
    /// launches that is not a theme or a tab. It decides whether launch opens
    /// a tab or leaves the landing screen up; see `opensTabAtLaunch`.
    private let defaults: UserDefaults

    /// How the window is arranged and what launch does.
    public let preferences: Preferences
    public let voice: VoiceInput
    /// Notes and checkpoints, per chat.
    public let notes: ChatNotes
    let sessionStore: SessionStore
    private let stylist = TabStylist()
    @ObservationIgnored private let settingsWindow = SettingsWindow()
    private static let hasLaunchedKey = "ocarina.hasLaunched"

    public var isFeedbackVisible = false

    /// Dismissed per failure, not for good: the next failing command shows it
    /// again, because the next one is a new thing the user does not understand.
    public var isErrorBannerVisible = true

    /// Whether Claude may be asked to pick icons yet: not until somebody types.
    ///
    /// It runs the `claude` binary, and a subprocess inherits the app's TCC
    /// identity. At launch that put a Photo Library prompt in Ocarina's name in
    /// front of someone who had only opened a terminal.
    @ObservationIgnored private(set) var stylingAllowed = false

    /// Set when a paste needs a word said about it first.
    public var pendingPaste: PasteInspector.Reading?

    /// ⌘V comes here rather than going straight to the emulator.
    ///
    /// Anything unremarkable is pasted with no ceremony — a terminal that
    /// interrupts every paste is one people learn to click through. Only
    /// multi-command or dangerous text stops for review.
    public func requestPaste(_ text: String?) {
        guard let text, !text.isEmpty else { return }
        let clean = PasteInspector.withoutTrailingNewline(text)
        let reading = PasteInspector.read(clean)
        if reading.needsReview { pendingPaste = reading } else { typeAtPrompt(clean) }
    }

    public func confirmPendingPaste() {
        guard let pending = pendingPaste else { return }
        pendingPaste = nil
        typeAtPrompt(pending.text)
    }
    /// What the transcript says, before Claude has renamed any of it.
    public private(set) var rawTasks: [AgentTask] = []

    // MARK: - Dropping

    /// A drag is over the terminal right now, so the panel can draw the target.
    ///
    /// This is all that is left of it. A chip under the prompt was built —
    /// thumbnail, name, and an × that took the path back off the line — and it
    /// was one thing too many: the path is already at the prompt, in the place
    /// you are about to press Return on, which makes a second widget saying the
    /// same thing furniture. The overlay stays because it is the part that
    /// teaches; the receipt was never needed.
    public private(set) var isDropTarget = false

    // MARK: - Usage

    /// What has gone through the limit window the selected agent is inside, or
    /// nil when the tab in front is not an agent at all.
    ///
    /// Nil is the common case and it is the one that matters: the card is
    /// about a conversation, and a shell at a prompt is not having one.
    public private(set) var usage: UsageWindow?

    @ObservationIgnored private let usageMeter = TokenUsageMeter()
    @ObservationIgnored private var usageRefresh: Task<Void, Never>?
    /// What the tab in front is doing, in the menu bar — for when Ocarina is
    /// not the window in front, which is the only time it is worth anything.
    /// The token figure it used to carry is back on its card; see
    /// `ActivityStatusItem`.
    @ObservationIgnored private let activityStatusItem = ActivityStatusItem()

    /// The few things worth interrupting you for, and only while you are
    /// somewhere else. See `Notifier`.
    public let notifier = Notifier()

    /// What has been installed, what is going in, and what is waiting for an
    /// agent. See `SkillShelf` for why a queue exists at all.
    public let skills = SkillShelf()

    /// Whether the tab in front is running a coding agent.
    ///
    /// Matched the way the tab icon matches: on the naming layer's
    /// `processName`, which is a provider's display name when one recognised
    /// the process and the raw executable otherwise, so "Claude Code" and
    /// "claude" both land.
    public var isAgentSelected: Bool {
        guard let name = selectedTab?.processName?.lowercased() else { return false }
        return Self.agentPrefixes.contains { name.hasPrefix($0) }
    }

    private static let agentPrefixes = ["claude", "codex", "gemini", "opencode"]

    public var selectedTab: TabItem? {
        selectedTabID.flatMap { id in tabs.first { $0.id == id } }
    }

    /// Where a skill would go for the agent in the selected tab, or nil if
    /// what is in that tab is not an agent.
    ///
    /// This decides whether the way in is drawn at all, and a shell has no
    /// answer to "install this where" — a browser offering to install into
    /// nowhere is worse than no browser.
    ///
    /// The foreground process straight off the monitor, and the tab's own name
    /// for it only as a fallback. They are usually the same string, and the
    /// difference is that one is ground truth read from the pty and the other
    /// has been through a naming engine that publishes on its own schedule and
    /// compares on what is *drawn*. For something that decides which directory
    /// in somebody's home gets written to, the pty is the honest source — and
    /// it is also the one that cannot be a tab-old when an agent starts inside
    /// a shell that was already open.
    public var skillHome: SkillHome? {
        // A foreground the poll has read is the answer whatever it says: "zsh"
        // means there is no agent here, not "ask somebody else". Falling
        // through on it put the row back on a tab whose agent had just exited,
        // because the tab's own name for the process had not caught up yet.
        // The fallback is for the gap before the first poll lands, and for
        // nothing else.
        if let selectedForeground { return SkillHome.forProcess(selectedForeground) }
        return SkillHome.forProcess(selectedTab?.processName)
    }

    /// What is at the front of the selected terminal, refreshed on the poll.
    public private(set) var selectedForeground: String?

    /// Stands in for the poll, which needs a live pty. Tests only.
    func noteForegroundForTesting(_ process: String?) { selectedForeground = process }

    /// Re-reads usage once a minute.
    ///
    /// Slower than the task panel's two seconds by a long way, and for a
    /// reason: a window is five hours long, the figure moves once per agent
    /// turn, and this read touches every project rather than one — it is the
    /// most expensive poll in the app.
    ///
    /// A minute is the finest reading the card can actually show. The
    /// countdown beside the meter is in minutes, and the meter itself is
    /// twenty lamps across five hours — one lamp is fifteen minutes, so
    /// polling faster than a minute redraws the same picture. It was fifteen
    /// seconds, which was four times the work for no visible difference.
    public func startWatchingUsage() {
        usageRefresh?.cancel()
        usageRefresh = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refreshUsage()
                try? await Task.sleep(for: .seconds(60))
            }
        }
    }

    private func refreshUsage() async {
        // A shell at a prompt is not having a conversation, so there is no
        // window to report. The menu bar still has something to say about it —
        // a build in a plain shell is exactly the case the item is for — so
        // this no longer takes the item down with it.
        usage = isAgentSelected ? await usageMeter.read() : nil
        refreshStatusItem()
    }

    /// The menu bar reading, rebuilt from whatever is true now.
    ///
    /// Called from everywhere a piece of it moves, because they move
    /// separately: the activity arrives on the naming service's stream, the
    /// list on the task poll and again when somebody clears it, the token
    /// figure on a fifteen-second timer, the selection when you change tabs,
    /// and the wording when somebody picks a theme. Cheap enough to call on
    /// any of them — it sets a tooltip and hands over a list the menu is only
    /// built from once somebody opens it.
    ///
    /// No tabs is nil, which takes the item out of the menu bar rather than
    /// leaving it there saying the all-clear about an app with nothing in it.
    private func refreshStatusItem() {
        activityStatusItem.update(ActivityStatusItem.Reading(
            activity: tabs.isEmpty ? nil : reportedActivity,
            task: selectedTab?.title,
            usage: usage
        ))
    }

    // MARK: - Recent projects

    /// Folders you have worked in, newest first, for the landing screen.
    ///
    /// Recomputed rather than stored: the list is only ever drawn when there
    /// is not a single tab open, so it is read about as often as a window is
    /// emptied, and each read is five `stat` calls.
    public var recentProjects: [RecentProject] {
        _ = recentsRevision
        return recents.recent()
    }

    @ObservationIgnored private var recents = RecentProjects()
    /// Bumped when the list changes, so the empty state redraws without
    /// waiting for something else to move.
    private var recentsRevision = 0

    /// Opens a terminal already in that folder.
    ///
    /// A terminal and nothing else, even when the folder remembers an agent.
    /// Which agent you used here last is worth *showing* — it tells you what
    /// this folder is for — and is not an instruction to start it: an app that
    /// launches Claude because you launched Claude last time has decided what
    /// you came to do.
    public func openProject(_ project: RecentProject) {
        newTab(workingDirectory: project.url)
    }

    /// Drops a folder from the list. The folder itself is not touched.
    public func forgetProject(_ project: RecentProject) {
        recents.forget(project.url)
        recentsRevision += 1
    }

    /// Notes where the selected session says it is, and what is in front of it.
    ///
    /// Called off the task poll, because that is already asking the pty what it
    /// is running and this is one property read on the end of it. The agent is
    /// only recorded when there is one — walking through a project in a plain
    /// shell is not evidence that you have stopped using Claude there.
    private func noteProject(foreground: String?) {
        // The recents list only. Naming the tab used to happen here too and no
        // longer does: this runs for the selected tab and reads OSC 7, and a
        // name that arrives only for zsh and only for the tab you are looking
        // at is not a name. `apply(_:)` does it for every tab, off the kernel.
        guard let reported = selectedSession?.reportedDirectory else { return }
        // The repository, not whichever folder inside it you happen to be in —
        // so the landing screen offers you `Ocarina Terminal` once rather than
        // a row for every directory you have walked through today.
        let directory = ProjectLocator.root(of: reported) ?? reported
        guard RecentProjects.isProject(directory) else { return }
        let agent = AgentTaskSource.isAgent(foreground) || AgentCatalog.all.contains {
            $0.executable == foreground?.lowercased()
        } ? foreground?.lowercased() : nil
        recents.note(directory, agent: agent)
        recentsRevision += 1
    }

    /// Two tabs in one folder would be two rows reading the same word, which
    /// is the one thing a column of project names must not do. The first keeps
    /// the bare name and the rest are numbered in the order they were opened —
    /// so a tab's name never changes because *another* tab appeared beside it,
    /// only because one before it went away.
    private func renumberProjects() { Self.renumber(tabs) }

    /// Moves a tab to a project, renumbering only when something changed.
    ///
    /// Nil clears it, which is the `cd ~` case: the home directory is not a
    /// project and a tab sitting in it must not keep wearing the name of the
    /// repository it left.
    private func applyProject(_ project: String?, to tab: TabItem) {
        guard tab.project != project else { return }
        tab.project = project
        renumberProjects()
    }

    /// The numbering itself, over a plain array, so it can be tested without a
    /// pty or a process tree.
    static func renumber(_ tabs: [TabItem]) {
        var seen: [String: Int] = [:]
        for tab in tabs {
            guard let project = tab.project else { tab.projectOrdinal = nil; continue }
            let count = (seen[project] ?? 0) + 1
            seen[project] = count
            tab.projectOrdinal = count > 1 ? count : nil
        }
    }

    @ObservationIgnored private let taskSource = AgentTaskSource()
    @ObservationIgnored private var taskRefresh: Task<Void, Never>?

    /// Re-reads the transcript on a timer.
    ///
    /// Polling rather than watching: the file is appended to constantly by a
    /// process we do not own, and a two-second read of one file costs less than
    /// keeping a file descriptor and a coalescing timer correct.
    public func startWatchingTasks() {
        taskRefresh?.cancel()
        taskRefresh = nil
        refreshTasks()
        taskRefresh = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2))
                guard !Task.isCancelled else { return }
                self?.pollTasksIfWatched()
            }
        }
    }

    /// The poll runs for whoever is listening.
    ///
    /// The status card reads it as well as the task panel, and the card is
    /// shown whenever an agent is selected — so this cannot stop dead on a
    /// hidden panel the way it once did.
    ///
    /// Runs for whoever is selected, which is now everyone.
    ///
    /// It used to skip a hidden panel, then skip everything but an agent tab.
    /// Both savings are gone and deliberately: the menu bar decides what it
    /// says about an agent from whether there is an unanswered ask, and the
    /// sidebar decides whether to offer skills at all from what this poll
    /// reads off the pty. A poll that stopped would leave both of them stuck
    /// on whatever was true when it did.
    ///
    /// What it costs when nothing is listening is a `snapshot()` and a `stat`
    /// every two seconds. The expensive half — parsing a transcript that can
    /// be tens of megabytes — is still skipped by the signature check and by
    /// `agentInForeground`, which is where the cost always was.
    private func pollTasksIfWatched() {
        refreshTasks()
        saveSession()
        ticks += 1
        if ticks % 5 == 0 { saveScreens() }
        pollOneBackgroundTab()
        refreshStyles()
    }

    /// Notes which conversation one tab that is not in front is holding, so all
    /// of them can be resumed next launch. One per tick, so ten sessions cost
    /// what one does.
    private func pollOneBackgroundTab() {
        let others = tabs.filter { $0.id != selectedTabID }
        guard !others.isEmpty else { return }
        backgroundCursor = (backgroundCursor + 1) % others.count
        let id = others[backgroundCursor].id
        guard let monitor = session(for: id)?.monitor else { return }
        Task { [weak self] in
            let snapshot = await monitor.snapshot()
            self?.noteConversation(snapshot, in: id)
        }
    }

    /// Somebody typed. Names may now cost a subprocess.
    private func noteUserInput() {
        // Typing into the tab settles it too, for the case where it rang while
        // it was already in front of you and you never had to switch.
        clearBell(selectedTabID)
        guard !stylingAllowed else { return }
        stylingAllowed = true
        // The transcript is usually already read and unchanged, and
        // `refreshTasks` skips an unchanged one — so without this the better
        // names would wait on the next agent turn rather than the next poll.
        lastTaskSignature = nil
        // Every tab already has a prompt by now; none of them were allowed to
        // be asked about until this moment.
    }


    /// Reads the transcript off the main thread.
    ///
    /// This is what made opening the panel jerky. A transcript is a JSONL file
    /// that grows all session — 32MB on the machine this was found on — and
    /// parsing it took the better part of half a second, on the main actor, at
    /// the exact moment the panel was animating in. The window simply stopped.
    /// It then repeated every two seconds for as long as the panel was open.
    ///
    /// Now: a `stat` on the main thread, the parse on a background one, and
    /// nothing at all when the file has not changed since the last look.
    private func refreshTasks() {
        guard let session = selectedSession else {
            rawTasks = []
            selectedForeground = nil
            return
        }

        let directory = session.currentDirectory
        let monitor = session.monitor
        let source = taskSource
        // Which tab asked. Every step below can suspend, and a tab switch in
        // the middle of one is exactly the case this is here for: a read that
        // comes back for a tab you have already left must not be applied.
        let asking = selectedTabID

        Task { [weak self] in
            // When the agent in *this* tab started, which is what picks its
            // conversation out of the several a project can have open — and
            // whether there is an agent in front of this tab at all. A shell
            // opened while another tab works has no conversation of its own,
            // and used to be handed that tab's.
            let snapshot = await monitor?.snapshot()
            let startedAt = snapshot?.foregroundProcessStartTime
            let processID = snapshot?.foregroundProcessID
            let agentInForeground = AgentTaskSource.isAgent(snapshot?.foregroundProcessName)

            guard let self, self.selectedTabID == asking else { return }
            if let snapshot, let asking { self.noteConversation(snapshot, in: asking) }
            // Recorded whatever else this poll decides. It is what the skills
            // row is drawn from, and a `snapshot()` is a couple of calls into
            // libproc — cheap enough to take on every poll rather than to
            // arrange a second one for.
            let wasHome = self.skillHome
            self.selectedForeground = snapshot?.foregroundProcessName
            // Where this tab actually is, which is not where it was started:
            // the shell reports it on every prompt, so a `cd` into a project
            // is what puts that project on the landing screen.
            self.noteProject(foreground: snapshot?.foregroundProcessName)
            // An agent has just appeared in front of this tab. Anything asked
            // for while there was nowhere to put it goes in now — which is the
            // whole promise the browser makes when it takes a press on a plain
            // shell. Only on the edge, so a poll that finds the same agent it
            // found two seconds ago does not rescan the directory.
            if let home = self.skillHome, wasHome?.directory != home.directory {
                self.skills.drain(into: home)
            }
            let signature = await Task.detached {
                source.signature(
                    for: directory, startedAt: startedAt, processID: processID,
                    agentInForeground: agentInForeground
                )
            }.value

            guard self.selectedTabID == asking else { return }
            guard signature != self.lastTaskSignature || self.rawTasks.isEmpty else { return }
            self.lastTaskSignature = signature

            let read = await Task.detached {
                source.tasks(
                    for: directory, startedAt: startedAt, processID: processID,
                    agentInForeground: agentInForeground
                )
            }.value
            guard self.selectedTabID == asking else { return }
            self.apply(read)
        }
    }

    private func apply(_ read: [AgentTask]) {
        rawTasks = read
        refreshStatusItem()
    }

    @ObservationIgnored private var lastTaskSignature: String?
    /// Where the rotation is up to. One tab per tick, so ten sessions cost one
    /// `snapshot()` and one `stat` every two seconds between them — not ten.
    @ObservationIgnored private var backgroundCursor = 0
    @ObservationIgnored private var ticks = 0

    /// Opens a prefilled issue in the browser. No mail app, no address, no key
    /// in the binary — the repository is public and the report is a URL.
    public func openFeedbackIssue(_ message: String) {
        isFeedbackVisible = false
        guard !message.isEmpty, let url = FeedbackReport.issueURL(for: message) else { return }
        NSWorkspace.shared.open(url)
    }

    /// The same report on the clipboard, for whoever would rather not open an
    /// account to say a button is broken.
    public func copyFeedback(_ message: String) {
        guard !message.isEmpty else { return }
        let report = FeedbackReport.body(
            message,
            version: FeedbackReport.version,
            system: FeedbackReport.system
        )
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(report, forType: .string)
    }

    /// Types text into the selected tab without running it. Every path that
    /// puts a command in front of the user ends here, and none of them press
    /// Return.
    public func typeAtPrompt(_ text: String) {
        selectedSession?.type(text)
    }

    /// Starts an agent from the first-run board.
    ///
    /// Installed, it opens. Missing, it installs. One press either way, because
    /// the difference between those two is a distinction the person on this
    /// screen has no way to make yet — they pressed "Claude Code" and what they
    /// meant was "give me Claude Code".
    ///
    /// Always a fresh tab. The board only appears with nothing open, but a
    /// command sent into a tab that is already running something is a command
    /// typed into that program rather than at a prompt, and that is a bad way
    /// to find out this method exists.
    public func start(_ tool: AgentTool) {
        let command = AgentCatalog.isInstalled(tool) ? tool.executable : tool.install
        let tab = newTab()
        sessions[tab.id]?.runWhenReady(command)
    }

    /// Opens Claude Code, or installs it: the one press that fixes "no agent".
    public func startClaude() { start(AgentCatalog.claude) }

    public var selectedActivity: TabActivity? {
        selectedTabID.flatMap { id in tabs.first { $0.id == id }?.activity }
    }

    /// What the menu bar says: the same thing the tab's own dot says.
    public var reportedActivity: TabActivity? { selectedTab?.displayActivity }

    /// A tab rang. Recorded on the tab, not on the session, because the
    /// question it answers — "which of these wants me" — is one you ask of the
    /// column.
    ///
    /// A ring in the tab you are already looking at is not news: you are here,
    /// you can see the prompt. It only becomes a state worth carrying when it
    /// happened somewhere you are not.
    private func noteBell(from id: UUID) {
        guard id != selectedTabID, let tab = tabs.first(where: { $0.id == id }) else { return }
        tab.needsAttention = true
        refreshStatusItem()
        notifier.say(.needsYou, about: tab.title, id: tab.id)
    }

    /// Clears the mark on a tab you have now looked at.
    private func clearBell(_ id: UUID?) {
        guard let id, let tab = tabs.first(where: { $0.id == id }), tab.needsAttention
        else { return }
        tab.needsAttention = false
    }


    /// The exit code of the selected tab's last command, when it failed.
    public var selectedFailure: Int? {
        guard let id = selectedTabID,
              let tab = tabs.first(where: { $0.id == id }),
              case let .failed(code) = tab.activity
        else { return nil }
        return code
    }

    /// Hands the failure to whichever agent is installed, or installs one.
    public func explainLastFailure() {
        guard let session = selectedSession else { return }
        guard let command = ErrorHelp.command(explaining: session.recentOutput()) else {
            return startClaude()
        }
        typeAtPrompt(command)
    }

    public init(
        namingService: TabNamingService = TabNamingService(),
        sleepGuard: SleepGuard? = nil,
        defaults: UserDefaults = .standard,
        notes: ChatNotes = ChatNotes(),
        sessionStore: SessionStore = SessionStore()
    ) {
        self.defaults = defaults
        self.preferences = Preferences(defaults: defaults)
        self.sessionStore = sessionStore
        self.notes = notes
        self.voice = VoiceInput(defaults: defaults)
        self.namingService = namingService
        self.sleepGuard = sleepGuard ?? SleepGuard(defaults: defaults)
        observeTitleChanges()
    }


    public func session(for id: UUID) -> TerminalSession? { sessions[id] }

    public var selectedSession: TerminalSession? {
        selectedTabID.flatMap { sessions[$0] }
    }

    // MARK: - Speaking

    /// The tab that was in front when the speaking began. The words go there,
    /// whatever is in front by the time they are ready.
    @ObservationIgnored private var voiceTarget: (id: UUID, isAgent: Bool)?
    @ObservationIgnored private var voiceKeys: Any?

    public func startVoice() {
        guard let tab = selectedTab, let session = selectedSession, !voice.isBusy else { return }
        voiceTarget = (tab.id, isAgentSelected)
        // Asked for from the menu or the keyboard, it has to be seen to work.
        preferences.showsVoice = true
        listenForVoiceKeys()
        let context = Self.spokenNames(tabs: tabs, folder: session.currentDirectory)
        Task { await voice.start(context: context) }
    }

    /// To an agent, sent. To a shell, typed and left at the prompt: a misheard
    /// sentence must not run as a command.
    public func sendVoice() {
        guard let target = voiceTarget else { return }
        Task {
            guard let said = await voice.finish(), let session = sessions[target.id] else { return }
            session.type(said)
            guard target.isAgent else { return }
            // On its own, or the agent takes it for part of a paste.
            try? await Task.sleep(for: .milliseconds(150))
            session.send(text: "\r")
        }
    }

    /// Return and Escape belong to the voice bar while it is listening.
    private func listenForVoiceKeys() {
        guard voiceKeys == nil else { return }
        voiceKeys = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let code = event.keyCode
            let isTaken = MainActor.assumeIsolated { self?.voiceTook(key: code) ?? false }
            return isTaken ? nil : event
        }
    }

    private func voiceTook(key: UInt16) -> Bool {
        guard voice.isBusy else { return false }
        switch key {
        case 36, 76: if voice.phase == .listening { sendVoice() }
        case 53: voice.cancel()
        default: return false
        }
        return true
    }

    /// Names a recogniser would not otherwise know.
    static func spokenNames(tabs: [TabItem], folder: URL) -> [String] {
        let files = ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [])
            .filter { !$0.hasPrefix(".") }.sorted().prefix(40)
        let known = ["Claude", "Claude Code", "Codex", "Gemini", "Ocarina", "Figma", "GitHub", "npm", "README"]
        var seen = Set<String>()
        return (known + tabs.flatMap { [$0.project, $0.title].compactMap { $0 } } + files)
            .filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    // MARK: - Tabs

    /// A new tab opens where the last one was.
    ///
    /// It used to open in the home directory, which is what a shell does with
    /// no instruction — and it is the wrong thing twice. Every other terminal
    /// on this machine opens a new tab beside the one you are in, because the
    /// reason you pressed ⌘T is almost always the thing you are already doing.
    ///
    /// And it broke the tab's name. A tab is called after the project it is
    /// working in; the home directory is not a project, so a tab opened there
    /// had nothing to be called and fell back to naming itself after whatever
    /// command happened to be running — the behaviour the project name was
    /// brought in to replace. Every tab opened with ⌘T looked like the change
    /// had not landed.
    ///
    /// `currentDirectory` rather than `workingDirectory`: the first is where
    /// the tab is *now*, which is where you have `cd`-ed to, and the second is
    /// only where it started.
    @discardableResult
    public func newTab(workingDirectory: URL? = nil, selecting: Bool = true) -> TabItem {
        let inherited = workingDirectory ?? selectedSession?.currentDirectory
        let session = TerminalSession(workingDirectory: inherited)
        session.onInput = { [weak self] in self?.noteUserInput() }
        session.onDragStateChange = { [weak self] isOver in self?.isDropTarget = isOver }
        session.onBell = { [weak self] in self?.noteBell(from: session.id) }
        session.apply(.dark)
        sessions[session.id] = session

        // Before any activity, a tab is named for where it is.
        let directory = inherited ?? FileManager.default.homeDirectoryForCurrentUser
        let fallback = TitleFormatter.humanize(directory.lastPathComponent)
            ?? directory.lastPathComponent
        let tab = TabItem(id: session.id, title: fallback)
        // Named before anything has happened in it. The naming poll will say
        // the same thing two seconds later, but the column must never show a
        // row waiting for that — and it is the project the tab opens *into*,
        // so a terminal opened at `~/Ocarina-Terminal/Sources` says the
        // repository from its first frame rather than saying `Sources`.
        tab.project = ProjectLocator.projectName(for: directory)
        tabs.append(tab)
        renumberProjects()
        if selecting {
            selectedTabID = tab.id
            noteVisit(tab.id)
        }

        if let monitor = session.monitor {
            Task { await namingService.attach(monitor) }
        }
        // At once rather than on the next poll. What is at the front of this
        // terminal is what decides whether the sidebar offers skills, and two
        // seconds of a row that should be there and is not reads as a feature
        // that does not work.
        if selecting { refreshTasks() }
        return tab
    }

    public func closeTab(_ id: UUID) {
        // Where it sat, so the selection has a neighbour to fall back to. Read
        // before the removal, and nil for an id that is no longer in the list —
        // closing the same tab twice must not move the selection off the tab
        // that inherited it.
        guard let index = tabs.firstIndex(where: { $0.id == id }) else { return }
        let surviving = tabs.filter { $0.id != id }

        // **The selection moves first.** Everything below tears the session
        // down, and `selectedSession` is `selectedTabID` looked up in
        // `sessions` — so between dropping the session and choosing the next
        // tab there was a moment with tabs still on screen and no session
        // selected. The window draws its landing board in exactly that case,
        // so closing one of several tabs flashed the empty state on the way to
        // the neighbour. Nothing was wrong with where it landed; it was what
        // you saw getting there.
        if selectedTabID == id {
            // Back to the tab you came from, not the one next to it in the
            // column. The column is ordered by when a session was made and the
            // two you are moving between are rarely neighbours in it — closing
            // the one you just opened should put you back where you were.
            let previous = visitOrder.first { candidate in
                candidate != id && surviving.contains { $0.id == candidate }
            }
            // A tab never visited leaves nothing to go back to: take its
            // neighbour, so a fresh window with three untouched tabs still
            // behaves.
            let neighbour = surviving.isEmpty
                ? nil
                : surviving[min(index, surviving.count - 1)].id
            selectedTabID = previous ?? neighbour
            if let landed = selectedTabID { noteVisit(landed) }
        }

        tabs = surviving
        sessions[id]?.close()
        sessions[id] = nil
        renumberProjects()
        visitOrder.removeAll { $0 == id }
        Task { await namingService.detach(tabID: id) }

        // The last tab going takes the right-hand column with it, and the
        // column is drawn from this — left set, it would have been a usage
        // card for a conversation that is no longer on screen.
        if tabs.isEmpty {
            usage = nil
            rawTasks = []
            lastTaskSignature = nil
        }
        refreshStatusItem()
        saveSession()
    }

    /// Tabs in the order they were last looked at, so closing one goes back to
    /// the one before it.
    @ObservationIgnored private var visitOrder: [UUID] = []

    private func noteVisit(_ id: UUID) {
        visitOrder.removeAll { $0 == id }
        visitOrder.insert(id, at: 0)
    }

    // MARK: - Moving between sessions

    /// The next session down the column, wrapping at the end.
    ///
    /// The column's order, not the visit order. Next and previous are a way of
    /// walking a list you can see, and a pair of shortcuts that moved you
    /// through an order with no representation on screen would be a pair you
    /// could not predict. Recency belongs to the palette, where the order is
    /// drawn.
    public func selectNextTab() { step(by: 1) }

    public func selectPreviousTab() { step(by: -1) }

    private func step(by offset: Int) {
        guard tabs.count > 1 else { return }
        let here = selectedTabID.flatMap { id in tabs.firstIndex { $0.id == id } } ?? 0
        // Wrapping, because the column is a ring you cycle rather than a list
        // you run off the end of — and stopping at the last tab makes the
        // shortcut feel broken exactly when you are moving fastest.
        let next = (here + offset + tabs.count) % tabs.count
        selectTab(tabs[next].id)
    }

    /// The nth session in the column, counting from one.
    ///
    /// Out of range does nothing rather than clamping to the last: ⌘7 with
    /// four tabs open is a slip, and landing on the fourth would be a silent
    /// answer to a question that was not asked.
    public func selectTab(at position: Int) {
        guard position >= 1, position <= tabs.count else { return }
        selectTab(tabs[position - 1].id)
    }

    /// Wipes the selected terminal, screen and scrollback both.
    public func clearSelectedTerminal() { selectedSession?.clearScreen() }

    public func selectTab(_ id: UUID) {
        guard id != selectedTabID else { return }
        selectedTabID = id
        noteVisit(id)
        // Looking at it is the answer to it. Anything else — a button, a
        // dismiss — would be a second thing to do after the thing you already
        // did.
        clearBell(id)

        // The list belongs to the tab, so it goes with the tab — at once, not
        // on the next poll. Leaving it up meant switching tabs showed the tab
        // you had just left: its tasks stood there for a beat, blanked, and
        // were replaced by the new tab's. A panel that shows the wrong list
        // and then corrects itself is worse than one that shows nothing for a
        // moment, because you cannot tell which of the two you are reading.
        rawTasks = []
        lastTaskSignature = nil
        refreshTasks()
        // Without this the usage card outlives the tab it belonged to for up
        // to a poll: switch from an agent to a shell and it sat there for
        // fifteen seconds, reporting a conversation that is no longer on
        // screen.
        Task { await refreshUsage() }
    }

    // MARK: - Naming

    /// Whether launch opens a tab, or leaves the landing screen up.
    ///
    /// Only on the very first launch, and only with nothing installed. That
    /// screen is the whole answer to "I just installed this, now what", and a
    /// tab opened on top of it hides the answer behind a blinking prompt —
    /// which is the screen this app exists in order not to be.
    ///
    /// Once, though, and not once per launch. Somebody who has decided to use
    /// Ocarina as a plain terminal and never install an agent has made a
    /// choice, and meeting them with the same pitch every morning is not
    /// helping them, it is nagging. The landing screen is still one \u{2318}W away
    /// whenever they want it.
    nonisolated static func opensTabAtLaunch(isFirstLaunch: Bool, installed: Set<String>) -> Bool {
        !(isFirstLaunch && installed.isEmpty)
    }

    public func start() {
        Task { await namingService.start() }
        sleepGuard.start()
        // Before anything is opened. The count on the sidebar's Skills row is
        // read from this, and a row that says nothing until you have opened
        // the browser once is a row that is wrong on every launch.
        skills.refresh()
        let firstLaunch = !defaults.bool(forKey: Self.hasLaunchedKey)
        defaults.set(true, forKey: Self.hasLaunchedKey)
        let saved = sessionStore.load()
        if tabs.isEmpty { restore(saved) }
        if tabs.allSatisfy({ $0.isPinned }), !(preferences.restoresSession && !tabs.isEmpty),
           Self.opensTabAtLaunch(isFirstLaunch: firstLaunch, installed: AgentCatalog.installedIDs()) {
            newTab()
        }
        isRecordingSession = true
        refreshStyles()
        startWatchingTasks()
        startWatchingUsage()
        // The autosave follows every change; this catches the last few seconds.
        NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.saveScreens()
                self?.saveSession(isQuitting: true)
                self?.sleepGuard.stop()
            }
        }
    }

    /// A hand-typed name wins and stops automatic naming for that tab.
    public func rename(_ id: UUID, to title: String) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let tab = tabs.first(where: { $0.id == id }) else { return }
        guard !trimmed.isEmpty else { return }
        tab.generatedTitle = trimmed
        tab.isManuallyNamed = true
        Task { await namingService.setManualTitle(trimmed, for: id) }
        saveSession()
    }

    public func resumeAutomaticNaming(for id: UUID) {
        tabs.first(where: { $0.id == id })?.isManuallyNamed = false
        Task { await namingService.resumeAutomaticNaming(for: id) }
    }

    private func observeTitleChanges() {
        updateTask = Task { [namingService] in
            for await context in await namingService.updates() {
                await MainActor.run { self.apply(context) }
            }
        }
    }

    private func apply(_ context: TabContext) {
        guard let tab = tabs.first(where: { $0.id == context.tabID }) else { return }
        // The tab's name, and the one thing here that is read from the kernel
        // rather than from the shell.
        //
        // It used to come off `noteProject`, which is fed by OSC 7 and runs on
        // the selected tab only — so a tab was named for its project when the
        // shell was zsh, when it had sourced our snippet, and when you were
        // looking at that tab. Three conditions on the name in the column. The
        // naming poll already asks every pty where it is, every two seconds, by
        // asking the kernel; this is that answer arriving.
        applyProject(context.projectTitle, to: tab)
        // And the folder itself, which is how everything else finds this tab's
        // work — the transcript, the history, the cleared line. See
        // `TerminalSession.currentDirectory`.
        if let directory = context.workingDirectory {
            sessions[context.tabID]?.observedDirectory = directory
        }
        tab.activeTask = context.activeTask
        // A restored tab keeps the name it had until something better turns up:
        // its conversation has not been reopened yet.
        if context.isNamedForWork || tab.restoredTitle == nil {
            tab.generatedTitle = context.displayTitle
            tab.isNamedForWork = context.isNamedForWork
            tab.restoredTitle = nil
        }
        tab.isConversation = context.contextSource == .llmSession
        tab.subtitle = context.subtitle
        tab.processName = context.processName

        // A fresh failure brings the banner back even if the last one was
        // dismissed: dismissing means "I have read this one", not "stop telling
        // me when things break".
        if case .failed = context.activity, tab.activity != context.activity {
            isErrorBannerVisible = true
        }
        // On the edge, not on every poll. This handler runs whenever the pty
        // moves, and a notification that fired for as long as a state was true
        // rather than at the moment it became true would be the noise the
        // feature exists to remove.
        let changed = tab.activity != context.activity
        tab.activity = context.activity
        if changed, let moment = Notifier.Moment.worthSaying(context.activity) {
            notifier.say(moment, about: tab.title, id: tab.id)
        }
        tab.isManuallyNamed = !context.isAutoNamingEnabled
        saveSession()
        // The menu bar's whole subject. This is the only place the activity
        // changes, so it is the only place that has to say so.
        refreshStatusItem()
    }

    // MARK: - Pinning

    /// Pinned tabs sit together at the front, in the order they were pinned.
    public func setPinned(_ isPinned: Bool, for id: UUID) {
        guard let tab = tabs.first(where: { $0.id == id }), tab.isPinned != isPinned else { return }
        move(id, toPinned: isPinned, at: isPinned ? .max : 0)
    }

    /// Puts a tab at a place among the pinned tabs or among the rest, counted
    /// without itself.
    public func move(_ id: UUID, toPinned isPinned: Bool, at index: Int) {
        guard let tab = tabs.first(where: { $0.id == id }) else { return }
        var reordered = tabs.filter { $0.id != id }
        let pinned = reordered.filter(\.isPinned).count
        let place = isPinned
            ? min(max(index, 0), pinned)
            : pinned + min(max(index, 0), reordered.count - pinned)
        tab.isPinned = isPinned
        reordered.insert(tab, at: place)
        tabs = reordered
        renumberProjects()
        saveSession()
    }

    /// One place along within its own group, for the menu.
    public func shift(_ id: UUID, by offset: Int) {
        guard canShift(id, by: offset), let tab = tabs.first(where: { $0.id == id }),
              let place = tabs.filter({ $0.isPinned == tab.isPinned }).firstIndex(where: { $0.id == id })
        else { return }
        move(id, toPinned: tab.isPinned, at: place + offset)
    }

    public func canShift(_ id: UUID, by offset: Int) -> Bool {
        guard let tab = tabs.first(where: { $0.id == id }) else { return false }
        let group = tabs.filter { $0.isPinned == tab.isPinned }
        guard let place = group.firstIndex(where: { $0.id == id }) else { return false }
        return group.indices.contains(place + offset)
    }

    // MARK: - Icons

    /// Nil goes back to the automatic one.
    public func setIcon(_ symbol: String?, for id: UUID) {
        tabs.first { $0.id == id }?.chosenIcon = symbol
        saveSession()
    }

    /// Gives each conversation the icon Claude picked for its title, and asks
    /// about the ones it has not seen. Asking waits for the first keystroke,
    /// for the reason in `stylingAllowed`.
    private func refreshStyles() {
        let named = tabs.filter { $0.isNamedForWork && ($0.isConversation || $0.conversation != nil) }
        for tab in tabs {
            let style = named.contains { $0.id == tab.id } ? stylist.style(for: tab.generatedTitle) : nil
            if tab.style != style { tab.style = style }
        }
        if stylingAllowed { stylist.request(named.map(\.generatedTitle)) }
    }

    // MARK: - Notes

    /// Files the notes for the chat in front, or nil when there isn't one.
    public var selectedChat: String? {
        guard isAgentSelected, let tab = selectedTab else { return nil }
        return Self.chat(for: tab)
    }

    static func chat(for tab: TabItem) -> String {
        if let conversation = tab.conversation { return conversation.id }
        let agent = agentPrefixes.first { tab.processName?.lowercased().hasPrefix($0) == true }
        return "tab-\(tab.noteID)-\(agent ?? "chat")"
    }

    /// The last thing asked in this chat, in the words it was asked in.
    public var lastAsk: String? { rawTasks.last?.prompt }

    /// Saves what is selected in the terminal as a note on this chat.
    public func saveSelectionToNotes() {
        guard let chat = selectedChat, let text = selectedSession?.selectedText else { return }
        notes.add(text, as: .note, to: chat)
        preferences.showsNotes = true
    }

    public func showSettings() { settingsWindow.show(self) }

    // MARK: - The session, between launches

    /// Off until launch has finished with the saved session, or the first tab
    /// opened would overwrite the list before it was read.
    @ObservationIgnored private var isRecordingSession = false
    @ObservationIgnored private var lastSaved: SavedSession?
    /// Last time's tabs, when launch did not open them.
    public private(set) var hasUnopenedSession = false
    @ObservationIgnored private var unopened = SavedSession()

    /// Reopens what launch left closed.
    public func reopenLastSession() {
        guard hasUnopenedSession else { return }
        let session = unopened
        unopened = SavedSession()
        hasUnopenedSession = false
        open(session)
    }

    private func restore(_ saved: SavedSession) {
        // A crash or a power cut is not a quit. Nobody chose to put those tabs
        // away, so they come back whatever launch is set to do.
        guard !preferences.restoresSession && saved.endedCleanly else { return open(saved) }
        // Pinned tabs come back whatever launch is set to do.
        open(SavedSession(tabs: saved.tabs.filter(\.isPinned)))
        unopened = SavedSession(tabs: saved.tabs.filter { !$0.isPinned })
        hasUnopenedSession = !unopened.tabs.isEmpty
    }

    private func open(_ session: SavedSession) {
        let opened = session.tabs.map(reopen)
        guard !opened.isEmpty else { return }
        let front = session.selected.flatMap { opened.indices.contains($0) ? opened[$0] : nil }
        selectTab((front ?? opened[0]).id)
    }

    private func reopen(_ saved: SavedSession.Tab) -> TabItem {
        let conversation = saved.conversation.flatMap { found in
            LiveClaudeSession.canResume(
                id: found.id, directory: URL(fileURLWithPath: found.directory, isDirectory: true)
            ) ? found : nil
        }
        // From the conversation's own folder, which is where it resumes.
        let directory = URL(
            fileURLWithPath: conversation?.directory ?? saved.directory, isDirectory: true
        )
        let exists = (try? directory.checkResourceIsReachable()) == true
        let tab = newTab(
            workingDirectory: exists ? directory : FileManager.default.homeDirectoryForCurrentUser,
            selecting: false
        )
        tab.noteID = saved.noteID
        if conversation == nil, let screen = sessionStore.screen(for: saved.noteID) {
            sessions[tab.id]?.showEarlier(screen.text, from: screen.savedAt)
        }
        tab.conversation = exists ? conversation : nil
        tab.awaitsResume = tab.conversation != nil
        if let name = saved.name {
            rename(tab.id, to: name)
        } else if tab.awaitsResume, let title = saved.title {
            tab.generatedTitle = title
            tab.isNamedForWork = true
            tab.restoredTitle = title
        }
        tab.chosenIcon = saved.icon
        if saved.isPinned { setPinned(true, for: tab.id) }
        return tab
    }

    /// Picks the conversation up again, the first time its tab is in front.
    /// Resuming every tab at launch would start a dozen agents at once.
    private func resumeSelectedConversation() {
        guard let tab = selectedTab, tab.awaitsResume, let conversation = tab.conversation
        else { return }
        tab.awaitsResume = false
        tab.resumingUntil = Date().addingTimeInterval(30)
        sessions[tab.id]?.runWhenReady("claude --resume \(conversation.id)", quietly: true)
    }

    /// Keeps the tab's conversation in step with what is running in it.
    private func noteConversation(_ snapshot: TerminalSessionSnapshot, in id: UUID) {
        guard let tab = tabs.first(where: { $0.id == id }),
              let process = snapshot.foregroundProcessName?.lowercased()
        else { return }

        guard process == "claude" else {
            if tab.awaitsResume || (tab.resumingUntil ?? .distantPast) > Date() { return }
            tab.conversation = nil
            tab.conversationProcess = nil
            // It never came back, so the tab is only a shell in a folder.
            tab.restoredTitle = nil
            return saveSession()
        }

        guard let live = LiveClaudeSession.read(processID: snapshot.foregroundProcessID) else {
            // Not readable this time. The same process is still in the same
            // conversation; a different one is not known to be.
            if tab.conversationProcess != snapshot.foregroundProcessID, tab.resumingUntil == nil {
                tab.conversation = nil
            }
            return
        }
        tab.resumingUntil = nil
        tab.conversationProcess = live.processID
        guard tab.conversation?.id != live.id else { return }
        let before = Self.chat(for: tab)
        let wasUnfiled = tab.conversation == nil
        tab.conversation = SavedSession.Conversation(id: live.id, directory: live.directory.path)
        if wasUnfiled { notes.move(from: before, to: live.id) }
        saveSession()
    }

    /// Writes down what is on each plain terminal that has drawn something since
    /// last time. A conversation keeps its own history.
    private func saveScreens() {
        guard isRecordingSession else { return }
        for tab in tabs where tab.conversation == nil {
            guard let terminal = sessions[tab.id], terminal.hasUnsavedOutput,
                  !terminal.isAsRestored else { continue }
            terminal.hasUnsavedOutput = false
            sessionStore.saveScreen(terminal.screenText, for: tab.noteID)
        }
    }

    /// Writes the open tabs down, when they have changed.
    private func saveSession(isQuitting: Bool = false) {
        guard isRecordingSession else { return }
        var session = SavedSession(
            tabs: tabs.compactMap { tab in
                guard let terminal = sessions[tab.id] else { return nil }
                return SavedSession.Tab(
                    directory: terminal.currentDirectory.path,
                    name: tab.isManuallyNamed ? tab.generatedTitle : nil,
                    title: tab.isNamedForWork ? tab.generatedTitle : nil,
                    isPinned: tab.isPinned,
                    icon: tab.chosenIcon,
                    conversation: tab.conversation,
                    noteID: tab.noteID
                )
            },
            selected: selectedTabID.flatMap { id in tabs.firstIndex { $0.id == id } }
        )
        session.endedCleanly = isQuitting
        guard session != lastSaved else { return }
        lastSaved = session
        sessionStore.save(session, keeping: unopened.tabs)
    }

    deinit {
        updateTask?.cancel()
    }
}
