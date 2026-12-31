import AppKit
import OcarinaTerminalContext
import SwiftUI

/// The window: tabs, terminal, and notes beside a chat. See `Glass`.
public struct OcarinaWindowView: View {
    /// Below this the terminal gets too narrow with both panels open.
    public static let minimumSize = CGSize(width: 760, height: 440)
    static let notesWidth: CGFloat = 250

    private let model: OcarinaModel

    /// Drives the usage card's countdown, whose finest unit is a minute.
    @State private var now = Date()
    private let clock = Timer.publish(every: 60, on: .main, in: .common).autoconnect()

    public init(model: OcarinaModel) { self.model = model }

    @Environment(\.theme) private var theme

    private var showsTabs: Bool { !model.tabs.isEmpty && model.preferences.showsTabs }

    public var body: some View {
        @Bindable var model = model
        VStack(spacing: 0) {
            if showsTabs, model.preferences.tabPlacement == .top {
                // Over the terminal, so a tab being dragged is not cut off.
                TabStripView(model: model, axis: .across).zIndex(1)
            }
            HStack(spacing: GlassEdge.gap) {
                if showsTabs, model.preferences.tabPlacement == .left {
                    TabStripView(model: model, axis: .down).zIndex(1)
                }
                // Over the terminal, not under it: the terminal keeps its
                // full height, and nothing in it is redrawn to make room.
                terminal.overlay(alignment: .bottom) {
                    if model.voice.phase != .idle, model.selectedSession != nil {
                        VoiceBar(model: model).padding(10)
                    }
                }
                if let chat = model.selectedChat, model.preferences.showsNotes {
                    VStack(spacing: 0) {
                        NotesPanelView(notes: model.notes, chat: chat, lastAsk: model.lastAsk)
                        Divider().overlay(theme.separator)
                        UsageCardView(usage: model.usage, now: now)
                    }
                    .frame(width: Self.notesWidth)
                    .glassPanel(theme, opacity: GlassEdge.notesTint)
                }
            }
            .padding(.leading, showsTabs && model.preferences.tabPlacement == .left ? 0 : GlassEdge.gap)
            .padding([.trailing, .bottom], GlassEdge.gap)
        }
        // Showing a panel resizes the terminal, and every frame of an animated
        // resize is a SIGWINCH the shell repaints through. So nothing slides.
        .transaction(value: model.preferences.showsTabs) { $0.animation = nil }
        .transaction(value: model.preferences.showsNotes) { $0.animation = nil }
        // Keeps the type readable over whatever the glass is in front of.
        .background(theme.chrome.bed.color.opacity(GlassEdge.windowTint).ignoresSafeArea())
        .overlay {
            if model.isSkillsVisible {
                ZStack {
                    Color.black.opacity(0.25)
                        .ignoresSafeArea()
                        .contentShape(.rect)
                        .onTapGesture { model.isSkillsVisible = false }
                    SkillsView(
                        home: model.skillHome,
                        shelf: model.skills,
                        startClaude: {
                            model.isSkillsVisible = false
                            model.startClaude()
                        },
                        // Typed, not run: it waits at the prompt.
                        askAgent: { model.typeAtPrompt($0) },
                        close: { model.isSkillsVisible = false }
                    )
                }
            }
        }
        .frame(minWidth: Self.minimumSize.width, minHeight: Self.minimumSize.height)
        .onAppear { model.start() }
        .onReceive(clock) { now = $0 }
        .onChange(of: model.selectedTab?.title, initial: true) { _, title in
            Self.mainWindow?.title = title ?? AppIdentity.product
        }
        .sheet(item: $model.pendingPaste) { reading in
            PasteReviewView(
                reading: reading,
                paste: { model.confirmPendingPaste() },
                cancel: { model.pendingPaste = nil }
            )
        }
        .sheet(isPresented: $model.isFeedbackVisible) {
            FeedbackView(
                openIssue: { model.openFeedbackIssue($0) },
                copy: { model.copyFeedback($0) },
                cancel: { model.isFeedbackVisible = false }
            )
        }
    }

    private var terminal: some View {
        ZStack {
            if let session = model.selectedSession {
                TerminalHostView(session: session)
                    .id(session.id)
                    .padding(.leading, 14)
                    // The scroller's lane.
                    .padding(.trailing, 6)
                    .padding(.vertical, 12)
            } else {
                EmptyStateView(
                    onNewTab: { model.newTab() },
                    onPickAgent: { model.start($0) },
                    onReopenSession: model.hasUnopenedSession ? { model.reopenLastSession() } : nil,
                    recents: model.recentProjects,
                    onOpenProject: { model.openProject($0) }
                )
            }
        }
        .overlay { if model.isDropTarget { DropZoneView() } }
        .overlay(alignment: .top) {
            VStack(spacing: 8) {
                // Said out here too, because the browser is a modal you close.
                if let notice = model.skills.notice {
                    SkillNoticeView(
                        notice: notice,
                        act: { model.skills.dismissNotice(); model.startClaude() },
                        dismiss: { model.skills.dismissNotice() }
                    )
                }
                if let code = model.selectedFailure, model.isErrorBannerVisible {
                    ErrorBannerView(
                        exitCode: code,
                        hasAgent: ErrorHelp.installedAgent() != nil,
                        explain: { model.explainLastFailure() },
                        dismiss: { model.isErrorBannerVisible = false }
                    )
                }
            }
            .padding(.top, 10)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .glassPanel(theme, opacity: GlassEdge.terminalTint)
    }

    // MARK: - What SwiftUI cannot reach

    private static var mainWindow: NSWindow? {
        NSApp?.windows.first { $0.identifier == windowIdentifier }
    }

    public static let windowIdentifier = NSUserInterfaceItemIdentifier("main")
}
