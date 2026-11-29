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

/// Quits and opens the app again, for example to switch the interface language.
enum AppRelauncher {
    @MainActor
    static func relaunch() {
        // A short-lived shell reopens the app once this process has quit, so the two instances
        // never compete for the shortcuts.
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        // Full paths, so nothing found through an inherited PATH runs in the app's place.
        process.arguments = ["-c", "/bin/sleep 1; /usr/bin/open \"$0\"", Bundle.main.bundlePath]
        do {
            try process.run()
            NSApp.terminate(nil)
        } catch {
            Log.app.error("Relaunch failed: \(error.localizedDescription, privacy: .public)")
        }
    }
}
