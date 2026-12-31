import Foundation
import IOKit.ps
import IOKit.pwr_mgt
import Observation

/// Takes and gives back the system's "do not let the display sleep" assertion.
///
/// Injected, so tests can drive `SleepGuard` without asking real power
/// management to keep the machine awake for the length of a test run.
@MainActor
public protocol DisplaySleepAssertion {
    /// The new assertion's id, or nil if the system refused it.
    func create(reason: String) -> IOPMAssertionID?
    func release(_ id: IOPMAssertionID)
}

/// The real thing: the same assertion `caffeinate -d` holds.
public struct IOKitDisplaySleepAssertion: DisplaySleepAssertion {
    public init() {}

    public func create(reason: String) -> IOPMAssertionID? {
        var id = IOPMAssertionID(0)
        let result = IOPMAssertionCreateWithName(
            kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
            IOPMAssertionLevel(kIOPMAssertionLevelOn),
            reason as CFString,
            &id
        )
        return result == kIOReturnSuccess ? id : nil
    }

    public func release(_ id: IOPMAssertionID) {
        IOPMAssertionRelease(id)
    }
}

/// Whether shutting the lid puts the Mac to sleep.
@MainActor
public protocol LidSleepSwitch {
    /// False if the system refused.
    func setSleepsOnClose(_ sleeps: Bool) -> Bool
}

/// The kernel's own switch, which needs no password. No power assertion covers
/// a closed lid.
///
/// Nothing undoes it when the app that threw it dies, and a laptop that will
/// not sleep in a bag is a hot one. So a second copy of this executable waits on
/// a pipe that closes with the app, however the app ends, and puts it back.
@MainActor
public final class IOKitLidSleepSwitch: LidSleepSwitch {
    public nonisolated static let guardArgument = "--restore-lid-sleep"
    private var watcher: Process?

    public init() {}

    public func setSleepsOnClose(_ sleeps: Bool) -> Bool {
        if !sleeps, watcher?.isRunning != true { guard startWatcher() else { return false } }
        return Self.throwSwitch(sleeps: sleeps)
    }

    private func startWatcher() -> Bool {
        guard let executable = Bundle.main.executableURL else { return false }
        let process = Process()
        let pipe = Pipe()
        // Or every shell opened from here on would hold it open too.
        _ = fcntl(pipe.fileHandleForWriting.fileDescriptor, F_SETFD, FD_CLOEXEC)
        process.executableURL = executable
        process.arguments = [Self.guardArgument]
        process.standardInput = pipe
        guard (try? process.run()) != nil else { return false }
        watcher = process
        return true
    }

    /// What the second copy does instead of being an app.
    public nonisolated static func waitThenRestore() {
        _ = FileHandle.standardInput.readDataToEndOfFile()
        _ = throwSwitch(sleeps: true)
    }

    private nonisolated static func throwSwitch(sleeps: Bool) -> Bool {
        let connection = IOPMFindPowerManagement(kIOMainPortDefault)
        guard connection != 0 else { return false }
        defer { IOServiceClose(connection) }
        var disabled: UInt64 = sleeps ? 0 : 1
        return IOConnectCallScalarMethod(
            connection, UInt32(kPMSetClamshellSleepState), &disabled, 1, nil, nil
        ) == kIOReturnSuccess
    }
}

/// Keeps the Mac awake for as long as Ocarina is open.
///
/// A terminal is usually waiting on something long — a build, a test run, an
/// agent working through a task — and a display that sleeps through it is never
/// what was wanted. So this is on by default rather than something to remember
/// to switch on, which is the whole reason people keep a `caffeinate` running
/// in a spare tab.
///
/// The assertion is named, so `pmset -g assertions` reports that it is Ocarina
/// holding the machine awake instead of leaving it a mystery.
@MainActor
@Observable
public final class SleepGuard {
    /// On until turned off, and kept. Turning it off gives the assertion back
    /// immediately.
    public var isEnabled: Bool {
        didSet {
            guard isEnabled != oldValue else { return }
            defaults.set(isEnabled, forKey: Self.awakeKey)
            if isEnabled { take() } else { drop() }
            syncLid()
        }
    }

    /// Stay awake with the lid shut as well. Off until asked for, and kept.
    public var coversClosedLid: Bool {
        didSet {
            guard coversClosedLid != oldValue else { return }
            defaults.set(coversClosedLid, forKey: Self.lidKey)
            if coversClosedLid { isEnabled = true }
            syncLid()
        }
    }

    /// Whether shutting the lid would really leave the Mac running.
    public private(set) var isHoldingLid = false

    private static let awakeKey = "ocarina.awake.isOn"
    private static let lidKey = "ocarina.awake.lidClosed"
    /// Below this, on battery, the lid sleeps the Mac as usual: running flat
    /// loses more than sleeping does.
    static let lowBattery = 10

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let lid: LidSleepSwitch
    @ObservationIgnored private let battery: () -> Int?
    @ObservationIgnored private var check: Task<Void, Never>?

    /// Whether an assertion is actually held. This is not the same as
    /// `isEnabled`: the system can refuse one, and the UI should not claim the
    /// Mac is being kept awake when it is not.
    public private(set) var isHolding = false

    @ObservationIgnored private var assertionID: IOPMAssertionID?
    @ObservationIgnored private let assertion: DisplaySleepAssertion
    @ObservationIgnored private let reason: String

    public init(
        assertion: DisplaySleepAssertion = IOKitDisplaySleepAssertion(),
        reason: String = AppIdentity.sleepReason,
        isEnabled: Bool = true,
        defaults: UserDefaults = .standard,
        lid: LidSleepSwitch? = nil,
        battery: @escaping () -> Int? = SleepGuard.chargeOnBattery
    ) {
        self.defaults = defaults
        self.lid = lid ?? IOKitLidSleepSwitch()
        self.battery = battery
        coversClosedLid = defaults.bool(forKey: Self.lidKey)
        self.assertion = assertion
        self.reason = reason
        // Property observers do not run during init, so nothing is taken until
        // `start()`. The app decides when the assertion begins.
        self.isEnabled = defaults.object(forKey: Self.awakeKey) as? Bool ?? isEnabled
    }

    /// Takes the assertion if enabled. Safe to call more than once.
    public func start() {
        guard isEnabled else { return }
        take()
        syncLid()
    }

    /// Gives everything back.
    public func stop() {
        drop()
        check?.cancel()
        check = nil
        releaseLid()
    }

    /// Puts the lid where the settings and the battery say it should be, and
    /// looks again every minute while it is wanted.
    func syncLid() {
        guard isEnabled, coversClosedLid else {
            check?.cancel()
            check = nil
            return releaseLid()
        }
        if let charge = battery(), charge <= Self.lowBattery {
            releaseLid()
        } else {
            isHoldingLid = lid.setSleepsOnClose(false)
        }
        guard check == nil else { return }
        check = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))
                guard !Task.isCancelled else { return }
                self?.syncLid()
            }
        }
    }

    private func releaseLid() {
        guard isHoldingLid else { return }
        _ = lid.setSleepsOnClose(true)
        isHoldingLid = false
    }

    /// Percent left, or nil on mains power.
    public nonisolated static func chargeOnBattery() -> Int? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() as String? == kIOPMBatteryPowerKey,
              let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef]
        else { return nil }
        return sources.lazy.compactMap {
            (IOPSGetPowerSourceDescription(info, $0)?.takeUnretainedValue() as? [String: Any])?[
                kIOPSCurrentCapacityKey] as? Int
        }.first
    }

    private func take() {
        // Never stack assertions: a second id would have to be released twice,
        // and the first would outlive every attempt to switch this off.
        guard assertionID == nil else { return }
        assertionID = assertion.create(reason: reason)
        isHolding = assertionID != nil
    }

    private func drop() {
        guard let id = assertionID else { return }
        assertion.release(id)
        assertionID = nil
        isHolding = false
    }
}
