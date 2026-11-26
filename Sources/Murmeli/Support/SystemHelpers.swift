import AppKit
import ServiceManagement

enum Sounds {
    static func playStart() { play("Tink", volume: 0.35) }
    static func playStop() { play("Pop", volume: 0.3) }
    static func playError() { play("Basso", volume: 0.3) }

    private static func play(_ name: String, volume: Float) {
        guard let sound = NSSound(named: NSSound.Name(name))?.copy() as? NSSound else { return }
        sound.volume = volume
        sound.play()
    }
}

/// Launch at login through `SMAppService` (macOS 13+). Works for apps in /Applications.
enum LaunchAtLogin {
    static var isEnabled: Bool { SMAppService.mainApp.status == .enabled }

    static func set(_ enabled: Bool) throws {
        if enabled {
            try SMAppService.mainApp.register()
        } else {
            try SMAppService.mainApp.unregister()
        }
    }
}
