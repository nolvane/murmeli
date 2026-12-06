import CoreAudio
import Foundation
import MurmeliKit

/// Mutes the sound output while you dictate (#74, D-37), so music or a video doesn't play on while you speak.
/// Only Core Audio's mute switch of the default output device is used; the volume is never read or changed.
/// What Murmeli muted is saved before muting, so a quit or a crash is undone at the next start.
@MainActor
final class OutputMuter {
    private static let recordKey = "muteRecord"

    private let defaults: UserDefaults
    private var pending: DispatchWorkItem?

    init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    /// Mutes the default output after `delay` (the start sound plays first), unless `stillWanted` says the
    /// dictation ended meanwhile. A mute that is still waiting is replaced.
    func mute(after delay: TimeInterval, stillWanted: @escaping @MainActor () -> Bool) {
        pending?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self, stillWanted() else { return }
                self.pending = nil
                self.muteNow()
            }
        }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    /// Ends the muting of a dictation: a mute still waiting is dropped, and the device Murmeli muted is
    /// unmuted unless the user unmuted it meanwhile. Also at the start, for a record left by a quit or crash.
    func restore() {
        pending?.cancel()
        pending = nil
        guard let record = savedRecord() else { return }
        let device = OutputDevice.withUID(record.deviceUID)
        if MuteRule.shouldUnmute(record: record, isMuted: device?.isMuted) {
            device?.setMuted(false)
            Log.audio.info("Sound output unmuted after dictating")
        }
        defaults.removeObject(forKey: Self.recordKey)
    }

    private func muteNow() {
        // A record still there belongs to a mute not undone yet: undo it first, never stack two.
        if savedRecord() != nil { restore() }
        guard let device = OutputDevice.defaultOutput(), let uid = device.uid,
              MuteRule.shouldMute(isMuted: device.isMuted, canMute: device.canMute)
        else { return }
        // Saved before muting: a crash right after still leaves the record for the next start.
        if let data = try? JSONEncoder().encode(MuteRecord(deviceUID: uid)) {
            defaults.set(data, forKey: Self.recordKey)
        }
        if device.setMuted(true) {
            Log.audio.info("Sound output muted while dictating")
        } else {
            defaults.removeObject(forKey: Self.recordKey)
        }
    }

    private func savedRecord() -> MuteRecord? {
        defaults.data(forKey: Self.recordKey).flatMap { try? JSONDecoder().decode(MuteRecord.self, from: $0) }
    }
}

/// An output device's mute switch (the main element of its output scope).
private struct OutputDevice {
    let id: AudioDeviceID

    static func defaultOutput() -> OutputDevice? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        var id = AudioDeviceID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &id) == noErr,
              id != kAudioObjectUnknown
        else { return nil }
        return OutputDevice(id: id)
    }

    static func withUID(_ uid: String) -> OutputDevice? {
        AudioDevices.allDeviceIDs()
            .first { AudioDevices.stringProperty($0, kAudioDevicePropertyDeviceUID) == uid }
            .map(OutputDevice.init)
    }

    var uid: String? { AudioDevices.stringProperty(id, kAudioDevicePropertyDeviceUID) }

    private var muteAddress: AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain)
    }

    /// `nil` when the device has no mute switch.
    var isMuted: Bool? {
        var address = muteAddress
        guard AudioObjectHasProperty(id, &address) else { return nil }
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &value) == noErr else { return nil }
        return value != 0
    }

    var canMute: Bool {
        var address = muteAddress
        var settable: DarwinBoolean = false
        guard AudioObjectHasProperty(id, &address),
              AudioObjectIsPropertySettable(id, &address, &settable) == noErr
        else { return false }
        return settable.boolValue
    }

    @discardableResult
    func setMuted(_ muted: Bool) -> Bool {
        var address = muteAddress
        var value: UInt32 = muted ? 1 : 0
        let status = AudioObjectSetPropertyData(id, &address, 0, nil, UInt32(MemoryLayout<UInt32>.size), &value)
        if status != noErr { Log.audio.error("Could not change the output's mute switch: \(status)") }
        return status == noErr
    }
}
