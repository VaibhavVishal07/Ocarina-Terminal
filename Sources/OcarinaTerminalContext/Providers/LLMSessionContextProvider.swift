import Foundation

/// Shared behaviour for every terminal-based coding agent.
///
/// The concrete providers below differ only in which binaries they claim and
/// where their session metadata lives — which is the point: adding OpenCode or
/// the next agent is a few lines, not a new code path.
public struct LLMSessionContextProvider: TerminalContextProvider, Sendable {
    public let identifier: String
    /// Shown as secondary information, e.g. `Claude Code · ~/Projects/checkout`.
    public let displayName: String
    public let executableNames: Set<String>
    public let transcripts: any LLMTranscriptSource

    /// The agent's own title for the conversation. Clear of the transcript's by
    /// more than the engine's margin, so it replaces a guess when it arrives.
    public var ownTitleConfidence: Double = 1
    /// A task read from session metadata is the strongest signal available.
    public var transcriptConfidence: Double = 0.85
    /// A title the agent set itself via OSC is weaker but still task-shaped.
    public var escapeSequenceConfidence: Double = 0.55

    public init(
        identifier: String,
        displayName: String,
        executableNames: Set<String>,
        transcripts: any LLMTranscriptSource
    ) {
        self.identifier = identifier
        self.displayName = displayName
        self.executableNames = executableNames
        self.transcripts = transcripts
    }

    public func canHandle(_ session: TerminalSessionSnapshot) -> Bool {
        guard let process = session.foregroundProcessName?.lowercased() else { return false }
        return executableNames.contains(process)
    }

    public func observe(_ session: TerminalSessionSnapshot) async -> ContextObservation? {
        let query = TranscriptQuery(
            workingDirectory: session.workingDirectory,
            sessionStartedAt: session.foregroundProcessStartTime,
            processID: session.foregroundProcessID
        )
        // What the agent calls the conversation itself. It has read the whole
        // thing and we have read one line of it, so its title is used as it
        // stands rather than put through the word filter.
        if let own = await transcripts.conversationTitle(for: query) {
            var observation = ContextObservation(
                title: own.title,
                activeTask: own.title,
                source: .llmSession,
                confidence: ownTitleConfidence,
                processName: displayName,
                projectName: session.projectName,
                workingDirectory: session.workingDirectory,
                continuityID: "\(identifier):\(own.sessionID)"
            )
            observation.isCertain = true
            return observation
        }

        if let reading = await transcripts.latestPrompts(for: query) {
            // The opening ask, which is what the conversation is *for*, and
            // the one thing about it that never changes. Walking forward from
            // it covers an opener with no subject in it — "hey", "look at
            // this" — without ever reaching for the latest aside.
            for prompt in reading.prompts {
                guard let title = TitleFormatter.title(fromNaturalLanguage: prompt) else { continue }
                var observation = ContextObservation(
                    title: title,
                    activeTask: prompt,
                    source: .llmSession,
                    confidence: transcriptConfidence,
                    processName: displayName,
                    projectName: session.projectName,
                    workingDirectory: session.workingDirectory,
                    continuityID: "\(identifier):\(reading.sessionID)"
                )
                observation.isCertain = reading.isCertain
                return observation
            }
        }

        // Fall back to a title the tool set for itself, if it is not just the
        // tool's own name.
        if let osc = session.escapeSequenceTitle,
           !isGeneric(osc),
           let title = TitleFormatter.title(fromNaturalLanguage: osc) {
            return ContextObservation(
                title: title,
                activeTask: osc,
                source: .llmSession,
                confidence: escapeSequenceConfidence,
                processName: displayName,
                projectName: session.projectName,
                workingDirectory: session.workingDirectory
            )
        }

        // Nothing task-shaped to say. Staying silent leaves the tab on its
        // project name, which beats twenty tabs all reading `Claude`.
        return nil
    }

    /// The dot, from the transcript rather than from the byte stream.
    ///
    /// A coding agent holds the foreground from launch to quit and redraws
    /// itself while it waits — the input box, the status line, the cursor — so
    /// the monitor's "something drew recently" test is true for the whole life
    /// of the tab. A tab that had just finished a job sat there blinking
    /// *working* indefinitely, which is the one thing the dot exists to tell
    /// you apart.
    ///
    /// `end_turn` is the agent saying it has stopped. It does not promise the
    /// work was any good — the same caveat `AgentTaskSource` carries about the
    /// word "finished" — but "the agent has stopped and is waiting for you" is
    /// exactly what the green dot claims.
    ///
    /// Claude's own word comes before the transcript, which only ever shows an
    /// ask without an answer: one that failed looks the same as one in progress.
    public func activity(_ session: TerminalSessionSnapshot) async -> TabActivity? {
        if let live = LiveClaudeSession.read(processID: session.foregroundProcessID)?.activity {
            return live
        }
        let query = TranscriptQuery(
            workingDirectory: session.workingDirectory,
            sessionStartedAt: session.foregroundProcessStartTime,
            processID: session.foregroundProcessID
        )
        guard let awaiting = await transcripts.isAwaitingUser(for: query) else { return nil }
        return awaiting ? .succeeded : .running
    }

    public func displayName(forProcess process: String) -> String? {
        executableNames.contains(process.lowercased()) ? displayName : nil
    }

    private func isGeneric(_ title: String) -> Bool {
        let normalized = title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if normalized.isEmpty { return true }
        if executableNames.contains(normalized) { return true }
        return normalized == displayName.lowercased()
    }
}

public extension LLMSessionContextProvider {
    /// Claude Code — reads `~/.claude/projects/<slug>/*.jsonl`.
    static func claude(transcripts: (any LLMTranscriptSource)? = nil) -> Self {
        LLMSessionContextProvider(
            identifier: "claude",
            displayName: "Claude Code",
            executableNames: ["claude"],
            transcripts: transcripts ?? ClaudeTranscriptSource()
        )
    }

    /// Codex — reads `~/.codex/sessions/**/rollout-*.jsonl`.
    static func codex(transcripts: (any LLMTranscriptSource)? = nil) -> Self {
        LLMSessionContextProvider(
            identifier: "codex",
            displayName: "Codex",
            executableNames: ["codex"],
            transcripts: transcripts ?? CodexTranscriptSource()
        )
    }

    /// Gemini CLI. Its on-disk session format has not been verified, so this
    /// runs on OSC titles only until someone confirms the layout.
    static func gemini(transcripts: (any LLMTranscriptSource)? = nil) -> Self {
        LLMSessionContextProvider(
            identifier: "gemini",
            displayName: "Gemini CLI",
            executableNames: ["gemini"],
            transcripts: transcripts ?? UnavailableTranscriptSource()
        )
    }

    /// OpenCode. Same caveat as Gemini.
    static func openCode(transcripts: (any LLMTranscriptSource)? = nil) -> Self {
        LLMSessionContextProvider(
            identifier: "opencode",
            displayName: "OpenCode",
            executableNames: ["opencode"],
            transcripts: transcripts ?? UnavailableTranscriptSource()
        )
    }
}
