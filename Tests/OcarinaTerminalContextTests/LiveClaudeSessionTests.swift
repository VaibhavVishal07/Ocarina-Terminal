import Foundation
import Testing
@testable import OcarinaTerminalContext

@Suite("What a running Claude says about itself")
struct LiveClaudeSessionTests {
    private func read(_ fields: [String: Any]) throws -> LiveClaudeSession? {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let folder = root.appendingPathComponent("sessions")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var all: [String: Any] = ["sessionId": UUID().uuidString, "cwd": "/tmp"]
        all.merge(fields) { $1 }
        try JSONSerialization.data(withJSONObject: all).write(to: folder.appendingPathComponent("42.json"))
        return LiveClaudeSession.read(processID: 42, root: root)
    }

    @Test("Only a busy Claude is working")
    func status() throws {
        #expect(try read(["status": "busy"])?.activity == .running)
        #expect(try read(["status": "waiting"])?.activity == .needsYou)
        #expect(try read(["status": "idle"])?.activity == .succeeded)
        #expect(try read(["status": "shell"])?.activity == .succeeded)
        #expect(try read(["status": "something new"])?.activity == nil)
        #expect(try read([:])?.activity == nil)
    }

    @Test("A title counts unless it was made from the folder's name")
    func titles() throws {
        #expect(try read(["name": "Fix checkout", "nameSource": "auto"])?.title == "Fix checkout")
        #expect(try read(["name": "tmp", "nameSource": "derived"])?.title == nil)
    }

    @Test("An id that is not an id is refused, since it goes on a command line")
    func badID() throws {
        #expect(try read(["sessionId": "x; rm -rf ~"]) == nil)
    }
}
