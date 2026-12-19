import Foundation
import Observation

/// Settings kept in UserDefaults. Nothing about Drew's records may ever go here.
@MainActor
@Observable
final class AppSettings {
    static let idleMinuteChoices = [1, 2, 5, 10, 15, 30]
    private static let defaultIdleMinutes = 5

    private enum Key {
        static let idleMinutes = "idleMinutes"
        static let hidesFromScreenSharing = "hidesFromScreenSharing"
    }

    var idleMinutes: Int {
        didSet { defaults.set(idleMinutes, forKey: Key.idleMinutes) }
    }

    var hidesFromScreenSharing: Bool {
        didSet { defaults.set(hidesFromScreenSharing, forKey: Key.hidesFromScreenSharing) }
    }

    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let savedMinutes = defaults.integer(forKey: Key.idleMinutes)
        idleMinutes = Self.idleMinuteChoices.contains(savedMinutes) ? savedMinutes : Self.defaultIdleMinutes
        hidesFromScreenSharing = defaults.object(forKey: Key.hidesFromScreenSharing) as? Bool ?? true
    }
}
