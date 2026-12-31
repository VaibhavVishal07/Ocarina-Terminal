import SwiftUI

/// A microphone in the corner of the terminal. Speaking opens it out into what
/// is being heard, and it closes again when that has been sent.
struct VoiceBar: View {
    @Environment(\.theme) private var theme
    let model: OcarinaModel
    private var voice: VoiceInput { model.voice }

    var body: some View {
        if voice.phase == .idle { microphone } else { bar }
    }

    private var microphone: some View {
        Button { model.startVoice() } label: {
            Image(systemName: "mic.fill")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(theme.chrome.textPrimary.color)
                .frame(width: 40, height: 40)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .glass(cornerRadius: 20, tint: theme.chrome.bed.color.opacity(0.6), isInteractive: true)
        .help("Speak (⌘E)")
        .accessibilityLabel("Speak")
    }

    private var bar: some View {
        HStack(spacing: 10) {
            switch voice.phase {
            case .idle:
                EmptyView()
            case .listening:
                Meter(level: voice.level)
                said(voice.words.isEmpty ? "Listening…" : voice.words, isPlaceholder: voice.words.isEmpty)
                IconButton(symbol: "xmark", help: "Cancel (Esc)") { voice.cancel() }
                IconButton(symbol: "arrow.up", help: model.isAgentSelected ? "Send (Return)" : "Type it (Return)") {
                    model.sendVoice()
                }
            case .finishing:
                ProgressView().controlSize(.small)
                said(voice.words, isPlaceholder: true)
            case let .problem(message):
                said(message, isPlaceholder: false)
                IconButton(symbol: "xmark", help: "Close") { voice.cancel() }
            }
        }
        .padding(.leading, 12)
        .padding(.trailing, 6)
        .frame(height: 40)
        .frame(maxWidth: 480)
        .glass(cornerRadius: 20, tint: theme.chrome.bed.color.opacity(0.8))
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
