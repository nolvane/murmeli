import AppKit
import MurmeliKit
import ServiceManagement

/// Murmeli's own sounds (#150, D-77): a soft click on start, a lower one on stop, two low clicks on an error,
/// made in code (`MarmotSounds`). Each falls back to the macOS sound it replaced if it can't be made.
@MainActor
enum Sounds {
    static func playStart() { play(.start, fallback: "Morse", volume: 0.25) }
    static func playStop() { play(.stop, fallback: "Pop", volume: 0.3) }
    static func playError() { play(.error, fallback: "Basso", volume: 0.3) }
    /// How long the start sound plays, so muting the output waits for it (#74), with 0.15 s more for the output to
    /// start (a first play, Bluetooth headphones), so muting never cuts the click's tail.
    static var startDuration: TimeInterval { MarmotSounds.duration(.start) + 0.15 }

    /// Makes the sounds once at launch, so the first dictation's click plays without delay.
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
@MainActor
enum LaunchAtLogin {
    /// Stand-ins on `demo check`, which never changes the login items.
    static var standIn: (isEnabled: () -> Bool, set: (Bool) throws -> Void)?

    static var isEnabled: Bool { standIn?.isEnabled() ?? (SMAppService.mainApp.status == .enabled) }

    static func set(_ enabled: Bool) throws {
        if let standIn { return try standIn.set(enabled) }
        if enabled {
            try SMAppService.mainApp.register()
        } else {
            try SMAppService.mainApp.unregister()
        }
    }
}

/// Quits and opens the app again, for example to switch the interface language.
@MainActor
enum AppRelauncher {
    private static var reopens = false

    static func relaunch() {
        reopens = true
        NSApp.terminate(nil)
    }

    /// The quit was cancelled (a note or a meeting that isn't saved): a later quit doesn't open Murmeli again (#282).
    static func cancel() { reopens = false }

    /// While quitting for real: a short-lived shell opens the app once this process has ended, however long that takes, so
    /// two copies never compete for the shortcuts and a meeting has time to be saved (#282, D-144).
    static func reopenAfterQuit() {
        guard reopens else { return }
        let process = reopener(after: ProcessInfo.processInfo.processIdentifier, open: Bundle.main.bundlePath)
        do { try process.run() } catch {
            Log.app.error("Relaunch failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    static func reopener(after pid: pid_t, open path: String, with tool: String = "/usr/bin/open") -> Process {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        // Full paths and an empty environment: nothing inherited from whoever started Murmeli
        // (PATH, shell options) changes what the shell runs.
        process.arguments = ["-c", "while /bin/kill -0 \"$1\" 2>/dev/null; do /bin/sleep 0.2; done; \"$2\" \"$0\"", path, "\(pid)", tool]
        process.environment = [:]
        return process
    }
}
