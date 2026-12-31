import AppKit
import SwiftUI

/// Notes and checkpoints for the chat in front of you.
///
/// It replaced a list of everything you had asked, which was the transcript
/// again in fewer words. What is worth keeping beside a long conversation is
/// what *you* decided mattered in it.
struct NotesPanelView: View {
    @Environment(\.theme) private var theme
    @Bindable var notes: ChatNotes
    let chat: String
    /// The last thing asked in this chat, offered as a checkpoint's text.
    let lastAsk: String?

    @State private var kind: ChatNote.Kind = .note

    private var draft: Binding<String> {
        Binding(
            get: { notes.drafts[chat] ?? "" },
            set: { notes.drafts[chat] = $0 }
        )
    }

    private var isDraftEmpty: Bool {
        draft.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        let items = notes.notes(for: chat)
        VStack(alignment: .leading, spacing: 0) {
            header(items)
            composer
            Divider().overlay(theme.separator)
            if items.isEmpty { empty } else { list(items) }
            footer
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private func header(_ items: [ChatNote]) -> some View {
        let checkpoints = items.filter { $0.kind == .checkpoint }
        return HStack(alignment: .firstTextBaseline) {
            Text("Notes")
                .font(theme.uiFont(13, weight: .semibold))
                .foregroundStyle(theme.chrome.textPrimary.color)
            Spacer()
            if !checkpoints.isEmpty {
                Text("\(checkpoints.filter(\.isReached).count) of \(checkpoints.count) reached")
                    .font(theme.uiFont(11))
                    .monospacedDigit()
                    .foregroundStyle(theme.chrome.textTertiary.color)
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 12)
        .padding(.bottom, 8)
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField(
                "",
                text: draft,
                prompt: Text(kind == .note ? "Write a note" : "Name a checkpoint")
                    .foregroundStyle(theme.chrome.textTertiary.color),
                axis: .vertical
            )
            .textFieldStyle(.plain)
            .font(theme.uiFont(12))
            .foregroundStyle(theme.chrome.textPrimary.color)
            .lineLimit(2...8)
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(theme.chrome.rowHover.color.opacity(0.07))
                    .overlay {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(theme.separator, lineWidth: 1)
                    }
            }
            .onSubmit(add)

            HStack(spacing: 8) {
                Picker("Kind", selection: $kind) {
                    Text("Note").tag(ChatNote.Kind.note)
                    Text("Checkpoint").tag(ChatNote.Kind.checkpoint)
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .fixedSize()
                Spacer(minLength: 0)
                Button("Add", action: add).disabled(isDraftEmpty)
            }
            .controlSize(.small)

            if kind == .checkpoint, isDraftEmpty, let lastAsk, !lastAsk.isEmpty {
                Button("Use my last message") { draft.wrappedValue = lastAsk }
                    .buttonStyle(.link)
                    .font(theme.uiFont(11))
                    .help(lastAsk)
            }
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 12)
    }

    private var empty: some View {
        Text("Save decisions and progress here. Notes stay with this chat and come back when you resume it.")
            .font(theme.uiFont(12))
            .foregroundStyle(theme.chrome.textTertiary.color)
            .fixedSize(horizontal: false, vertical: true)
            .padding(12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func list(_ items: [ChatNote]) -> some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(items) { note in
                    NoteRow(notes: notes, note: note, chat: chat)
                }
            }
            .padding(.vertical, 4)
        }
        .frame(maxHeight: .infinity)
    }

    @ViewBuilder
    private var footer: some View {
        if notes.saveFailed {
            strip(Text("Couldn’t save to disk. Copy anything important."))
        } else if let deleted = notes.deleted, deleted.chat == chat {
            strip(
                HStack {
                    Text(deleted.note.kind == .note ? "Note deleted" : "Checkpoint deleted")
                    Spacer()
                    Button("Undo") { notes.undoDelete() }.buttonStyle(.link)
                }
            )
        }
    }

    private func strip(_ content: some View) -> some View {
        VStack(spacing: 0) {
            Divider().overlay(theme.separator)
            content
                .font(theme.uiFont(11))
                .foregroundStyle(theme.chrome.textSecondary.color)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
        }
    }

    private func add() {
        if notes.add(draft.wrappedValue, as: kind, to: chat) { draft.wrappedValue = "" }
    }
}

private struct NoteRow: View {
    @Environment(\.theme) private var theme
    let notes: ChatNotes
    let note: ChatNote
    let chat: String

    @State private var isHovered = false
    @State private var isEditing = false
    @State private var text = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 7) {
            if note.kind == .checkpoint {
                Button { notes.toggleReached(note.id, in: chat) } label: {
                    Image(systemName: note.isReached ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 13))
                        .foregroundStyle(note.isReached
                                         ? theme.chrome.accent.color
                                         : theme.chrome.textTertiary.color)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .help(note.isReached ? "Mark as not reached" : "Mark as reached")
                .accessibilityLabel(note.isReached ? "Reached" : "Not reached")
            }

            VStack(alignment: .leading, spacing: 2) {
                if isEditing { editor } else { label }
                Text(Self.stamp(note.createdAt))
                    .font(theme.uiFont(10))
                    .foregroundStyle(theme.chrome.textTertiary.color)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Button { notes.delete(note.id, in: chat) } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(theme.chrome.textTertiary.color)
                    .frame(width: 16, height: 16)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .opacity(isHovered ? 1 : 0)
            .help("Delete")
            .accessibilityLabel("Delete")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .contentShape(.rect)
        .onHover { isHovered = $0 }
        .onTapGesture(count: 2, perform: beginEditing)
        .contextMenu {
            Button("Copy") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(note.text, forType: .string)
            }
            Button("Edit", action: beginEditing)
            Button(note.kind == .note ? "Make Checkpoint" : "Make Note") {
                notes.setKind(note.kind == .note ? .checkpoint : .note, of: note.id, in: chat)
            }
            Divider()
            Button("Delete") { notes.delete(note.id, in: chat) }
        }
    }

    private var label: some View {
        Text(note.text)
            .font(theme.uiFont(12))
            .foregroundStyle(note.isReached
                             ? theme.chrome.textSecondary.color
                             : theme.chrome.textPrimary.color)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var editor: some View {
        TextField("", text: $text, axis: .vertical)
            .textFieldStyle(.plain)
            .font(theme.uiFont(12))
            .foregroundStyle(theme.chrome.textPrimary.color)
            .focused($isFocused)
            .onSubmit(finish)
            .onExitCommand { isEditing = false }
            .commitOnClickOutside(perform: finish)
            .onAppear {
                // The terminal holds the window's first responder and SwiftUI's
                // focus does not take it away. See the tab rename.
                NSApp.keyWindow?.makeFirstResponder(nil)
                DispatchQueue.main.async { isFocused = true }
            }
    }

    private func beginEditing() {
        text = note.text
        isEditing = true
    }

    private func finish() {
        guard isEditing else { return }
        notes.edit(note.id, in: chat, to: text)
        isEditing = false
    }

    /// The time for today, the day for anything older.
    static func stamp(_ date: Date, now: Date = Date()) -> String {
        Calendar.current.isDate(date, inSameDayAs: now)
            ? ClockTime.string(from: date)
            : "\(day.string(from: date)), \(ClockTime.string(from: date))"
    }

    private static let day: DateFormatter = {
        let formatter = DateFormatter()
        formatter.setLocalizedDateFormatFromTemplate("MMMd")
        return formatter
    }()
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
}
