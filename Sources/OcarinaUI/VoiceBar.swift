import SwiftUI

/// The strip under the terminal you speak into.
struct VoiceBar: View {
    @Environment(\.theme) private var theme
    let model: OcarinaModel
    private var voice: VoiceInput { model.voice }

    var body: some View {
        HStack(spacing: 12) {
            Button { voice.phase == .listening ? model.sendVoice() : model.startVoice() } label: {
                Image(systemName: voice.phase == .listening ? "arrow.up" : "mic.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(voice.phase == .listening ? .white : theme.chrome.textPrimary.color)
                    .frame(width: 30, height: 30)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .glass(cornerRadius: 15, tint: voice.phase == .listening ? theme.chrome.accent.color : nil, isInteractive: true)
            .disabled(voice.phase == .finishing)
            .help(voice.phase == .listening ? "Send" : "Speak")

            switch voice.phase {
            case .listening:
                Meter(level: voice.level)
                said(voice.words.isEmpty ? "Listening…" : voice.words, isPlaceholder: voice.words.isEmpty)
                hint(model.isAgentSelected ? "Return to send" : "Return to type it")
                hint("Esc to cancel")
            case .finishing:
                ProgressView().controlSize(.small)
                said(voice.words, isPlaceholder: true)
            case let .problem(message):
                said(message, isPlaceholder: true)
            case .idle:
                said("Speak instead of typing", isPlaceholder: true)
                hint("⇧⌘Space")
            }
        }
        .padding(.leading, 7)
        .padding(.trailing, 14)
        .frame(height: 44)
        .frame(maxWidth: .infinity)
        .glassPanel(theme, opacity: GlassEdge.notesTint)
    }

    private func said(_ text: String, isPlaceholder: Bool) -> some View {
        Text(text)
            .font(theme.uiFont(12))
            .foregroundStyle(isPlaceholder ? theme.chrome.textSecondary.color : theme.chrome.textPrimary.color)
            .lineLimit(1)
            // The newest words are the ones to watch.
            .truncationMode(.head)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func hint(_ text: String) -> some View {
        Text(text).font(theme.uiFont(10.5)).foregroundStyle(theme.chrome.textTertiary.color).fixedSize()
    }

    /// The microphone hearing you, which is the first thing to doubt.
    private struct Meter: View {
        @Environment(\.theme) private var theme
        let level: Double
        private static let shape = [0.45, 0.8, 1, 0.7, 0.4]

        var body: some View {
            HStack(spacing: 2.5) {
                ForEach(Self.shape.indices, id: \.self) { index in
                    Capsule().fill(theme.chrome.textPrimary.color)
                        .frame(width: 2.5, height: 4 + 14 * level * Self.shape[index])
                }
            }
            .frame(height: 18)
            .animation(.linear(duration: 0.06), value: level)
            .accessibilityHidden(true)
        }
    }
}
