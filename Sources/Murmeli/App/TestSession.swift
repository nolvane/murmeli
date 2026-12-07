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
    /// ⌃⌥⇧F18, the voice note (#85).
    static let note = Shortcut.combo(keyCode: 79, modifiers: [.control, .option, .shift])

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

/// Checks the page read of website rules (#79, D-40) in a real browser: `Murmeli --test-page-host <host> <file>`
/// reads the front browser's page for up to 10 s and writes to the file only whether the app counts as a
/// browser, whether a host was read and whether it is the expected one, never the host itself.
struct PageHostProbe {
    let expected: String
    let output: URL

    static func from(_ arguments: [String]) -> PageHostProbe? {
        guard let index = arguments.firstIndex(of: "--test-page-host"), index + 2 < arguments.count else { return nil }
        return PageHostProbe(expected: arguments[index + 1], output: URL(fileURLWithPath: arguments[index + 2]))
    }

    @MainActor
    func run() {
        let expected = expected
        let output = output
        Task {
            let result = await Task.detached { () -> String in
                // The browser may still be coming to the front.
                var browser = false
                var host: String?
                for _ in 0..<20 where host == nil {
                    let front = NSWorkspace.shared.frontmostApplication
                    browser = front?.bundleIdentifier.map { AccessibilityReader.browserBundleIDs().contains($0) } ?? false
                    if let processID = front?.processIdentifier { _ = AccessibilityReader.requestAccessibilityOnce(of: processID) }
                    host = browser ? AccessibilityReader.focusedPageHost() : nil
                    if host == nil { try? await Task.sleep(for: .milliseconds(500)) }
                }
                return "browser \(browser ? "yes" : "no"); host read \(host != nil ? "yes" : "no"); "
                    + "matches \(host == expected ? "yes" : "no")\n"
            }.value
            try? Data(result.utf8).write(to: output)
            NSApp.terminate(nil)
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
