#if MURMELI_TEST_HOOKS
import AppKit
import FluidAudio
import MurmeliKit

/// The end-to-end dictation test (#45, D-28): `Murmeli --test-session <folder>` runs the real app with
/// throwaway settings, an in-memory history, a dictionary in that folder and fixed test shortcuts, records
/// from `clip.aiff` in that folder instead of a microphone, and appends each step to `steps.log` there.
/// Compiled only into test builds (`TEST_HOOKS=1 scripts/build-app.sh`); release builds never contain it,
/// which Local CI checks by the marker below.
struct TestSession {
    /// Found in a binary only if it contains the test hooks.
    static let marker = "MURMELI_TEST_HOOKS_ACTIVE"

    /// Unlike the defaults (right ⌥, ⌥⇧Space), so they never clash with an installed copy.
    static let pushToTalk = Shortcut.modifierKey(.rightControl)
    /// ⌃⌥⇧F19.
    static let toggle = Shortcut.combo(keyCode: 80, modifiers: [.control, .option, .shift])

    let folder: URL

    var clipURL: URL { folder.appendingPathComponent("clip.aiff") }
    var dictionaryURL: URL { folder.appendingPathComponent("Dictionary.txt") }
    private var logURL: URL { folder.appendingPathComponent("steps.log") }

    /// The session of `--test-session <folder>`, if given.
    static func from(_ arguments: [String]) -> TestSession? {
        guard let index = arguments.firstIndex(of: "--test-session"), index + 1 < arguments.count else { return nil }
        return TestSession(folder: URL(fileURLWithPath: arguments[index + 1], isDirectory: true))
    }

    /// Appends one step line; the harness waits for these.
    func log(_ step: String) {
        let line = Data("\(step)\n".utf8)
        if let handle = try? FileHandle(forWritingTo: logURL) {
            handle.seekToEndOfFile()
            handle.write(line)
            try? handle.close()
        } else {
            try? line.write(to: logURL)
        }
    }
}

/// Plays a clip in real time into the same 16 kHz buffer the microphone fills, so holds, the live preview
/// and the release behave as when speaking. After the clip it delivers silence until stopped.
final class FileAudioSource: AudioCapturing, @unchecked Sendable {
    var onLevel: ((Float) -> Void)?
    var onInterrupted: (() -> Void)?

    private let clip: [Float]
    private let lock = NSLock()
    private var samples: [Float] = []
    private var timer: Timer?
    private var started = Date()

    init(clipURL: URL) {
        clip = (try? AudioConverter().resampleAudioFile(clipURL)) ?? []
    }

    var isRecording: Bool { timer != nil }

    var sampleCount: Int {
        lock.lock(); defer { lock.unlock() }
        return samples.count
    }

    func start(deviceUID: String?) throws {
        _ = stop()
        started = Date()
        let timer = Timer(timeInterval: 0.02, repeats: true) { [weak self] _ in self?.deliver() }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    @discardableResult
    func stop() -> [Float] {
        timer?.invalidate()
        timer = nil
        let result = snapshot()
        lock.lock()
        samples = []
        lock.unlock()
        return result
    }

    func snapshot() -> [Float] {
        lock.lock(); defer { lock.unlock() }
        return samples
    }

    private func deliver() {
        let due = Int(Date().timeIntervalSince(started) * AudioRecorder.sampleRate)
        lock.lock()
        let from = samples.count
        if due > from {
            let fromClip = from < clip.count ? Array(clip[from..<min(due, clip.count)]) : []
            samples += fromClip + [Float](repeating: 0, count: due - from - fromClip.count)
        }
        lock.unlock()
        onLevel?(from < clip.count ? 0.4 : 0)
    }
}
#endif
