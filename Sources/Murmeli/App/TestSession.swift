#if MURMELI_TEST_HOOKS
import AppKit
import FluidAudio
import MurmeliKit
import Sparkle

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
    /// ⌃⌥⇧F17, the translate shortcut (#65).
    static let translate = Shortcut.combo(keyCode: 64, modifiers: [.control, .option, .shift])
    /// ⌃⌥⇧F16, read aloud (#132).
    static let readAloud = Shortcut.combo(keyCode: 106, modifiers: [.control, .option, .shift])

    /// The stand-ins of the rewriting check (#95, D-43): no rule, an app rule, and a "browser" with a website rule.
    static let ruleAppBundleID = "io.github.nolvane.murmeli.test.rule"
    static let browserBundleID = "io.github.nolvane.murmeli.test.web"
    static let websiteHost = "rewrite-test.example"
    /// `--test-rewriting-by-app`: rewriting by app on, with the rules above and the notes style formal (#95).
    static let rewriting = CommandLine.arguments.contains("--test-rewriting-by-app")
    /// `--test-no-microphone`: the microphone check runs (D-26) and finds no device (#98).
    static let noMicrophone = CommandLine.arguments.contains("--test-no-microphone")
    /// `--test-combination-hold`: push-to-talk is the combination ⌃⌥⇧F15 (#283).
    static let combinationHold = CommandLine.arguments.contains("--test-combination-hold")
    static let combinationPushToTalk = Shortcut.combo(keyCode: 113, modifiers: [.control, .option, .shift])

    /// Whether this run is a test session (`--test-session`).
    static let isRunning = CommandLine.arguments.contains("--test-session")

    /// Whether the front app's focused web page is `expected`, read the way a website rule reads it (D-40), up to
    /// 5 s while WebKit builds its page for Accessibility (#95). Yes/no only, never the host.
    static func pageHostLine(expected: String) async -> String {
        await Task.detached { () -> String in
            var host: String?
            for _ in 0..<10 where host != expected {
                let front = NSWorkspace.shared.frontmostApplication
                if let processID = front?.processIdentifier { _ = AccessibilityReader.requestAccessibilityOnce(of: processID) }
                host = AccessibilityReader.focusedPageHost()
                if host != expected { try? await Task.sleep(for: .milliseconds(500)) }
            }
            return "page host read \(host != nil ? "yes" : "no"), matches \(host == expected ? "yes" : "no")"
        }.value
    }

    let folder: URL

    var clipURL: URL { folder.appendingPathComponent("clip.aiff") }
    var dictionaryURL: URL { folder.appendingPathComponent("Dictionary.txt") }
    /// One command per line, written by the harness while the test build runs (#93, D-43).
    var commandsURL: URL { folder.appendingPathComponent("commands") }
    private var logURL: URL { folder.appendingPathComponent("steps.log") }

    /// The model folder of `--test-model-folder <folder>` (#93, D-43): the speech, keyword and rewriting models go
    /// there instead of the owner's folder. Derived from the arguments, never assigned later, so the models of
    /// `AppDelegate`'s stored properties, created before the test session starts, use it too.
    static let modelsOverride: URL? = value(after: "--test-model-folder").map { URL(fileURLWithPath: $0, isDirectory: true) }

    /// The download host of `--test-model-mirror <url>` (#93, D-43): only a local mirror, `http://127.0.0.1:<port>`.
    /// Anything else is refused, and with `--test-model-folder` set the models are then never downloaded from anywhere.
    static let registry: String? = value(after: "--test-model-mirror").flatMap(loopback)
    static var registryRefused: Bool { value(after: "--test-model-mirror") != nil && registry == nil }

    static func loopback(_ text: String) -> String? {
        guard let url = URL(string: text), url.scheme == "http", url.host == "127.0.0.1", let port = url.port,
              port > 0, url.path.isEmpty || url.path == "/", url.query == nil, url.user == nil else { return nil }
        return "http://127.0.0.1:\(port)"
    }

    private static func value(after flag: String) -> String? {
        let arguments = CommandLine.arguments
        guard let index = arguments.firstIndex(of: flag), index + 1 < arguments.count else { return nil }
        return arguments[index + 1]
    }

    /// "Murmeli Update Test" (#97, D-43): the update check's build, which Sparkle relaunches without arguments.
    static let updateBundleID = "io.github.nolvane.murmeli.updatetest"
    static var isUpdateSession: Bool { Bundle.main.bundleIdentifier == updateBundleID }

    /// The session of `--test-session <folder>`, if given. The update test's build reads it from its own settings
    /// domain instead (`MurmeliTestSession`, written by the check), so the relaunch after an update finds it too.
    static func from(_ arguments: [String]) -> TestSession? {
        if let index = arguments.firstIndex(of: "--test-session"), index + 1 < arguments.count {
            return TestSession(folder: URL(fileURLWithPath: arguments[index + 1], isDirectory: true))
        }
        if isUpdateSession, let path = UserDefaults.standard.string(forKey: "MurmeliTestSession") {
            return TestSession(folder: URL(fileURLWithPath: path, isDirectory: true))
        }
        return nil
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

/// The commands file of a test session (#93, D-43): the harness appends a line, the test build runs it once and
/// logs `command <name> done` or `command <name> unknown`. Read every 0.2 s; only complete lines count.
@MainActor
final class TestCommands {
    private let session: TestSession
    private var handlers: [String: ([String]) -> Void]
    private var done = 0
    private var timer: Timer?

    init(session: TestSession, handlers: [String: ([String]) -> Void]) {
        self.session = session
        self.handlers = handlers
    }

    func start() {
        // Lines from an earlier run on the same folder were for that run.
        if let text = try? String(contentsOf: session.commandsURL, encoding: .utf8) {
            done = text.components(separatedBy: "\n").count - 1
        }
        let timer = Timer(timeInterval: 0.2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func poll() {
        guard let text = try? String(contentsOf: session.commandsURL, encoding: .utf8) else { return }
        var lines = text.components(separatedBy: "\n")
        // The last piece has no line break yet: still being written.
        lines.removeLast()
        while done < lines.count {
            // Split on single spaces with empty pieces kept, so a path with double or trailing spaces survives
            // the join in its handler.
            let line = lines[done]
            done += 1
            let words = line.isEmpty ? [] : line.split(separator: " ", omittingEmptySubsequences: false).map(String.init)
            guard let name = words.first, !name.isEmpty else { continue }
            guard let handler = handlers[name] else {
                session.log("command \(name) unknown")
                continue
            }
            session.log("command \(name) done")
            handler(Array(words.dropFirst()))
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

    private var clip: [Float]
    private let clipURL: URL
    private var clipDate: Date?
    private let lock = NSLock()
    private var samples: [Float] = []
    private var timer: Timer?
    private var started = Date()

    init(clipURL: URL) {
        self.clipURL = clipURL
        clip = (try? AudioConverter().resampleAudioFile(clipURL)) ?? []
        clipDate = Self.modified(clipURL)
    }

    private static func modified(_ url: URL) -> Date? {
        (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
    }

    var isRecording: Bool { timer != nil }

    var sampleCount: Int {
        lock.lock(); defer { lock.unlock() }
        return samples.count
    }

    /// The input is gone: `goOn` fails (#283).
    var isGone = false
    /// Where in the clip the recording goes on.
    private var offset = 0

    /// Another input: the clip goes on where it stopped, after what was recorded (#283, D-149).
    func goOn(deviceUID: String?) throws {
        timer?.invalidate()
        timer = nil
        if isGone { throw RecorderError.noInputDevice }
        offset = sampleCount
        run()
    }

    func start(deviceUID: String?) throws {
        _ = stop()
        offset = 0
        // A clip the harness replaced, e.g. a German one for the translate shortcut (#65), is read again.
        if let date = Self.modified(clipURL), date != clipDate {
            clip = (try? AudioConverter().resampleAudioFile(clipURL)) ?? []
            clipDate = date
        }
        run()
    }

    private func run() {
        started = Date()
        let timer = Timer(timeInterval: 0.02, repeats: true) { [weak self] _ in self?.deliver() }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    /// Called when a running clip is stopped (#98): the test session logs it.
    var onStop: (() -> Void)?

    @discardableResult
    func stop() -> [Float] {
        if timer != nil { onStop?() }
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
        let due = offset + Int(Date().timeIntervalSince(started) * AudioRecorder.sampleRate)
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
/// How long the main thread was busy at most, while something works in the background (#95, D-31): a timer off
/// the main thread asks the main queue to answer every 16 ms and keeps the longest wait for the answer.
final class MainThreadWatch: @unchecked Sendable {
    private let lock = NSLock()
    private var longest: Double = 0
    private var stopped = false
    private let timer = DispatchSource.makeTimerSource(queue: DispatchQueue(label: "murmeli.test.main-thread-watch"))

    init() {
        timer.schedule(deadline: .now(), repeating: .milliseconds(16))
        timer.setEventHandler { [weak self] in
            let asked = CACurrentMediaTime()
            DispatchQueue.main.async {
                guard let self else { return }
                let waited = (CACurrentMediaTime() - asked) * 1000
                self.lock.lock()
                if !self.stopped { self.longest = max(self.longest, waited) }
                self.lock.unlock()
            }
        }
        timer.resume()
    }

    /// Ends the watch: the longest wait in whole milliseconds.
    func stop() -> Int {
        timer.cancel()
        lock.lock()
        stopped = true
        let result = Int(longest.rounded())
        lock.unlock()
        return result
    }
}
/// What Sparkle does in the update check (#97, D-43), as step lines: versions and error codes, never text.
/// Lines before the session is ready wait in a buffer.
final class UpdateTestLog: NSObject, SPUUpdaterDelegate, @unchecked Sendable {
    static let shared = UpdateTestLog()
    private let lock = NSLock()
    private var waiting: [String] = []
    private var sink: ((String) -> Void)?

    func attach(_ log: @escaping (String) -> Void) {
        lock.lock()
        sink = log
        let lines = waiting
        waiting = []
        lock.unlock()
        lines.forEach(log)
    }

    private func log(_ line: String) {
        lock.lock()
        guard let sink else {
            waiting.append(line)
            lock.unlock()
            return
        }
        lock.unlock()
        sink(line)
    }

    func updater(_ updater: SPUUpdater, didFindValidUpdate item: SUAppcastItem) {
        log("update found \(item.displayVersionString) \(item.versionString)")
    }

    func updaterDidNotFindUpdate(_ updater: SPUUpdater) {
        log("update none")
    }

    func updater(_ updater: SPUUpdater, didAbortWithError error: Error) {
        log("update refused \((error as NSError).code)")
    }

    func updater(_ updater: SPUUpdater, didDownloadUpdate item: SUAppcastItem) {
        log("update downloaded")
    }

    func updater(_ updater: SPUUpdater, willInstallUpdate item: SUAppcastItem) {
        log("update installing")
    }

    /// Presses a button of Sparkle's window in this process by its English title (the update test runs in
    /// English). Returns the titles found when none matches.
    @MainActor
    static func press(_ titles: [String]) -> String {
        var found: [String] = []
        func visit(_ view: NSView) -> NSButton? {
            if let button = view as? NSButton, !button.title.isEmpty {
                found.append(button.title)
                if titles.contains(button.title), button.isEnabled { return button }
            }
            for subview in view.subviews {
                if let match = visit(subview) { return match }
            }
            return nil
        }
        for window in NSApp.windows where window.isVisible {
            if let content = window.contentView, let button = visit(content) {
                button.performClick(nil)
                return "pressed"
            }
        }
        return "missing, found: " + (found.isEmpty ? "no buttons" : found.joined(separator: ", "))
    }
}
#endif
