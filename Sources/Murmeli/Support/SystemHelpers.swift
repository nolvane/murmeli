import AppKit
import MurmeliKit
import ServiceManagement

/// Murmeli's own sounds (#150, D-77): a rising marmot whistle on start, a falling one on stop, a low tone on an error,
/// made in code (`MarmotSounds`). Each falls back to the macOS sound it replaced if it can't be made.
@MainActor
enum Sounds {
    static func playStart() { play(.start, fallback: "Morse", volume: 0.25) }
    static func playStop() { play(.stop, fallback: "Pop", volume: 0.3) }
    static func playError() { play(.error, fallback: "Basso", volume: 0.3) }
    /// How long the start sound plays, so muting the output waits for it (#74), with 0.15 s more for the output to
    /// start (a first play, Bluetooth headphones), so muting never cuts the whistle's tail.
    static var startDuration: TimeInterval { MarmotSounds.duration(.start) + 0.15 }

    /// Makes the sounds once at launch, so the first dictation's whistle starts without delay.
    static func prepare() {
        for kind in MarmotSounds.Kind.allCases where made[kind] == nil { made[kind] = NSSound(data: MarmotSounds.wav(kind)) }
    }

    /// Made once; a copy plays each time, so quick dictations in a row neither cut a sound off nor stack it.
    private static var made: [MarmotSounds.Kind: NSSound] = [:]

    @MainActor
    private static func play(_ kind: MarmotSounds.Kind, fallback: String, volume: Float) {
        if made[kind] == nil { made[kind] = NSSound(data: MarmotSounds.wav(kind)) }
        if let sound = made[kind]?.copy() as? NSSound {
            sound.volume = MarmotSounds.volume
            sound.play()
            return
        }
        guard let sound = NSSound(named: NSSound.Name(fallback))?.copy() as? NSSound else { return }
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
