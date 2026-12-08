import AppKit
import ServiceManagement

enum Sounds {
    /// Morse reads as "listening", not as an error (#13). Its peak is about 2.6 dB above Pop's, so it
    /// plays a little quieter to sound as loud as the stop sound.
    static func playStart() { play("Morse", volume: 0.25) }
    static func playStop() { play("Pop", volume: 0.3) }
    static func playError() { play("Basso", volume: 0.3) }
    /// How long the start sound plays, so muting the output waits for it (#74).
    static var startDuration: TimeInterval { NSSound(named: NSSound.Name("Morse"))?.duration ?? 0.7 }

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
        // Full paths and an empty environment: nothing inherited from whoever started Murmeli
        // (PATH, shell options) changes what the shell runs.
        process.arguments = ["-c", "/bin/sleep 1; /usr/bin/open \"$0\"", Bundle.main.bundlePath]
        process.environment = [:]
        do {
            try process.run()
            NSApp.terminate(nil)
        } catch {
            Log.app.error("Relaunch failed: \(error.localizedDescription, privacy: .public)")
        }
    }
}
