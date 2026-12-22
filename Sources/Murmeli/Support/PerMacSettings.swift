import Foundation

/// Settings macOS keeps for this user on this Mac only (`Library/Preferences/ByHost`), so an installation copied to another
/// Mac starts without them (#280, D-142).
struct PerMacSettings {
    let string: (String) -> String?
    let set: (String, String) -> Void

    static let system = PerMacSettings(
        string: { key in
            CFPreferencesCopyValue(key as CFString, kCFPreferencesCurrentApplication, kCFPreferencesCurrentUser,
                                   kCFPreferencesCurrentHost) as? String
        },
        set: { value, key in
            CFPreferencesSetValue(key as CFString, value as CFString, kCFPreferencesCurrentApplication, kCFPreferencesCurrentUser,
                                  kCFPreferencesCurrentHost)
            CFPreferencesSynchronize(kCFPreferencesCurrentApplication, kCFPreferencesCurrentUser, kCFPreferencesCurrentHost)
        })

    /// For UI checks and previews with throwaway settings: nothing is written outside them.
    static func inside(_ defaults: UserDefaults) -> PerMacSettings {
        PerMacSettings(string: { defaults.string(forKey: "perMac." + $0) }, set: { defaults.set($0, forKey: "perMac." + $1) })
    }
}
