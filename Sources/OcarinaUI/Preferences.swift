import Foundation
import Observation

/// How the window is arranged and what launch does, as the person set it.
@MainActor
@Observable
public final class Preferences {
    public enum TabPlacement: String, CaseIterable, Sendable {
        case left, top
    }

    public var tabPlacement: TabPlacement {
        didSet { defaults.set(tabPlacement.rawValue, forKey: Key.placement) }
    }
    public var showsTabs: Bool {
        didSet { defaults.set(showsTabs, forKey: Key.tabs) }
    }
    public var showsNotes: Bool {
        didSet { defaults.set(showsNotes, forKey: Key.notes) }
    }
    /// The strip under the terminal for speaking instead of typing.
    public var showsVoice: Bool {
        didSet { defaults.set(showsVoice, forKey: Key.voice) }
    }
    /// On, launch opens the tabs you quit with. Off, it opens a fresh one.
    /// Pinned tabs come back either way.
    public var restoresSession: Bool {
        didSet { defaults.set(restoresSession, forKey: Key.restore) }
    }

    private enum Key {
        static let placement = "ocarina.tabs.placement"
        static let tabs = "ocarina.tabs.visible"
        static let notes = "ocarina.notes.visible"
        static let voice = "ocarina.voice.visible"
        static let restore = "ocarina.session.restore"
    }

    @ObservationIgnored private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        tabPlacement = defaults.string(forKey: Key.placement)
            .flatMap(TabPlacement.init(rawValue:)) ?? .left
        showsTabs = defaults.object(forKey: Key.tabs) as? Bool ?? true
        showsNotes = defaults.object(forKey: Key.notes) as? Bool ?? true
        showsVoice = defaults.object(forKey: Key.voice) as? Bool ?? true
        restoresSession = defaults.object(forKey: Key.restore) as? Bool ?? true
    }
}
