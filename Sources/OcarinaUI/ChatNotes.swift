import Foundation
import Observation

/// One thing written down about a chat.
public struct ChatNote: Codable, Identifiable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable { case note, checkpoint }

    public let id: UUID
    public var text: String
    public var kind: Kind
    /// Only a checkpoint can be reached.
    public var isReached: Bool
    public let createdAt: Date

    public init(
        id: UUID = UUID(), text: String, kind: Kind,
        isReached: Bool = false, createdAt: Date = Date()
    ) {
        self.id = id
        self.text = text
        self.kind = kind
        self.isReached = isReached
        self.createdAt = createdAt
    }
}

/// Notes and checkpoints, kept per chat.
///
/// Filed under the conversation's own id, so they are there again when the
/// conversation is resumed, in whichever tab. A chat with no id we can read is
/// filed under its tab until one turns up.
///
/// One file per chat: two copies of the app open at once then only ever
/// contend for a chat they are both in.
@MainActor
@Observable
public final class ChatNotes {
    public private(set) var byChat: [String: [ChatNote]] = [:]
    /// What is typed and not added yet, so switching tabs does not lose it.
    public var drafts: [String: String] = [:]
    /// Set when the last write failed. The panel says so.
    public private(set) var saveFailed = false
    /// The last thing deleted, for one undo.
    public private(set) var deleted: Deleted?

    public struct Deleted: Equatable {
        let chat: String
        let index: Int
        let note: ChatNote
    }

    @ObservationIgnored private let directory: URL

    public init(directory: URL? = nil) {
        self.directory = directory ?? Self.defaultDirectory
        load()
    }

    nonisolated static var defaultDirectory: URL {
        let base = FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("Ocarina/Notes", isDirectory: true)
    }

    /// Newest first.
    public func notes(for chat: String) -> [ChatNote] { (byChat[chat] ?? []).reversed() }

    @discardableResult
    public func add(_ text: String, as kind: ChatNote.Kind, to chat: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        byChat[chat, default: []].append(ChatNote(text: trimmed, kind: kind))
        deleted = nil
        save(chat)
        return true
    }

    /// Emptying a note keeps the old text. Deleting has its own control.
    public func edit(_ id: UUID, in chat: String, to text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        update(id, in: chat) { $0.text = trimmed }
    }

    public func toggleReached(_ id: UUID, in chat: String) {
        update(id, in: chat) { $0.isReached.toggle() }
    }

    public func setKind(_ kind: ChatNote.Kind, of id: UUID, in chat: String) {
        update(id, in: chat) {
            $0.kind = kind
            $0.isReached = false
        }
    }

    public func delete(_ id: UUID, in chat: String) {
        guard let index = byChat[chat]?.firstIndex(where: { $0.id == id }),
              let note = byChat[chat]?.remove(at: index)
        else { return }
        deleted = Deleted(chat: chat, index: index, note: note)
        save(chat)
    }

    public func undoDelete() {
        guard let deleted else { return }
        let count = byChat[deleted.chat]?.count ?? 0
        byChat[deleted.chat, default: []].insert(deleted.note, at: min(deleted.index, count))
        self.deleted = nil
        save(deleted.chat)
    }

    /// The chat has an id now. What was filed under its tab goes with it.
    func move(from old: String, to new: String) {
        guard old != new else { return }
        if let draft = drafts.removeValue(forKey: old), !draft.isEmpty, (drafts[new] ?? "").isEmpty {
            drafts[new] = draft
        }
        guard let moving = byChat[old], !moving.isEmpty else { return }
        byChat[new] = ((byChat[new] ?? []) + moving).sorted { $0.createdAt < $1.createdAt }
        // The old file goes only once the new one is safely down.
        guard save(new) else { return }
        byChat[old] = nil
        save(old)
    }

    private func update(_ id: UUID, in chat: String, _ change: (inout ChatNote) -> Void) {
        guard let index = byChat[chat]?.firstIndex(where: { $0.id == id }) else { return }
        change(&byChat[chat]![index])
        save(chat)
    }

    // MARK: - Disk

    @discardableResult
    private func save(_ chat: String) -> Bool {
        let url = directory.appendingPathComponent("\(chat).json")
        do {
            if let notes = byChat[chat], !notes.isEmpty {
                try FileManager.default.createDirectory(
                    at: directory, withIntermediateDirectories: true
                )
                let encoder = JSONEncoder()
                encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
                try encoder.encode(notes).write(to: url, options: .atomic)
            } else if FileManager.default.fileExists(atPath: url.path) {
                try FileManager.default.removeItem(at: url)
            }
            saveFailed = false
        } catch {
            saveFailed = true
        }
        return !saveFailed
    }

    private func load() {
        let files = (try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: nil
        )) ?? []
        for file in files where file.pathExtension == "json" {
            guard let data = try? Data(contentsOf: file),
                  let notes = try? JSONDecoder().decode([ChatNote].self, from: data)
            else { continue }
            byChat[file.deletingPathExtension().lastPathComponent] = notes
        }
    }
}
