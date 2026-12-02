import Foundation

/// The value of a setting whose default changed between versions (D-20).
///
/// Version 1.0.0 computed its defaults on every launch and never saved them, so an installation that
/// never changed a setting has no stored value. Such an installation keeps the old default, saved once;
/// a new installation gets the new default, also saved, so its second launch can't be taken for an
/// old installation.
public enum SettingDefault {
    public struct Resolved<Value> {
        public let value: Value
        /// Whether the value has to be saved now.
        public let save: Bool

        public init(value: Value, save: Bool) {
            self.value = value
            self.save = save
        }
    }

    public static func resolve<Value>(stored: Value?, isFirstLaunch: Bool, legacy: () -> Value,
                                      current: Value) -> Resolved<Value> {
        if let stored { return Resolved(value: stored, save: false) }
        return Resolved(value: isFirstLaunch ? current : legacy(), save: true)
    }
}
