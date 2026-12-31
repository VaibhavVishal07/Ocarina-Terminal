import AppKit
import Foundation
import OcarinaTerminalContext
import Testing
@testable import OcarinaUI

@MainActor
@Suite("Menu bar status")
struct ActivityStatusTests {
    private let states: [TabActivity] = [
        .idle, .running, .succeeded, .needsYou, .failed(exitCode: 127),
    ]

    @Test("Every state has its own words, short enough for a menu bar")
    func words() {
        let words = states.map(ActivityStatusItem.title(for:))
        #expect(Set(words).count == states.count)
        #expect(words.allSatisfy { $0.count <= 14 })
        #expect(ActivityStatusItem.title(for: .failed(exitCode: 127)).contains("127"))
    }

    @Test("Every state has a symbol the system can draw")
    func symbols() {
        let names = states.map(ActivityStatusItem.symbolName(for:))
        #expect(Set(names).count == states.count)
        for name in names {
            #expect(NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil, "\(name)")
        }
    }

    @Test("The tooltip names the tab it is about")
    func tooltip() {
        let words = ActivityStatusItem.tooltip(
            for: .running, reading: .init(activity: .running, task: "Portfolio", usage: nil)
        )
        #expect(words.contains("Ocarina") && words.contains("Portfolio"))
    }

    @Test("The countdown reads in hours until there are none left")
    func countdown() {
        let now = Date()
        #expect(ActivityStatusItem.countdown(to: now.addingTimeInterval(3 * 3600 + 120), from: now) == "3h 2m")
        #expect(ActivityStatusItem.countdown(to: now.addingTimeInterval(540), from: now) == "9m")
        #expect(ActivityStatusItem.countdown(to: now.addingTimeInterval(-9), from: now) == "0m")
    }

    @Test("Clock times are AM and PM")
    func clock() {
        var parts = DateComponents(year: 2026, month: 12, day: 31, hour: 17, minute: 5)
        #expect(ClockTime.string(from: Calendar.current.date(from: parts)!) == "5:05 PM")
        parts.hour = 0
        #expect(ClockTime.string(from: Calendar.current.date(from: parts)!) == "12:05 AM")
    }
}
