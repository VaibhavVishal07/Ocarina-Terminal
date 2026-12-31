import Foundation

/// The tabs that were open, written down so they can be opened again.
///
/// Folders, names, pins and which conversation each tab was in. What was on a
/// plain terminal's screen is kept beside it; a resumed agent redraws its own.
struct SavedSession: Codable, Equatable {
    struct Conversation: Codable, Equatable {
        let id: String
        /// Where the agent was started. Claude files conversations by folder
        /// and only resumes one from the folder it belongs to.
        let directory: String
    }

    struct Tab: Codable, Equatable {
        let directory: String
        /// Only a name typed by hand.
        var name: String?
        /// What the tab was called on its own, so the list reads properly
        /// before each conversation has been reopened.
        var title: String?
        var isPinned = false
        /// Only an icon chosen by hand.
        var icon: String?
        var conversation: Conversation?
        /// Files the notes of a chat that has no conversation id.
        var noteID: String
    }

    var tabs: [Tab] = []
    var selected: Int?
    /// False until the app is quit, so finding it false at launch means it was
    /// not: a crash, a forced restart, a battery that ran out.
    var endedCleanly = false
}

/// Keeps the session on disk, in a folder per app so a test build does not share
/// the installed one's.
///
/// Files rather than defaults: those are written back when the system gets
/// round to it, and the case that matters is the power going.
public struct SessionStore: Sendable {
    let folder: URL

    public init(folder: URL? = nil) {
        self.folder = folder ?? ChatNotes.defaultDirectory.deletingLastPathComponent()
            .appendingPathComponent("Sessions", isDirectory: true)
            .appendingPathComponent(Bundle.main.bundleIdentifier ?? "development", isDirectory: true)
    }

    private var file: URL { folder.appendingPathComponent("session.json") }

    func load() -> SavedSession {
        guard let data = try? Data(contentsOf: file),
              let session = try? JSONDecoder().decode(SavedSession.self, from: data)
        else { return SavedSession() }
        return session
    }

    func save(_ session: SavedSession, keeping unopened: [SavedSession.Tab] = []) {
        guard let data = try? JSONEncoder().encode(session) else { return }
        write(data, to: file)
        // Screens of tabs that have been closed.
        let open = Set((session.tabs + unopened).map { $0.noteID + ".txt" })
        for name in (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        where name.hasSuffix(".txt") && !open.contains(name) {
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(name))
        }
    }

    func saveScreen(_ text: String, for id: String) {
        write(Data(text.utf8), to: folder.appendingPathComponent(id + ".txt"))
    }

    func screen(for id: String) -> (text: String, savedAt: Date)? {
        let url = folder.appendingPathComponent(id + ".txt")
        guard let text = try? String(contentsOf: url, encoding: .utf8), !text.isEmpty else { return nil }
        let date = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate]
        return (text, date as? Date ?? Date())
    }

    /// Whole or not at all, on the disk before this returns, and readable only
    /// by its owner: a terminal's screen can have anything on it.
    private func write(_ data: Data, to url: URL) {
        let files = FileManager.default
        try? files.createDirectory(
            at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]
        )
        let draft = folder.appendingPathComponent(url.lastPathComponent + ".new")
        guard files.createFile(atPath: draft.path, contents: nil, attributes: [.posixPermissions: 0o600]),
              let handle = try? FileHandle(forWritingTo: draft)
        else { return }
        do {
            try handle.write(contentsOf: data)
            try handle.synchronize()
            try handle.close()
        } catch { return }
        rename(draft.path, url.path)
    }
}
