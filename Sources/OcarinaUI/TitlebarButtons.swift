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

/// Shows and hides the notes. Only there when the tab in front has a chat.
public struct NotesToggle: View {
    private let model: OcarinaModel
    public init(model: OcarinaModel) { self.model = model }

    public var body: some View {
        if model.isAgentSelected {
            IconButton(
                symbol: "sidebar.right",
                help: model.preferences.showsNotes ? "Hide Notes" : "Show Notes"
            ) { model.preferences.showsNotes.toggle() }
            .padding(.trailing, 8)
        }
    }
}
