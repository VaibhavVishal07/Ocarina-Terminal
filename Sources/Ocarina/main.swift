import AppKit
import OcarinaUI
import SwiftUI

@MainActor
private func accessory(_ content: some View) -> NSView {
    let view = NSHostingView(rootView: content.frame(width: 44, height: 28))
    view.frame = NSRect(x: 0, y: 0, width: 44, height: 28)
    return view
}

/// For photographs: never takes the keyboard, so nothing typed elsewhere can
/// land in it.
private final class KeylessWindow: NSWindow {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// Ocarina runs as a plain SwiftPM executable, so it asks AppKit for a normal
/// windowed app rather than inheriting the accessory behaviour of a CLI.
@MainActor
private func run() {
    let application = NSApplication.shared
    // A launch that is only there to be photographed stays in the background:
    // coming forward takes the keyboard from whoever is typing.
    application.setActivationPolicy(WindowShot.isArmed ? .accessory : .regular)
    // One look, dark, whatever the system is in.
    application.appearance = NSAppearance(named: .darkAqua)
    // Before any view is built, or the first frame draws in the fallback face.
    BundledFonts.register()
    // A bare SwiftPM executable has no bundle to read an icon from, so the dock
    // is told directly.
    application.applicationIconImage = OcarinaIcon.app

    // The model is made here so the menu bar and the window act on the same one.
    let model = OcarinaModel()
    let menuController = MainMenuController(model: model)
    application.mainMenu = menuController.menu

    let hosting = NSHostingView(rootView: OcarinaWindowView(model: model))
    let window = (WindowShot.isArmed ? KeylessWindow.self : NSWindow.self).init(
        contentRect: NSRect(x: 0, y: 0, width: 1080, height: 680),
        styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
        backing: .buffered,
        defer: false
    )

    // The sheet of glass everything sits on, blurring what is behind the
    // window. The titlebar is drawn over it, so the glass runs edge to edge.
    let glass = NSVisualEffectView(frame: NSRect(x: 0, y: 0, width: 1080, height: 680))
    glass.material = .hudWindow
    glass.blendingMode = .behindWindow
    glass.state = .active
    hosting.frame = glass.bounds
    hosting.autoresizingMask = [.width, .height]
    glass.addSubview(hosting)
    window.contentView = glass
    window.isOpaque = false
    window.backgroundColor = .clear
    window.identifier = OcarinaWindowView.windowIdentifier
    // No bar of its own, only what is in it: the lights, the two toggles and
    // the name of the tab in front.
    window.titlebarAppearsTransparent = true
    window.titlebarSeparatorStyle = .none
    window.title = AppIdentity.product
    window.setContentSize(NSSize(width: 1080, height: 680))
    // Without this the window shrinks past what the content can lay out, and
    // AppKit clips the overflow.
    window.contentMinSize = OcarinaWindowView.minimumSize

    let leading = NSTitlebarAccessoryViewController()
    leading.view = accessory(TabsToggle(model: model))
    leading.layoutAttribute = .leading
    window.addTitlebarAccessoryViewController(leading)
    let trailing = NSTitlebarAccessoryViewController()
    trailing.view = accessory(NotesToggle(model: model))
    trailing.layoutAttribute = .trailing
    window.addTitlebarAccessoryViewController(trailing)
    window.center()
    if WindowShot.isArmed {
        window.orderBack(nil)
    } else {
        window.makeKeyAndOrderFront(nil)
        application.activate(ignoringOtherApps: true)
    }
    // Does nothing unless `OCARINA_SHOT` names a file. See `WindowShot`.
    WindowShot.arm(model)
    // menuController is referenced past this point only through the menu, whose
    // items hold their target weakly, so keep it alive for the app's lifetime.
    withExtendedLifetime(menuController) {
        application.run()
    }
}

if CommandLine.arguments.contains(IOKitLidSleepSwitch.guardArgument) {
    IOKitLidSleepSwitch.waitThenRestore()
} else {
    run()
}
