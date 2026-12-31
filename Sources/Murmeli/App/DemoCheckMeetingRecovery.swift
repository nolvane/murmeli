#if MURMELI_TOOLS
import AppKit
import MurmeliKit

/// Meetings when something goes wrong (#281, D-143) and both sides on one clock (#282, D-144), with stand-in sources. The
/// parts wait for real seconds, so they run next to each other.
extension DemoCheck {
    /// A microphone or an app's sound that can go away and come back, as the real ones do on their own `refresh`.
    private final class Side: MeetingAudioSource {
        private var buffer: [Float] = []
        private var wanted = false
        /// Nothing to record from.
        var gone = false {
            didSet { if gone { running = false } }
        }
        private(set) var running = false
        private(set) var tries = 0
        func start() throws {
            wanted = true
            tries += 1
            if gone { throw RecorderError.noInputDevice }
            running = true
        }
        func stop() {
            wanted = false
            running = false
        }
        func drain() -> [Float] { defer { buffer = [] }; return buffer }
        var hasHeardSound: Bool { true }
        var isDown: Bool { wanted && !running }
        func refresh() { if isDown { try? start() } }
        func speak(seconds: Double, amplitude: Float) {
            buffer += (0..<Int(seconds * 16_000)).map { amplitude * sin(Float($0) * 0.2) }
        }
    }

    private static func meeting(_ mic: Side, _ app: Side?, folder: URL, started: Date = Date(),
                                transcribe: (([Float]) async throws -> String)? = nil,
                                separate: (([Float]) async throws -> [MeetingSpeakers.Turn])? = nil) -> MeetingSession {
        MeetingSession(
            appName: app == nil ? nil : "Calls", appBundleID: app == nil ? nil : "com.example.calls", microphone: mic, app: app,
            transcribe: transcribe ?? { ($0.map(abs).max() ?? 0) > 0.4 ? "My words." : "Their words." },
            writer: MeetingNoteWriter(folder: folder, createFolder: false), names: MeetingController.sourceNames,
            heading: MeetingController.heading, fileTitle: MeetingController.fileTitle, started: started,
            separate: separate, stopsAtCallEnd: true)
    }

    private static func text(_ session: MeetingSession) -> String {
        session.fileURL.flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
    }

    /// The seconds a speaker's turn carries in the file, nil without one.
    private static func time(of speaker: String, _ words: String, in text: String) -> Int? {
        guard let line = text.components(separatedBy: "\n").first(where: { $0.contains("\(speaker) (") && $0.contains(words) }),
              let clock = line.range(of: #"\((\d+):(\d\d)\)"#, options: .regularExpression) else { return nil }
        let parts = line[clock].dropFirst().dropLast().split(separator: ":").compactMap { Int($0) }
        return parts.count == 2 ? parts[0] * 60 + parts[1] : nil
    }

    static func checkMeetingRecovery(settings: AppSettings) async {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("murmeli-check-recovery-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        async let lost: Void = checkLostSource(folder: folder)
        async let resumed: Void = checkFailedResume(folder: folder)
        async let clock: Void = checkOneClock(folder: folder)
        async let quit: Void = checkQuitLimit(settings: settings, folder: folder)
        async let unsaved: Void = checkUnsaved(settings: settings, folder: folder)
        async let reopened: Void = checkReopen(folder: folder)
        async let slept: Void = checkSleep(folder: folder)
        async let hanging: Void = checkHangingFolder(folder: folder)
        _ = await (lost, resumed, clock, quit, unsaved, reopened, slept, hanging)
    }

    /// #281 AC3 to AC6: a side that goes away is said, tried again and back; its silence never ends the meeting.
    private static func checkLostSource(folder: URL) async {
        let mic = Side(), app = Side()
        let session = meeting(mic, app, folder: folder)
        do { try session.start() } catch { return fail("meeting", "lost source", "\(error)") }
        mic.speak(seconds: 2, amplitude: 0.6)
        await pause(0.7)
        mic.gone = true
        app.gone = true
        _ = await waitUntil(timeout: 2) { session.notices.contains(.microphoneDown) && session.notices.contains(.appSoundDown("Calls")) }
        if !session.notices.contains(.microphoneDown) || !session.notices.contains(.appSoundDown("Calls")) {
            fail("meeting", "lost source", "not said: \(session.notices)")
        }
        // Ten quiet minutes by the end check's clock: neither asked nor stopped.
        var now = Date()
        session.clock = { now }
        for _ in 0..<1_200 {
            now += 0.5
            session.callActivity(input: true, output: true)
            session.checkEnd()
        }
        if !session.isActive || session.notices.contains(where: { if case .askStop = $0 { true } else { false } }) {
            fail("meeting", "lost source", "a side that can't be recorded counted as quiet: \(session.phase), \(session.notices)")
        }
        mic.gone = false
        app.gone = false
        let back = await waitUntil(timeout: 8) { mic.running && app.running && session.notices.isEmpty }
        if !back { fail("meeting", "lost source", "not back: mic \(mic.running), app \(app.running), \(session.notices)") }
        mic.speak(seconds: 2, amplitude: 0.6)
        await pause(0.7)
        // Paused and stopped, nothing is tried again.
        session.pause()
        mic.gone = true
        let tries = mic.tries
        await pause(1.2)
        session.stop()
        await session.finished()
        mic.refresh()
        if mic.tries != tries || mic.running || app.running { fail("meeting", "lost source", "tried again while paused or after Stop") }
        if text(session).components(separatedBy: "My words.").count < 2 { fail("meeting", "lost source", "words lost: \(text(session))") }
    }

    /// #281 AC11: Resume without a microphone stays paused, says why, and works once one is there. AC4: the app's sound that
    /// doesn't come back is tried again.
    private static func checkFailedResume(folder: URL) async {
        let mic = Side(), app = Side()
        let session = meeting(mic, app, folder: folder)
        do { try session.start() } catch { return fail("meeting", "resume", "\(error)") }
        mic.speak(seconds: 2, amplitude: 0.6)
        await pause(0.7)
        session.pause()
        mic.gone = true
        app.gone = true
        session.resume()
        session.resume()
        let said = session.notices.filter { if case .notResumed = $0 { true } else { false } }.count
        if session.phase != .paused || said != 1 || mic.isDown { fail("meeting", "resume", "\(session.phase), \(session.notices)") }
        mic.gone = false
        session.resume()
        if session.phase != .recording || !mic.running || session.notices.contains(where: { if case .notResumed = $0 { true } else { false } }) {
            fail("meeting", "resume", "not resumed with a microphone: \(session.phase), \(session.notices)")
        }
        app.gone = false
        if !(await waitUntil(timeout: 8) { app.running }) { fail("meeting", "resume", "the app's sound was not tried again") }
        session.stop()
        await session.finished()
        if !text(session).contains("My words.") { fail("meeting", "resume", "what was said before is lost") }
    }

    /// #282 AC5, AC6, AC8: a side that starts late or is silent for a while keeps its own time, also told apart. #281 AC1: the
    /// title says when the meeting started, whenever it is written.
    private static func checkOneClock(folder: URL) async {
        let started = Date(timeIntervalSinceNow: -7_200)
        @Sendable @MainActor func late(separating: Bool) async -> (MeetingSession, Double, Double) {
            let mic = Side(), app = Side()
            let session = meeting(mic, app, folder: folder, started: started, transcribe: { samples in
                let peak = samples.map(abs).max() ?? 0
                return peak > 0.4 ? "My words." : peak > 0.25 ? "Second words." : "Their words."
            }, separate: separating ? { audio in
                // Two speakers by loudness, in half seconds.
                let step = 8_000
                return MeetingSpeakers.turns(stride(from: 0, to: audio.count - step + 1, by: step).compactMap { start -> (id: String, start: Double, end: Double)? in
                    let peak = audio[start..<(start + step)].map(abs).max() ?? 0
                    guard peak > 0.05 else { return nil }
                    return (id: peak > 0.25 ? "B" : "A", start: Double(start) / 16_000, end: Double(start + step) / 16_000)
                })
            } : nil)
            try? session.start()
            let begun = Date()
            mic.speak(seconds: 1, amplitude: 0.6)
            await pause(3)
            // The app's sound arrives as it is said: the second handed over ends now, so it began a second ago.
            let first = Date().timeIntervalSince(begun) - 1
            app.speak(seconds: 1, amplitude: 0.2)
            await pause(2)
            // Words of mine in between, so the others' are two turns with a time each.
            mic.speak(seconds: 1, amplitude: 0.6)
            await pause(2)
            let second = Date().timeIntervalSince(begun) - 1
            app.speak(seconds: 1, amplitude: 0.3)
            await pause(0.7)
            session.stop()
            await session.finished()
            return (session, first, second)
        }
        async let plain = late(separating: false)
        async let apart = late(separating: true)
        let others = MeetingController.sourceNames[.others] ?? "", me = MeetingController.sourceNames[.me] ?? ""
        for (session, first, second) in await [plain, apart] {
            let written = text(session)
            let names = session.speakers.isEmpty ? (others, others) : (session.speakerName(1), session.speakerName(2))
            let one = time(of: names.0, "Their words.", in: written), two = time(of: names.1, "Second words.", in: written)
            if abs(Double(one ?? -9) - first) > 1.5 || abs(Double(two ?? -9) - second) > 1.5 || time(of: me, "My words.", in: written) != 0 {
                fail("meeting", "one clock", String(format: "said at %.1f and %.1f s, written as: ", first, second)
                     + written.replacingOccurrences(of: "\n", with: " | "))
            }
            let title = MeetingController.heading(appName: "Calls", date: started)
            if !(written.components(separatedBy: "\n").first ?? "").contains(title) {
                fail("meeting", "title", "expected \(title), wrote \(written.prefix(80))")
            }
        }
    }

    /// #281 AC12: a piece that never finishes, or telling the speakers apart, doesn't hold a quit; AC13: normally it waits.
    private static func checkQuitLimit(settings: AppSettings, folder: URL) async {
        func controller() -> MeetingController {
            MeetingController(engine: TranscriptionEngine(), settings: settings, notes: NoteStore(settings: settings, defaultFolder: folder),
                              speakers: SpeakerSeparator(standIn: {})) {
                .init(dictionary: .empty, languages: ["en"], removeDisfluencies: true, usage: LanguageUsage())
            }
        }
        func quit(_ session: MeetingSession, limit: Double) async -> Double {
            let shown = controller()
            shown.quitLimit = limit
            shown.present(session)
            defer { shown.panelForChecks?.orderOut(nil) }
            let begun = Date()
            await shown.stopForQuit()
            return Date().timeIntervalSince(begun)
        }
        let mic = Side()
        let hanging = meeting(mic, nil, folder: folder, transcribe: { _ in
            // Ignores being cancelled, as the speech model does.
            await Task.detached { try? await Task.sleep(for: .seconds(6)) }.value
            return "Late words."
        })
        try? hanging.start()
        mic.speak(seconds: 2, amplitude: 0.6)
        await pause(0.7)
        let held = await quit(hanging, limit: 1)
        if held > 2.5 { fail("meeting", "quit", String(format: "a piece that never finishes held the quit for %.1f s", held)) }

        let mic2 = Side(), app = Side()
        let separating = meeting(mic2, app, folder: folder, separate: { _ in
            await Task.detached { try? await Task.sleep(for: .seconds(6)) }.value
            return []
        })
        try? separating.start()
        app.speak(seconds: 3, amplitude: 0.2)
        await pause(0.7)
        separating.stop()
        _ = await waitUntil(timeout: 3) { separating.separating }
        let apart = await quit(separating, limit: 15)
        if apart > 2 || !text(separating).contains("Their words.") {
            fail("meeting", "quit", String(format: "telling the speakers apart held the quit for %.1f s: ", apart) + text(separating))
        }

        let mic3 = Side()
        let normal = meeting(mic3, nil, folder: folder, transcribe: { _ in
            try await Task.sleep(for: .seconds(1.5))
            return "Last words."
        })
        try? normal.start()
        mic3.speak(seconds: 2, amplitude: 0.6)
        await pause(0.7)
        _ = await quit(normal, limit: 15)
        if !text(normal).contains("Last words.") { fail("meeting", "quit", "the last piece is missing") }
    }

    /// #281 AC7 to AC9: a transcript that couldn't be saved is asked about before it goes, and saved again.
    private static func checkUnsaved(settings: AppSettings, folder: URL) async {
        let place = folder.appendingPathComponent("Away", isDirectory: true)
        let store = NoteStore(settings: settings, defaultFolder: folder)
        let kept = settings.notesFolder
        settings.notesFolder = place.path
        defer { settings.notesFolder = kept }
        let controller = MeetingController(engine: TranscriptionEngine(), settings: settings, notes: store, speakers: SpeakerSeparator(standIn: {})) {
            .init(dictionary: .empty, languages: ["en"], removeDisfluencies: true, usage: LanguageUsage())
        }
        var asked = 0
        var answer = MeetingController.UnsavedAnswer.cancel
        controller.askAboutUnsaved = {
            asked += 1
            // Save again that fails asks again: the second time it is cancelled.
            defer { answer = .cancel }
            return answer
        }
        func fresh() async -> MeetingSession {
            let mic = Side()
            let session = meeting(mic, nil, folder: place)
            try? session.start()
            controller.present(session)
            mic.speak(seconds: 2, amplitude: 0.6)
            await pause(0.7)
            session.stop()
            await session.finished()
            return session
        }
        func shows(_ session: MeetingSession) -> Bool {
            if case .session(let shown) = controller.stage { return shown === session }
            return false
        }
        let first = await fresh()
        if !controller.hasUnsavedTranscript { fail("meeting", "unsaved", "not known as unsaved: \(first.phase)") }
        controller.close()
        await pause(0.2)
        if asked != 1 || !shows(first) { fail("meeting", "unsaved", "Close asked \(asked) times, the bar is \(shows(first) ? "kept" : "gone")") }
        controller.toggle()
        await pause(0.2)
        if asked != 2 || !shows(first) { fail("meeting", "unsaved", "Record meeting asked \(asked - 1) times") }
        answer = .saveAgain
        let stays = await controller.mayLetGo()
        if stays || asked != 4 || !shows(first) || !first.markdown.contains("My words.") {
            fail("meeting", "unsaved", "saving failed again and it went anyway, asked \(asked - 2) times")
        }
        // The folder is back: saved whole, into a new file.
        try? FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
        await controller.saveAgain()
        if first.phase != .finished(first.fileURL) || !text(first).contains("My words.") || controller.hasUnsavedTranscript {
            fail("meeting", "unsaved", "not saved again: \(first.phase)")
        }
        controller.close()
        if asked != 4 || shows(first) { fail("meeting", "unsaved", "a saved meeting asked before closing") }
        // Let go by choice.
        try? FileManager.default.removeItem(at: place)
        let second = await fresh()
        answer = .discard
        let goes = await controller.mayLetGo()
        if !goes || asked != 5 { fail("meeting", "unsaved", "Don't keep didn't let it go") }
        controller.cancel()
        if shows(second) { fail("meeting", "unsaved", "the bar stays") }
        // Quitting while the last piece takes longer than the quit waits: what couldn't be saved yet is asked about too, and saved.
        var pieces = 0
        let mic = Side()
        let third = meeting(mic, nil, folder: place, transcribe: { _ in
            pieces += 1
            if pieces > 1 { await Task.detached { try? await Task.sleep(for: .seconds(4)) }.value }
            return pieces > 1 ? "Late words." : "My words."
        })
        try? third.start()
        controller.present(third)
        mic.speak(seconds: 16, amplitude: 0.6)
        // A pause, where the first piece ends.
        mic.speak(seconds: 1.5, amplitude: 0)
        _ = await waitUntil(timeout: 4) { third.markdown.contains("My words.") }
        await pause(0.3)
        mic.speak(seconds: 2, amplitude: 0.6)
        await pause(0.7)
        controller.quitLimit = 0.5
        await controller.stopForQuit()
        if third.phase != .finishing || !controller.hasUnsavedTranscript { fail("meeting", "unsaved", "quitting would lose it: \(third.phase)") }
        try? FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
        answer = .saveAgain
        let quits = await controller.mayLetGo()
        if !quits || asked != 6 || !text(third).contains("My words.") { fail("meeting", "unsaved", "not saved before quitting, asked \(asked - 5) times") }
        await third.finished()
        if !text(third).contains("Late words.") { fail("meeting", "unsaved", "the last piece didn't follow") }
        controller.cancel()
    }

    /// A notes folder that doesn't answer: the first write hangs, so nothing failed yet and nothing is saved.
    private final class Hanging: MeetingFileWriting, @unchecked Sendable {
        private let lock = NSLock()
        private var answers = false
        private(set) var texts: [String] = []
        let file: URL
        init(file: URL) { self.file = file }
        func answer() { lock.withLock { answers = true } }
        private func write(_ text: String) async {
            while !lock.withLock({ answers }) { try? await Task.sleep(for: .milliseconds(20)) }
            lock.withLock { texts.append(text) }
        }
        func create(_ text: String, title: String, date: Date) async throws -> URL {
            await write(text)
            return file
        }
        func update(_ text: String, at url: URL) async throws { await write(text) }
    }

    /// A write that hangs instead of failing: quitting asks, saving again gives up after its time, and once the folder answers
    /// the pieces are written one after another, the newest text last.
    private static func checkHangingFolder(folder: URL) async {
        let writer = Hanging(file: folder.appendingPathComponent("Hanging.md"))
        var pieces = 0
        let mic = Side()
        let session = MeetingSession(
            appName: nil, appBundleID: nil, microphone: mic, app: nil,
            transcribe: { _ in
                pieces += 1
                if pieces > 1 { try? await Task.sleep(for: .seconds(2)) }
                return pieces > 1 ? "Late words." : "My words."
            },
            writer: writer, names: MeetingController.sourceNames, heading: MeetingController.heading, fileTitle: MeetingController.fileTitle,
            started: Date(), separate: nil, stopsAtCallEnd: false)
        try? session.start()
        mic.speak(seconds: 16, amplitude: 0.6)
        mic.speak(seconds: 1.5, amplitude: 0)
        _ = await waitUntil(timeout: 4) { session.markdown.contains("My words.") }
        mic.speak(seconds: 2, amplitude: 0.6)
        await pause(0.7)
        session.stop()
        if !session.hasUnsavedTranscript { fail("meeting", "hanging folder", "quitting wouldn't ask") }
        let begun = Date()
        let saved = await session.saveAgain(with: writer, limit: 0.5)
        if saved || Date().timeIntervalSince(begun) > 1.5 || !session.hasUnsavedTranscript {
            fail("meeting", "hanging folder", "saving again: \(saved) after \(Date().timeIntervalSince(begun)) s")
        }
        _ = await waitUntil(timeout: 4) { session.markdown.contains("Late words.") }
        writer.answer()
        await session.finished()
        if writer.texts.last != session.markdown || session.hasUnsavedTranscript || session.phase != .finished(writer.file) {
            fail("meeting", "hanging folder", "written last: \(writer.texts.last ?? "nothing"), \(session.phase)")
        }
    }

    /// A night with the lid closed isn't part of the meeting (#282): the clock doesn't run then, so no silence is put in for it.
    private static func checkSleep(folder: URL) async {
        let mic = Side(), app = Side()
        let session = meeting(mic, app, folder: folder, separate: { _ in [] })
        var slept = ProcessInfo.processInfo.systemUptime
        session.uptime = { slept }
        try? session.start()
        await pause(1.2)
        if session.elapsed != 0 { fail("meeting", "sleep", "the clock ran on to \(session.elapsed) s") }
        slept += 1
        await pause(0.7)
        if abs(session.elapsed - 1) > 0.01 { fail("meeting", "sleep", "after the wake the clock says \(session.elapsed) s") }
        session.stop()
        await session.finished()
    }

    /// #282 AC9, AC10: "Restart now" opens Murmeli again only once this process has ended, however long that takes.
    private static func checkReopen(folder: URL) async {
        let ending = Process()
        ending.executableURL = URL(fileURLWithPath: "/bin/sleep")
        ending.arguments = ["2.5"]
        let opened = folder.appendingPathComponent("opened with a space")
        do {
            try ending.run()
            try AppRelauncher.reopener(after: ending.processIdentifier, open: opened.path, with: "/usr/bin/touch").run()
        } catch { return fail("restart", "reopen", "\(error)") }
        await pause(1.6)
        if FileManager.default.fileExists(atPath: opened.path) { fail("restart", "reopen", "opened while the old one still runs") }
        if !(await waitUntil(timeout: 5) { FileManager.default.fileExists(atPath: opened.path) }) {
            fail("restart", "reopen", "never opened again")
        }
    }
}
#endif
