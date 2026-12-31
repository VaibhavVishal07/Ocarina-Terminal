import AppKit
import Testing
@testable import OcarinaTerminalContext
@testable import OcarinaUI

/// Everything a test model writes goes somewhere of its own.
@MainActor
func isolatedModel(
    restores: Bool = true, folder: URL = temporaryFolder(), naming: TabNamingService = TabNamingService()
) -> OcarinaModel {
    let defaults = UserDefaults(suiteName: "ocarina-test-\(UUID().uuidString)")!
    defaults.set(restores, forKey: "ocarina.session.restore")
    defaults.set(true, forKey: "ocarina.hasLaunched")
    return OcarinaModel(
        namingService: naming,
        sleepGuard: SleepGuard(isEnabled: false, defaults: defaults),
        defaults: defaults,
        notes: ChatNotes(directory: folder.appendingPathComponent("Notes")),
        sessionStore: SessionStore(folder: folder)
    )
}

func temporaryFolder() -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("ocarina-\(UUID().uuidString)")
    try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url.resolvingSymlinksInPath()
}

@Suite("Coming back")
@MainActor
struct SessionTests {
    private func saved(_ folder: URL, clean: Bool) -> SavedSession {
        SavedSession(tabs: [
            .init(directory: folder.path, isPinned: true, noteID: "a"),
            .init(directory: folder.path, name: "Payments", noteID: "b"),
            .init(directory: folder.path, noteID: "c"),
        ], selected: 1, endedCleanly: clean)
    }

    @Test("A session survives being written and read")
    func roundTrip() throws {
        let store = SessionStore(folder: temporaryFolder())
        store.save(saved(store.folder, clean: true))
        #expect(store.load() == saved(store.folder, clean: true))
        store.saveScreen("hello", for: "b")
        #expect(store.screen(for: "b")?.text == "hello")
        let mode = try FileManager.default.attributesOfItem(
            atPath: store.folder.appendingPathComponent("b.txt").path)[.posixPermissions] as? Int
        #expect(mode == 0o600)
    }

    @Test("Closing a tab takes its screen off the disk")
    func screensArePruned() {
        let store = SessionStore(folder: temporaryFolder())
        ["a", "b", "z"].forEach { store.saveScreen("text", for: $0) }
        store.save(SavedSession(tabs: [.init(directory: "/", noteID: "a")]),
                   keeping: [.init(directory: "/", noteID: "b")])
        #expect(store.screen(for: "a") != nil && store.screen(for: "b") != nil)
        #expect(store.screen(for: "z") == nil)
    }

    @Test("Launch reopens every tab, its name, its pin and the one in front")
    func reopens() {
        let folder = temporaryFolder()
        SessionStore(folder: folder).save(saved(folder, clean: true))
        SessionStore(folder: folder).saveScreen("what I was doing", for: "b")
        let model = isolatedModel(folder: folder)
        model.start()
        defer { model.tabs.forEach { model.closeTab($0.id) } }
        #expect(model.tabs.count == 3)
        #expect(model.tabs[0].isPinned)
        #expect(model.selectedTab?.title == "Payments")
        #expect(model.selectedSession?.screenText.contains("what I was doing") == true)
        #expect(model.selectedSession?.screenText.contains("Restored from") == true)
    }

    @Test("Starting fresh keeps the pins and offers the rest")
    func fresh() {
        let folder = temporaryFolder()
        SessionStore(folder: folder).save(saved(folder, clean: true))
        let model = isolatedModel(restores: false, folder: folder)
        model.start()
        defer { model.tabs.forEach { model.closeTab($0.id) } }
        #expect(model.tabs.filter(\.isPinned).count == 1)
        #expect(model.tabs.count == 2)
        #expect(model.hasUnopenedSession)
        model.reopenLastSession()
        #expect(model.tabs.count == 4)
        #expect(!model.hasUnopenedSession)
    }

    @Test("After a crash or a power cut everything comes back, whatever the setting")
    func unclean() {
        let folder = temporaryFolder()
        SessionStore(folder: folder).save(saved(folder, clean: false))
        let model = isolatedModel(restores: false, folder: folder)
        model.start()
        defer { model.tabs.forEach { model.closeTab($0.id) } }
        #expect(model.tabs.count == 3)
        // Written as open again, in case this one ends the same way.
        #expect(!SessionStore(folder: folder).load().endedCleanly)
    }

    @Test("Pinning goes to the top, and dragging keeps the two groups apart")
    func pinAndMove() {
        let model = isolatedModel()
        let tabs = (0..<4).map { _ in model.newTab() }
        defer { tabs.forEach { model.closeTab($0.id) } }
        model.setPinned(true, for: tabs[2].id)
        #expect(model.tabs.first?.id == tabs[2].id)
        model.move(tabs[3].id, toPinned: false, at: 0)
        #expect(model.tabs.map(\.id) == [tabs[2], tabs[3], tabs[0], tabs[1]].map(\.id))
        model.move(tabs[1].id, toPinned: true, at: 0)
        #expect(model.tabs.prefix(2).map(\.id) == [tabs[1].id, tabs[2].id])
        model.setPinned(false, for: tabs[1].id)
        #expect(model.tabs.filter(\.isPinned).map(\.id) == [tabs[2].id])
    }
}

@Suite("Icons from Claude")
struct TabStylistTests {
    @Test("Only a known icon with a label is taken")
    func parse() throws {
        let icon = try #require(TabStylist.icons.first?.symbol)
        let read = TabStylist.parse("1|\(icon)|Portfolio\nsure, here you go\n2|not.a.symbol|X\n3|\(icon)|")
        #expect(read.count == 1)
        #expect(read[1]?.label == "Portfolio")
    }

    @Test("Every icon on offer exists")
    func iconsExist() {
        for icon in TabStylist.icons {
            #expect(NSImage(systemSymbolName: icon.symbol, accessibilityDescription: nil) != nil, "\(icon.symbol)")
        }
    }
}
