import SwiftUI

/// Shows and hides the tabs, from the titlebar.
public struct TabsToggle: View {
    private let model: OcarinaModel
    public init(model: OcarinaModel) { self.model = model }

    public var body: some View {
        if !model.tabs.isEmpty {
            IconButton(
                symbol: model.preferences.tabPlacement == .left ? "sidebar.left" : "rectangle.topthird.inset.filled",
                help: model.preferences.showsTabs ? "Hide Tabs" : "Show Tabs"
            ) { model.preferences.showsTabs.toggle() }
            .padding(.leading, 4)
        }
    }
}

/// Speaking, and the notes, which are only there when the tab has a chat.
public struct NotesToggle: View {
    private let model: OcarinaModel
    public init(model: OcarinaModel) { self.model = model }

    public var body: some View {
        HStack(spacing: 4) {
            if model.selectedSession != nil {
                IconButton(symbol: "mic", help: "Speak (⇧⌘Space)") {
                    model.voice.phase == .listening ? model.sendVoice() : model.startVoice()
                }
            }
            if model.isAgentSelected {
                IconButton(
                    symbol: "sidebar.right",
                    help: model.preferences.showsNotes ? "Hide Notes" : "Show Notes"
                ) { model.preferences.showsNotes.toggle() }
            }
        }
        .padding(.trailing, 8)
    }
}
