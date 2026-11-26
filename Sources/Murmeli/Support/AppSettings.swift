import Foundation
import MurmeliKit

/// User preferences, stored in `UserDefaults`.
@MainActor
final class AppSettings: ObservableObject {
    private enum Key {
        static let pushToTalk = "shortcut.pushToTalk"
        static let toggle = "shortcut.toggle"
        static let playSounds = "playSounds"
        static let livePreview = "livePreview"
        static let restoreClipboard = "restoreClipboard"
        static let smartSpacing = "smartSpacing"
        static let microphoneUID = "microphoneUID"
        static let hasLaunchedBefore = "hasLaunchedBefore"
    }

    private let defaults: UserDefaults

    /// `nil` means the shortcut is switched off.
    @Published var pushToTalk: Shortcut? { didSet { store(pushToTalk, forKey: Key.pushToTalk) } }
    @Published var toggle: Shortcut? { didSet { store(toggle, forKey: Key.toggle) } }
    @Published var playSounds: Bool { didSet { defaults.set(playSounds, forKey: Key.playSounds) } }
    @Published var livePreview: Bool { didSet { defaults.set(livePreview, forKey: Key.livePreview) } }
    @Published var restoreClipboard: Bool { didSet { defaults.set(restoreClipboard, forKey: Key.restoreClipboard) } }
    @Published var smartSpacing: Bool { didSet { defaults.set(smartSpacing, forKey: Key.smartSpacing) } }
    /// `nil` means the system default input.
    @Published var microphoneUID: String? { didSet { defaults.set(microphoneUID, forKey: Key.microphoneUID) } }

    let isFirstLaunch: Bool

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        pushToTalk = Self.loadShortcut(defaults, Key.pushToTalk, fallback: .defaultPushToTalk)
        toggle = Self.loadShortcut(defaults, Key.toggle, fallback: .defaultToggle)
        playSounds = defaults.object(forKey: Key.playSounds) as? Bool ?? true
        livePreview = defaults.object(forKey: Key.livePreview) as? Bool ?? true
        restoreClipboard = defaults.object(forKey: Key.restoreClipboard) as? Bool ?? true
        smartSpacing = defaults.object(forKey: Key.smartSpacing) as? Bool ?? true
        microphoneUID = defaults.string(forKey: Key.microphoneUID)
        isFirstLaunch = !defaults.bool(forKey: Key.hasLaunchedBefore)
        defaults.set(true, forKey: Key.hasLaunchedBefore)
    }

    // A missing key means "never set" (use the default); empty data means "switched off".
    private static func loadShortcut(_ defaults: UserDefaults, _ key: String, fallback: Shortcut) -> Shortcut? {
        guard let data = defaults.data(forKey: key) else { return fallback }
        if data.isEmpty { return nil }
        return (try? JSONDecoder().decode(Shortcut.self, from: data)) ?? fallback
    }

    private func store(_ shortcut: Shortcut?, forKey key: String) {
        let data = shortcut.flatMap { try? JSONEncoder().encode($0) } ?? Data()
        defaults.set(data, forKey: key)
    }
}
