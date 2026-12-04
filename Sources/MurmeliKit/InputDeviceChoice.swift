import Foundation

/// Decides, before a dictation starts, which input device to record from, or that there is none (D-26).
///
/// Asking Core Audio first means a Mac without a microphone gets "No microphone found." on every press,
/// before the pill and the start sound, instead of relying on the audio engine to notice (#33).
public enum InputDeviceChoice {
    public struct Device: Equatable, Sendable {
        public let uid: String
        public let isAlive: Bool
        public let inputChannels: Int

        public init(uid: String, isAlive: Bool, inputChannels: Int) {
            self.uid = uid
            self.isAlive = isAlive
            self.inputChannels = inputChannels
        }

        /// Connected and able to record. Virtual devices count too: whatever can record is a microphone.
        public var canRecord: Bool { isAlive && inputChannels > 0 }
    }

    public enum Result: Equatable, Sendable {
        /// The microphone chosen in Settings.
        case preferred(String)
        /// The system's default input, as macOS picks it.
        case systemDefault
        /// Nothing that can record.
        case none
    }

    public static func choose(preferredUID: String?, defaultUID: String?, devices: [Device]) -> Result {
        func usable(_ uid: String?) -> Bool {
            guard let uid else { return false }
            return devices.contains { $0.uid == uid && $0.canRecord }
        }
        if let preferredUID, usable(preferredUID) { return .preferred(preferredUID) }
        if usable(defaultUID) { return .systemDefault }
        return .none
    }
}
