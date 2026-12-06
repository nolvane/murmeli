import Foundation

/// The output Murmeli muted for a dictation (#74, D-37): saved before muting, so a quit or a crash can be
/// undone at the next start. Only written when the output was not muted before.
public struct MuteRecord: Codable, Equatable, Sendable {
    /// Core Audio UID of the device that was muted, so a device switched during the dictation is not touched.
    public var deviceUID: String

    public init(deviceUID: String) {
        self.deviceUID = deviceUID
    }
}

/// When Murmeli mutes and unmutes the sound output while you dictate (#74, D-37). Murmeli only undoes its
/// own muting: an output that was muted before stays muted, and one the user unmuted meanwhile is left alone.
public enum MuteRule {
    /// Mutes only an output that can be muted and is not muted yet.
    public static func shouldMute(isMuted: Bool?, canMute: Bool) -> Bool {
        canMute && isMuted == false
    }

    /// Unmutes only the device Murmeli muted, while it still exists and is still muted. `isMuted` is that
    /// device's state now, `nil` when the device is gone.
    public static func shouldUnmute(record: MuteRecord?, isMuted: Bool?) -> Bool {
        record != nil && isMuted == true
    }
}
