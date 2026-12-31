import Darwin
import Foundation
import Testing
@testable import OcarinaTerminalContext

@Suite("Tab activity")
struct ActivityTests {

    /// A pty with no child, so activity comes only from what is ingested.
    private func makeMonitor() throws -> (TerminalSessionMonitor, () -> Void) {
        var primary: Int32 = 0
        var replica: Int32 = 0
        guard openpty(&primary, &replica, nil, nil, nil) == 0 else {
            throw CocoaError(.fileNoSuchFile)
        }
        let monitor = TerminalSessionMonitor(ptyDescriptor: primary, shellName: "zsh")
        return (monitor, { close(primary); close(replica) })
    }

    @Test("A fresh terminal is idle")
    func startsIdle() async throws {
        let (monitor, cleanup) = try makeMonitor()
        defer { cleanup() }
        #expect(await monitor.snapshot().activity == .idle)
    }

    @Test("Shell integration drives running, finished and failed")
    func integrationDrivesActivity() async throws {
        let pty = try PTYProcess(executable: "/bin/sh", arguments: [], onOutput: { _ in })
        defer { pty.terminate() }
        let monitor = TerminalSessionMonitor(ptyDescriptor: pty.primaryDescriptor, shellName: "sh")
        for _ in 0..<liveProcessPollAttempts {
            // Any name will not do: until it has exec'd, the child still goes by
            // the name of the process that forked it, which is no shell.
            let now = await monitor.snapshot()
            if now.foregroundProcessName != nil, now.activity == .idle { break }
            try? await Task.sleep(for: .milliseconds(50))
        }

        await monitor.ingest(Array("\u{1B}]133;C\u{07}".utf8))
        #expect(await monitor.snapshot().activity == .running)

        await monitor.ingest(Array("\u{1B}]133;D;0\u{07}".utf8))
        #expect(await monitor.snapshot().activity == .succeeded)

        await monitor.ingest(Array("\u{1B}]133;C\u{07}".utf8))
        #expect(await monitor.snapshot().activity == .running)

        await monitor.ingest(Array("\u{1B}]133;D;127\u{07}".utf8))
        #expect(await monitor.snapshot().activity == .failed(exitCode: 127))
    }

    @Test("A shell that has gone is not still working")
    func endedShellStops() async throws {
        // `exit` is a command that starts and never reports finishing.
        let (monitor, cleanup) = try makeMonitor()
        defer { cleanup() }
        await monitor.ingest(Array("\u{1B}]133;C\u{07}".utf8))
        #expect(await monitor.snapshot().activity == .idle)
    }

    @Test("A busy terminal is detected even without shell integration")
    func fallsBackToForegroundProcess() async throws {
        let pty = try PTYProcess(
            executable: "/bin/sh",
            arguments: ["-c", "exec sleep 30"],
            onOutput: { _ in }
        )
        defer { pty.terminate() }
        let monitor = TerminalSessionMonitor(ptyDescriptor: pty.primaryDescriptor, shellName: "zsh")

        for _ in 0..<liveProcessPollAttempts {
            if await monitor.snapshot().foregroundProcessName == "sleep" { break }
            try? await Task.sleep(for: .milliseconds(50))
        }
        #expect(await monitor.snapshot().activity == .running)
    }

    @Test("An interactive program is busy while it draws, not merely while it is open")
    func interactiveProcessIsJudgedByOutput() async throws {
        // A REPL holds the foreground from launch until it is quit, so
        // "something is in the foreground" cannot be what lights the dot.
        let pty = try PTYProcess(
            executable: "/usr/bin/python3",
            arguments: ["-"],
            onOutput: { _ in }
        )
        defer { pty.terminate() }
        let monitor = TerminalSessionMonitor(ptyDescriptor: pty.primaryDescriptor, shellName: "zsh")

        // Either spelling. `/usr/bin/python3` is a shim that re-execs the
        // framework binary, and that binary is called `Python` — so the name
        // in the foreground is "python3" before the exec and "Python" after
        // it, and which one a poll sees is a race with the interpreter
        // starting up. Pinning "python3" made this the flakiest test in the
        // package: on a quiet runner the first poll caught the shim and it
        // passed, and under the load of the full suite the exec had already
        // happened, so the loop spent its whole ceiling waiting for a name
        // that was never coming back. It read as a timeout — and was fixed
        // twice as one, by raising the ceiling — but no ceiling can help,
        // because after the exec the name it wanted no longer exists.
        //
        // Neither name is the point. What is being tested is that a REPL
        // holding the foreground is not by itself work.
        func isPython(_ name: String?) -> Bool {
            name?.lowercased().hasPrefix("python") ?? false
        }
        for _ in 0..<liveProcessPollAttempts {
            if isPython(await monitor.snapshot().foregroundProcessName) { break }
            try? await Task.sleep(for: .milliseconds(50))
        }
        #expect(isPython(await monitor.snapshot().foregroundProcessName))

        // Sitting there having drawn nothing is not work.
        #expect(await monitor.snapshot().activity == .idle)

        // Drawing is.
        await monitor.ingest(Array("working on it".utf8))
        #expect(await monitor.snapshot().activity == .running)
    }

    @Test("A silent command is still working")
    func silentCommandIsRunning() async throws {
        // The counterpart: `sleep` and a quiet `make` never draw anything, and
        // are busy for exactly as long as they hold the foreground.
        #expect(!TerminalSessionMonitor.isInteractive("sleep"))
        #expect(!TerminalSessionMonitor.isInteractive("make"))
        #expect(TerminalSessionMonitor.isInteractive("claude"))
        #expect(TerminalSessionMonitor.isInteractive("Claude Code"))
        #expect(TerminalSessionMonitor.isInteractive("nvim"))
    }

    @Test("A failing command turns the tab's dot red, end to end in a real zsh")
    func realShellReportsFailure() async throws {
        let support = FileManager.default.temporaryDirectory
            .appendingPathComponent("ocarina-si-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: support) }

        let environment = ShellIntegration.environment(
            forShell: "/bin/zsh",
            supportDirectory: support
        )

        // The monitor is built after the pty, so output is buffered until then.
        let box = MonitorBox()
        let pty = try PTYProcess(
            executable: "/bin/zsh",
            arguments: ["-l"],
            environment: environment
        ) { bytes in
            box.forward(bytes)
        }
        defer { pty.terminate() }

        let monitor = TerminalSessionMonitor(ptyDescriptor: pty.primaryDescriptor, shellName: "zsh")
        box.attach(monitor)

        // Let the login shell finish starting before typing at it.
        try? await Task.sleep(for: .milliseconds(1000))
        pty.write(Array("false\n".utf8))

        var activity: TabActivity = .idle
        for _ in 0..<liveProcessPollAttempts {
            activity = await monitor.snapshot().activity
            if case .failed = activity { break }
            try? await Task.sleep(for: .milliseconds(100))
        }
        #expect(activity == .failed(exitCode: 1))

        pty.write(Array("true\n".utf8))
        for _ in 0..<liveProcessPollAttempts {
            activity = await monitor.snapshot().activity
            if activity == .succeeded { break }
            try? await Task.sleep(for: .milliseconds(100))
        }
        #expect(activity == .succeeded)
    }
}

/// Bridges the pty's background read callback to the monitor actor.
private final class MonitorBox: @unchecked Sendable {
    private let lock = NSLock()
    private var monitor: TerminalSessionMonitor?
    private var pending: [[UInt8]] = []

    func attach(_ monitor: TerminalSessionMonitor) {
        lock.lock()
        self.monitor = monitor
        let backlog = pending
        pending = []
        lock.unlock()
        Task { for chunk in backlog { await monitor.ingest(chunk) } }
    }

    func forward(_ bytes: [UInt8]) {
        lock.lock()
        guard let monitor else {
            pending.append(bytes)
            lock.unlock()
            return
        }
        lock.unlock()
        Task { await monitor.ingest(bytes) }
    }
}

/// How long a test waits for a freshly spawned process to show up as the
/// foreground one.
///
/// It was 40 attempts — two seconds — which is ample for one test and not
/// nearly enough for the whole suite. These tests spawn real processes on real
/// ptys and the runner runs them in parallel, so under that load `python3`
/// routinely took longer than two seconds to be up and visible through
/// `tcgetpgrp`: the suite failed roughly one run in three, always on whichever
/// live-process test happened to be unlucky, and always passed on its own.
///
/// The loop exits the moment the process appears, so a longer ceiling costs
/// nothing when the machine is quiet. Six seconds is a timeout, not a wait.
let liveProcessPollAttempts = 120
