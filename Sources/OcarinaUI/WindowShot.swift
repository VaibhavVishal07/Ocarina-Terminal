import AppKit
import OcarinaTerminalContext
import Foundation

/// Lets the app take a picture of its own window.
///
/// Not a feature — a way to see the real thing. `screencapture` and everything
/// else that reads the display needs Screen Recording, granted to whichever
/// bundle the calling process is attributed to, and a shell running inside
/// another app does not have it. Nothing here reads the display: the window
/// draws itself into a bitmap, which is a thing any app may do about its own
/// windows.
///
/// It does nothing at all unless `OCARINA_SHOT` names a file, so it costs a
/// normal launch one dictionary lookup.
///
///     OCARINA_SHOT=/tmp/shot.png \
///     OCARINA_SHOT_RUN='claude' \
///     OCARINA_SHOT_AFTER=8 \
///     OCARINA_SHOT_STATE=voice \
///     build/Kazoo.app/Contents/MacOS/Kazoo
///
/// `OCARINA_SHOT_RUN` opens a tab in the working directory and types the
/// command, so the picture has a real session in it rather than the landing
/// screen. The app quits once the file is written: it was started to be
/// photographed.
///
/// `OCARINA_SHOT_STATE` opens one of the surfaces that a launch cannot reach
/// on its own, a beat before the shutter:
///
/// | Value | What it opens |
/// |---|---|
/// | `settings` | the settings window |
/// | `voice` | the voice bar, listening |
/// | `quick` | the quick actions drawer |
/// | `empty` | closes every tab, leaving the landing board |
///
/// Settings has a window of its own, which is photographed instead. The drawer is a sheet, which macOS gives its own window, and `write`
/// photographs that instead when one is attached.
@MainActor
public enum WindowShot {

    /// Draws every tab as if the pointer were on it.
    nonisolated static let isHovering = ProcessInfo.processInfo.environment["OCARINA_SHOT_STATE"] == "hover"

    /// This launch is for a picture, so it must not come to the front.
    public static var isArmed: Bool {
        ProcessInfo.processInfo.environment["OCARINA_SHOT"] != nil
    }

    public static func arm(_ model: OcarinaModel) {
        let environment = ProcessInfo.processInfo.environment
        guard let path = environment["OCARINA_SHOT"] else { return }
        raiseBackdrop()
        let after = Double(environment["OCARINA_SHOT_AFTER"] ?? "") ?? 6

        if let command = environment["OCARINA_SHOT_RUN"], !command.isEmpty {
            let directory = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            model.newTab(workingDirectory: directory)
            // A beat for the shell to reach its first prompt. Typing into a zsh
            // that has not drawn one yet loses the line.
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) {
                model.selectedSession?.send(text: command + "\n")
            }
        }

        let state = environment["OCARINA_SHOT_STATE"] ?? ""

        DispatchQueue.main.asyncAfter(deadline: .now() + after) {
            open(state, on: model)
            // A beat for the surface to land. A sheet animates in, and a
            // bitmap taken on the same tick catches it half way up the screen.
            let settle = state.isEmpty ? 0.0 : 0.55
            DispatchQueue.main.asyncAfter(deadline: .now() + settle) {
                write(to: path)
                // The drawer is a sheet, and a sheet holds the app open through
                // `terminate` — it asks the window whether it may close and the
                // window is busy being modal. Put it away first, and keep a
                // hard exit behind that, because the shot is already on disk
                // and a photographer that will not leave is worse than an
                // abrupt one.
                close(state, on: model)
                NSApp.terminate(nil)
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { exit(0) }
            }
        }
    }

    /// Opens the surface `OCARINA_SHOT_STATE` names.
    ///
    /// Setting the model's own flags rather than sending keystrokes: a
    /// shortcut has to go through the responder chain and the menu, and this
    /// runs before anybody has clicked into the window.
    private static func open(_ state: String, on model: OcarinaModel) {
        switch state {
        case "settings": model.showSettings()
        case "voice":
            model.voice.phase = .listening
            model.voice.words = "Fix the total on the checkout page"
            model.voice.level = 0.7
        case "tasks":
            let asks: [(String, Double, AgentTask.State)] = [
                ("Write the sign-up tests", 9000, .finished), ("Add a dark mode switch", 7000, .finished),
                ("Keep the cart after a refresh", 4000, .finished),
                ("Fix the total on the checkout page", 300, .working),
            ]
            model.apply(asks.map {
                AgentTask(id: $0.0, title: $0.0, prompt: $0.0, askedAt: Date(timeIntervalSinceNow: -$0.1), state: $0.2)
            })
        case "empty":
            // The landing board is what the window draws with nothing open, so
            // the way to photograph it is to close what the launch opened.
            for tab in model.tabs { model.closeTab(tab.id) }
        default: break
        }
    }

    /// Puts back whatever `open` raised, so nothing is left holding the app.
    private static func close(_ state: String, on model: OcarinaModel) {
    }

    /// Draws the window into a PNG.
    ///
    /// On the window's own background first. `NSVisualEffectView` is the one
    /// thing in this hierarchy that cannot draw itself into a bitmap — the blur
    /// is composited by the window server, from the desktop behind the window,
    /// which is exactly the thing a self-portrait has no access to. Left alone
    /// it comes out transparent and every panel floats on nothing, so the
    /// theme's ground is painted underneath, which is what the glass is
    /// standing in for anyway.
    public static func write(to path: String) {
        // The sheet first when there is one. A quick actions drawer is its own
        // window as far as AppKit is concerned, so the main window's bitmap
        // comes back with the drawer missing and the window dimmed behind it.
        let main = NSApp.windows.first(where: { $0.isVisible && $0.attachedSheet == nil && !$0.isSheet })
        guard let window = NSApp.windows.first(where: { $0.isVisible && $0.title == "Settings" })
                        ?? NSApp.windows.first(where: { $0.isSheet && $0.isVisible })
                        ?? main
                        ?? NSApp.windows.first(where: { $0.isVisible }),
              // The frame rather than the content, so the titlebar is in it.
              let view = window.contentView?.superview ?? window.contentView,
              let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)
        else { return }
        // The window server's own picture of this window first, because glass is
        // composited there and a window cannot draw it for itself. An app may
        // look at its own windows without Screen Recording. The call is out of
        // the SDK, so it is found by name, and drawing by hand stands in.
        if let picture = composited(window) {
            try? NSBitmapImageRep(cgImage: picture)
                .representation(using: .png, properties: [:])?
                .write(to: URL(fileURLWithPath: path))
            return
        }
        view.cacheDisplay(in: view.bounds, to: rep)

        let size = view.bounds.size
        let image = NSImage(size: size)
        image.lockFocus()
        (window.backgroundColor ?? .black).setFill()
        NSRect(origin: .zero, size: size).fill()
        rep.draw(in: NSRect(origin: .zero, size: size))
        image.unlockFocus()

        guard let data = image.tiffRepresentation,
              let flattened = NSBitmapImageRep(data: data),
              let png = flattened.representation(using: .png, properties: [:])
        else { return }
        try? png.write(to: URL(fileURLWithPath: path))
    }

    private static func composited(_ window: NSWindow) -> CGImage? {
        guard window.windowNumber > 0 else { return nil }
        typealias Capture = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage")
        else { return nil }
        // 8: this window alone. 1: without its shadow.
        let capture = unsafeBitCast(symbol, to: Capture.self)
        // Glass over nothing is grey. `OCARINA_SHOT_BACKDROP` names a picture
        // to stand behind the window, in a window of ours that covers the whole
        // of the shot, so nothing else on the screen is ever in it.
        let screenTop = NSScreen.screens.first?.frame.maxY ?? 0
        if let backdrop {
            let frame = backdrop.frame
            // 12: this window and what is below it.
            return capture(
                CGRect(x: frame.minX, y: screenTop - frame.maxY, width: frame.width, height: frame.height),
                12, UInt32(window.windowNumber), 1
            )?.takeRetainedValue()
        }
        return capture(.null, 8, UInt32(window.windowNumber), 1)?.takeRetainedValue()
    }

    private static var backdrop: NSWindow?

    private static func raiseBackdrop() {
        guard let path = ProcessInfo.processInfo.environment["OCARINA_SHOT_BACKDROP"],
              let image = NSImage(contentsOfFile: path),
              let window = NSApp.windows.first(where: { $0.identifier == OcarinaWindowView.windowIdentifier })
        else { return }
        let behind = NSWindow(
            contentRect: window.frame.insetBy(dx: -40, dy: -40),
            styleMask: .borderless, backing: .buffered, defer: false
        )
        behind.isReleasedWhenClosed = false
        let view = NSView()
        view.wantsLayer = true
        view.layer?.contents = image
        view.layer?.contentsGravity = .resizeAspectFill
        behind.contentView = view
        behind.order(.below, relativeTo: window.windowNumber)
        backdrop = behind
    }
}
