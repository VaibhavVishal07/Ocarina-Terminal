import Foundation

/// The conversation a running `claude` process is in, as Claude Code records it.
///
/// Claude writes `~/.claude/sessions/<pid>.json` for every process it has open:
/// which conversation, in which folder, and what it has decided to call it.
/// That settles by lookup what the transcript search can only infer from file
/// dates, and two agents open in one folder are where the inference goes wrong.
///
/// Older versions do not write the file. Everything that reads this treats nil
/// as "not known" and falls back to what it did before.
public struct LiveClaudeSession: Sendable, Equatable {
    public let processID: Int32
    public let id: String
    public let directory: URL
    /// The conversation's own title: "Ocarina repo feedback". Nil until Claude
    /// has written one, and nil for the placeholder it derives from the folder.
    public let title: String?
    /// What Claude says it is doing. Nil when it does not say.
    public let activity: TabActivity?

    public init(processID: Int32, id: String, directory: URL, title: String?, activity: TabActivity? = nil) {
        self.processID = processID
        self.id = id
        self.directory = directory
        self.title = title
        self.activity = activity
    }

    public static var defaultRoot: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".claude", isDirectory: true)
    }

    public static func read(processID: Int32?, root: URL = defaultRoot) -> LiveClaudeSession? {
        guard let processID else { return nil }
        let file = root.appendingPathComponent("sessions/\(processID).json")
        guard let data = try? Data(contentsOf: file),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let id = object["sessionId"] as? String,
              // The id ends up on a command line, so it has to be an id.
              UUID(uuidString: id) != nil,
              let cwd = object["cwd"] as? String
        else { return nil }

        var title: String?
        if object["nameSource"] as? String != "derived",
           let name = (object["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
           !name.isEmpty {
            title = name
        }
        return LiveClaudeSession(
            processID: processID,
            id: id,
            directory: URL(fileURLWithPath: cwd, isDirectory: true),
            title: title,
            activity: activity(status: object["status"] as? String)
        )
    }

    /// `shell` is a background command still going after Claude has answered:
    /// the turn is over and it is yours.
    static func activity(status: String?) -> TabActivity? {
        switch status {
        case "busy": .running
        case "waiting": .needsYou
        case "idle", "shell": .succeeded
        default: nil
        }
    }

    /// Where the conversation is written. It may not exist yet: a session
    /// writes its file on the first prompt rather than at launch.
    public static func transcript(id: String, directory: URL, root: URL = defaultRoot) -> URL {
        root.appendingPathComponent("projects", isDirectory: true)
            .appendingPathComponent(ClaudeTranscriptSource.slug(for: directory), isDirectory: true)
            .appendingPathComponent("\(id).jsonl")
    }

    /// The transcript, when there is one on disk.
    func existingTranscript(root: URL = defaultRoot) -> URL? {
        let url = Self.transcript(id: id, directory: directory, root: root)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    /// Whether `claude --resume` would find this conversation from `directory`.
    public static func canResume(id: String, directory: URL, root: URL = defaultRoot) -> Bool {
        UUID(uuidString: id) != nil && FileManager.default.fileExists(
            atPath: transcript(id: id, directory: directory, root: root).path
        )
    }
}
