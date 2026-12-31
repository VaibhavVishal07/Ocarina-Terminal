import Foundation
import Testing
@testable import OcarinaTerminalContext

@Suite("Shell integration")
struct ShellIntegrationTests {

    @Test("zsh is pointed at generated config that defers to the user's own")
    func zshEnvironment() throws {
        let support = FileManager.default.temporaryDirectory
            .appendingPathComponent("ocarina-si-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: support) }

        let environment = ShellIntegration.environment(
            forShell: "/bin/zsh",
            base: ["HOME": "/Users/me", "ZDOTDIR": "/Users/me/.config/zsh"],
            supportDirectory: support
        )

        #expect(environment["ZDOTDIR"] == support.path)
        // The user's own config location is preserved for the snippet to source.
        #expect(environment["OCARINA_USER_ZDOTDIR"] == "/Users/me/.config/zsh")

        for name in [".zshenv", ".zprofile", ".zshrc", ".zlogin"] {
            let contents = try String(contentsOf: support.appendingPathComponent(name), encoding: .utf8)
            #expect(contents.contains("OCARINA_USER_ZDOTDIR/\(name)"))
        }

        let zshrc = try String(contentsOf: support.appendingPathComponent(".zshrc"), encoding: .utf8)
        #expect(zshrc.contains("add-zsh-hook preexec _ocarina_preexec"))
        #expect(zshrc.contains("add-zsh-hook precmd _ocarina_precmd"))
        // The user's config must not be left looking at Ocarina's directory.
        #expect(zshrc.contains(#"ZDOTDIR="$OCARINA_USER_ZDOTDIR""#))
    }

    @Test("Without ZDOTDIR set, the user's home is used")
    func defaultsToHome() throws {
        let support = FileManager.default.temporaryDirectory
            .appendingPathComponent("ocarina-si-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: support) }

        let environment = ShellIntegration.environment(
            forShell: "/bin/zsh",
            base: ["HOME": "/Users/me"],
            supportDirectory: support
        )
        #expect(environment["OCARINA_USER_ZDOTDIR"] == "/Users/me")
    }

    @Test("Unsupported shells are left completely alone")
    func otherShellsUntouched() {
        let base = ["HOME": "/Users/me", "SHELL": "/bin/bash"]
        #expect(ShellIntegration.environment(forShell: "/bin/bash", base: base) == base)
        #expect(ShellIntegration.environment(forShell: "/bin/fish", base: base) == base)
    }

    @Test("The folder zsh reports is the folder it is in", arguments: ["plain", "100% done"])
    func reportsTheFolder(name: String) throws {
        let support = FileManager.default.temporaryDirectory
            .appendingPathComponent("ocarina-si-\(UUID().uuidString)", isDirectory: true)
            .resolvingSymlinksInPath()
        let folder = support.appendingPathComponent(name, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: support) }
        _ = ShellIntegration.environment(forShell: "/bin/zsh", base: ["HOME": support.path], supportDirectory: support)
        let script = try String(contentsOf: support.appendingPathComponent(".zshrc"), encoding: .utf8)
        let start = try #require(script.range(of: "_ocarina_cwd() {"))
        let end = try #require(script.range(of: "\n}", range: start.upperBound..<script.endIndex))

        let zsh = Process(), out = Pipe()
        zsh.executableURL = URL(fileURLWithPath: "/bin/zsh")
        zsh.arguments = ["-fc", script[start.lowerBound..<end.upperBound] + "\nHOST=; _ocarina_cwd"]
        zsh.currentDirectoryURL = folder
        zsh.standardOutput = out
        try zsh.run()
        zsh.waitUntilExit()
        let said = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        let address = said.replacingOccurrences(of: "\u{1b}]7;", with: "").replacingOccurrences(of: "\u{7}", with: "")
        #expect(URL(string: address)?.lastPathComponent == name)
    }
}
