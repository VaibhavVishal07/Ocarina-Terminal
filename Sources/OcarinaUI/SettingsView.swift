import AppKit
import SwiftUI

/// Settings, in a window of its own and drawn entirely in system controls.
struct SettingsView: View {
    @Bindable var model: OcarinaModel

    var body: some View {
        @Bindable var preferences = model.preferences
        Form {
            Section("Window") {
                Picker("Tabs", selection: $preferences.tabPlacement) {
                    Text("On the left").tag(Preferences.TabPlacement.left)
                    Text("Across the top").tag(Preferences.TabPlacement.top)
                }
                Toggle("Show tabs", isOn: $preferences.showsTabs)
                Toggle("Show notes beside a chat", isOn: $preferences.showsNotes)
            }

            Section {
                Picker("When Ocarina opens", selection: $preferences.restoresSession) {
                    Text("Reopen my last session").tag(true)
                    Text("Start fresh").tag(false)
                }
            } footer: {
                Text("Claude conversations resume where you left them. Other tabs reopen in the same folder. Pinned tabs always come back.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .fixedSize(horizontal: false, vertical: true)
    }
}

@MainActor
final class SettingsWindow {
    private(set) var window: NSWindow?

    func show(_ model: OcarinaModel) {
        if window == nil {
            let window = NSWindow(contentViewController: NSHostingController(
                rootView: SettingsView(model: model)
            ))
            window.title = "Settings"
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.center()
            self.window = window
        }
        if WindowShot.isArmed { window?.orderBack(nil) } else { window?.makeKeyAndOrderFront(nil) }
    }
}
