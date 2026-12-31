import Foundation
import OcarinaTerminalContext
import Testing
@testable import OcarinaUI

@Suite("Task names")
@MainActor
struct TaskNamerTests {
    private func task(_ prompt: String, _ state: AgentTask.State = .finished) -> AgentTask {
        AgentTask(id: prompt, title: String(prompt.prefix(12)), prompt: prompt, askedAt: Date(), state: state)
    }

    @Test("Named, newest first, without the ones that asked for nothing")
    func readable() throws {
        let cache = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: cache) }
        try JSONEncoder().encode([
            TaskNamer.key(for: "so the total is wrong"): "Fix the cart total",
            TaskNamer.key(for: "yes"): "", TaskNamer.key(for: "go on"): "",
        ]).write(to: cache)
        let list = TaskNamer(cache: cache).readable([
            task("so the  total\nis wrong"), task("yes"), task("not named yet"), task("go on", .working),
        ])
        #expect(list.map(\.title) == ["go on", "not named ye", "Fix the cart total"])
    }

    @Test("Only lines that answer are taken")
    func parse() {
        #expect(TaskNamer.parse("Here you go\n1| Fix the cart total \n2|-\nx|no\n3|") == [1: "Fix the cart total", 2: ""])
    }
}
