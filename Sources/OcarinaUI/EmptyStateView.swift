import AppKit
import SwiftUI

/// The landing screen: shown when every tab has been closed, and on a first
/// launch with nothing installed. The name, the agents, a plain terminal, and
/// the folders you were last in.
struct EmptyStateView: View {
    let onNewTab: () -> Void
    /// Press a tool: open it if it is here, install it if it is not.
    let onPickAgent: (AgentTool) -> Void
    /// Set when last time's tabs were left closed.
    let onReopenSession: (() -> Void)?
    /// Newest first. Empty on a first run, and then the row is not drawn.
    let recents: [RecentProject]
    let onOpenProject: (RecentProject) -> Void

    @Environment(\.theme) private var theme
    /// Read when the screen appears rather than held from launch: this is
    /// where you land after closing the tab an install ran in.
    @State private var installed: Set<String> = []

    var body: some View {
        VStack(spacing: 0) {
            Wordmark(pitch: 5)
                .padding(.bottom, 14)
            Text(installed.isEmpty
                 ? "Choose an agent. If it isn’t installed, one click installs it."
                 : "Start an agent, or open a terminal.")
                .font(theme.uiFont(12))
                .foregroundStyle(theme.chrome.textSecondary.color)
                .padding(.top, 6)

            AgentDock(installed: installed, onPick: onPickAgent)
                .padding(.top, 32)

            HStack(spacing: 10) {
                Button("New Terminal", action: onNewTab)
                    .help("⌘T")
                if let onReopenSession {
                    Button("Reopen Last Session", action: onReopenSession)
                }
            }
            .controlSize(.large)
            .padding(.top, 32)

            if !recents.isEmpty {
                VStack(spacing: 6) {
                    Text("Recent folders")
                        .font(theme.uiFont(10.5))
                        .foregroundStyle(theme.chrome.textTertiary.color)
                    HStack(spacing: 4) {
                        ForEach(recents) { project in
                            Button(project.name) { onOpenProject(project) }
                                .buttonStyle(.accessoryBar)
                                .help(project.shortPath)
                        }
                    }
                }
                .padding(.top, 28)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear { installed = AgentCatalog.installedIDs() }
        // The install may have been done anywhere other than in here.
        .onReceive(NotificationCenter.default.publisher(
            for: NSApplication.didBecomeActiveNotification
        )) { _ in installed = AgentCatalog.installedIDs() }
    }
}
