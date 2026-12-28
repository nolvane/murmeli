#if MURMELI_TOOLS
import AppKit
import MurmeliKit

/// The dictation flow with stand-ins for the microphone, the model and the paste, so nothing is recorded, typed or claimed:
/// what a press does while the last dictation is written (#283, D-149), a changed input, messages and displays (#284,
/// D-150), trying again, Esc and the limit (#289, D-151). The real keys, paste and model are for the release stage.
extension DemoCheck {
    /// A microphone that delivers as much sound as time passed, from an input that can change and go away.
    private final class Microphone: AudioCapturing {
        var onLevel: ((Float) -> Void)?
        var onInterrupted: (() -> Void)?
        private(set) var isRecording = false
        /// No input is left.
        var isGone = false
        private(set) var started = 0
        private(set) var wentOn = 0
        private var kept: [Float] = []
        private var since = Date()
        /// Marks the sound of each input, so a check sees that both parts are there.
        private var mark: Float = 1

        private var fresh: [Float] {
            isRecording ? [Float](repeating: mark, count: Int(Date().timeIntervalSince(since) * AudioRecorder.sampleRate)) : []
        }
        var sampleCount: Int { kept.count + fresh.count }
        func snapshot() -> [Float] { kept + fresh }
        func start(deviceUID: String?) throws {
            kept = []
            mark = 1
            started += 1
            run()
        }
        func goOn(deviceUID: String?) throws {
            kept = snapshot()
            isRecording = false
            if isGone { throw RecorderError.noInputDevice }
            mark += 1
            wentOn += 1
            run()
        }
        private func run() {
            since = Date()
            isRecording = true
        }
        @discardableResult func stop() -> [Float] {
            defer { kept = []; isRecording = false }
            return snapshot()
        }
    }

    /// Takes the text instead of pasting it into the app in front.
    private final class Paste: TextInserter {
        var pasted: [String] = []
        var kept: [String] = []
        /// The outcome told for the next pastes; nil as when something else was copied meanwhile.
        var outcome: Outcome? = .pasted
        var savesClipboardAsked = 0
        override func target(readField: Bool = false, savesClipboard: Bool = false) async -> Target {
            if savesClipboard { savesClipboardAsked += 1 }
            return Target(trusted: true, processID: nil, before: nil, after: nil, acceptsText: true)
        }
        override func insert(_ text: String, into target: Target, smartSpacing: Bool, capitalize: Bool, verbatim: Bool = false,
                             restoreClipboard: Bool, completion: @escaping (Outcome?) -> Void) -> String {
            pasted.append(text)
            completion(outcome)
            return text
        }
        override func keepOnClipboard(_ text: String) { kept.append(text) }
        override func copyToClipboard(_ text: String) { kept.append(text) }
    }

    /// The model: each transcription waits until the check lets it go on.
    @MainActor
    private final class Model {
        private(set) var heard: [[Float]] = []
        private var waiting: [CheckedContinuation<String, Error>] = []
        func transcribe(_ samples: [Float]) async throws -> String {
            heard.append(samples)
            return try await withCheckedThrowingContinuation { waiting.append($0) }
        }
        var isWorking: Bool { !waiting.isEmpty }
        func say(_ text: String) { if !waiting.isEmpty { waiting.removeFirst().resume(returning: text) } }
        func fail() { if !waiting.isEmpty { waiting.removeFirst().resume(throwing: RecorderError.converterUnavailable) } }
    }

    @MainActor
    private final class Flow {
        let settings: AppSettings
        let dictation: DictationController
        let overlay = OverlayController()
        let hotkeys = HotkeyManager(registers: false)
        let microphone = Microphone()
        let paste = Paste()
        let model = Model()
        let history = HistoryStore(retention: .week, directory: nil)
        let stats: StatsStore
        let engine = TranscriptionEngine()
        let notes: URL
        var steps: [String] = []
        var said: [String] = []
        /// What the input choice answers: nil is no microphone at all.
        var input: InputDeviceChoice.Result = .systemDefault

        init() {
            let defaults = ThrowawayDefaults.make(prefix: "murmeli.check.flow")
            settings = AppSettings(defaults: defaults)
            settings.spokenLanguages = ["en"]
            settings.playSounds = false
            settings.livePreview = false
            settings.learnFromCorrections = false
            settings.muteWhileDictating = false
            stats = StatsStore(defaults: defaults)
            notes = FileManager.default.temporaryDirectory.appendingPathComponent("murmeli-check-flow-\(UUID().uuidString)", isDirectory: true)
            try? FileManager.default.createDirectory(at: notes, withIntermediateDirectories: true)
            settings.notesFolder = notes.path
            let engine = engine
            engine.showStateForPreview(.ready)
            weak var flow: Flow?
            dictation = DictationController(
                settings: settings, engine: engine,
                dictionaryStore: DictionaryStore(fileURL: notes.appendingPathComponent("Dictionary.txt")),
                permissions: Permissions(preview: .authorized, accessibility: true), hotkeys: hotkeys, overlay: overlay,
                stats: stats, history: history, languageUsage: LanguageUsageStore(defaults: defaults),
                notes: NoteStore(settings: settings), recorder: microphone, inserter: paste,
                inputChoice: { _ in flow?.input ?? InputDeviceChoice.Result.none })
            flow = self
            dictation.onStep = { [weak self] in self?.steps.append($0) }
            dictation.transcription = { [model] in try await model.transcribe($0) }
            overlay.announce = { [weak self] in self?.said.append($0) }
            overlay.pointer = { NSPoint(x: -100_000, y: -100_000) }
            overlay.leftButtonDown = { false }
            DemoMode.keepAlive.append(contentsOf: [overlay, engine] as [AnyObject])
        }

        deinit { try? FileManager.default.removeItem(at: notes) }

        var noteFiles: [String] {
            ((try? FileManager.default.contentsOfDirectory(atPath: notes.path)) ?? []).filter { $0.hasSuffix(".md") }
        }
        var message: String? { if case .message(let text, _) = overlay.model.phase { text } else { nil } }

        /// Records for half a second and lets go, until the model works on it.
        func dictate(_ down: HotkeyManager.Action = .pushToTalkDown, _ up: HotkeyManager.Action = .pushToTalkUp) async {
            let before = microphone.started
            dictation.handle(down)
            // Counted from the microphone's start: on a busy Mac it comes later, and a shorter recording is dropped (#11).
            _ = await waitUntil(timeout: 3) { self.microphone.started > before }
            await pause(0.5)
            dictation.handle(up)
            _ = await waitUntil(timeout: 3) { self.model.isWorking }
        }
        func idle() async { _ = await waitUntil(timeout: 3) { self.dictation.phase == .idle } }
    }

    static func checkDictationFlow() async {
        async let busy: Void = checkPressWhileWriting()
        async let input: Void = checkInputChange()
        async let again: Void = checkTryAgain()
        async let escape: Void = checkEscape()
        async let limit: Void = checkLimit()
        async let messages: Void = checkMessages()
        async let gone: Void = checkGoneFromHistory()
        async let translated: Void = checkTranslateWhileTalking()
        async let shortcuts: Void = checkShortcutWithTalkKey()
        async let late: Void = checkLateShortcut()
        checkCombinationAfterLock()
        checkShortcutActions()
        _ = await (busy, input, again, escape, limit, messages, gone, translated, shortcuts, late)
        await checkDisplays()
    }

    /// #283: a lock swallows the release of a combination too; after the unlock the first press talks again, and a late release
    /// ends what records.
    private static func checkCombinationAfterLock() {
        let hotkeys = HotkeyManager(registers: false)
        var actions: [HotkeyManager.Action] = []
        hotkeys.onAction = { actions.append($0) }
        hotkeys.pushToTalkCombination(pressed: true)
        hotkeys.pushToTalkCombination(pressed: true)
        if actions != [.pushToTalkDown] { fail("dictation", "combination", "a held key repeats: \(actions)") }
        hotkeys.resetHolds()
        hotkeys.pushToTalkCombination(pressed: true)
        if actions != [.pushToTalkDown, .pushToTalkDown] { fail("dictation", "combination", "the first press after a lock does nothing") }
        hotkeys.resetHolds()
        hotkeys.pushToTalkCombination(pressed: false)
        if actions.last != .pushToTalkUp { fail("dictation", "combination", "a release after a wake leaves the recording on") }
    }

    /// A dictation deleted by its time or by a shorter "Keep dictations" is gone from Copy and Paste last dictation too, and one
    /// that stays in the history stays there (D-154).
    private static func checkGoneFromHistory() async {
        func fail(_ part: String, _ detail: String) { DemoCheck.fail("dictation", part, detail) }
        for (name, change) in [("not kept", { $0.retention = .off }), ("time up", { (history: HistoryStore) in
            // The same dictation, two days old.
            history.showForPreview(DictationHistory(entries: history.history.entries.map {
                .init(id: $0.id, date: Date(timeIntervalSinceNow: -2 * 86_400), text: $0.text, appName: nil)
            }))
            history.retention = .day
        })] as [(String, (HistoryStore) -> Void)] {
            let flow = Flow()
            await flow.dictate()
            flow.model.say("Only for now.")
            await flow.idle()
            _ = await waitUntil(timeout: 3) { !flow.history.history.entries.isEmpty }
            flow.history.retention = .month
            if flow.dictation.lastDictationText != "Only for now." { fail(name, "forgotten although it is in the history") }
            change(flow.history)
            if !flow.history.history.entries.isEmpty { fail(name, "still in the history") }
            if flow.dictation.lastDictationText != nil { fail(name, "Copy last dictation still has it") }
        }
    }

    /// #283 AC1 to AC6, AC10.
    private static func checkPressWhileWriting() async {
        func fail(_ part: String, _ detail: String) { DemoCheck.fail("dictation", part, detail) }
        let flow = Flow(), dictation = flow.dictation
        await flow.dictate()
        // Held until the last one is done: then it records.
        await pause(0.4)
        dictation.handle(.pushToTalkDown)
        await pause(0.2)
        if flow.microphone.started != 1 || flow.overlay.model.phase != .transcribing { fail("held press", "started \(flow.microphone.started), \(flow.overlay.model.phase)") }
        flow.model.say("First words.")
        _ = await waitUntil { flow.microphone.started == 2 }
        await pause(0.5)
        if flow.paste.pasted != ["First words."] || !dictation.isRecording || flow.overlay.model.phase != .listening {
            fail("held press", "pasted \(flow.paste.pasted), recording \(dictation.isRecording), pill \(flow.overlay.model.phase)")
        }
        dictation.handle(.pushToTalkUp)
        _ = await waitUntil(timeout: 3) { flow.model.isWorking }
        // Released earlier: said, then the work shows again, and nothing records.
        await pause(0.4)
        dictation.handle(.pushToTalkDown)
        await pause(0.1)
        dictation.handle(.pushToTalkUp)
        let still = String(localized: "Still writing the last dictation")
        if flow.message != still { fail("early release", "the pill shows \(flow.overlay.model.phase)") }
        _ = await waitUntil(timeout: 3) { flow.overlay.model.phase == .transcribing }
        if flow.overlay.model.phase != .transcribing { fail("early release", "the work isn't shown again: \(flow.overlay.model.phase)") }
        // The other shortcuts say it at once and start nothing.
        for (name, action) in [("hands-free", HotkeyManager.Action.toggle), ("note", .note)] {
            dictation.handle(action)
            if flow.message != still { fail("\(name) press", "the pill shows \(flow.overlay.model.phase)") }
            flow.overlay.showTranscribing()
        }
        // A hold that became another shortcut, and a lock, start nothing.
        dictation.handle(.pushToTalkDown)
        dictation.handle(.pushToTalkCancelled)
        flow.model.say("Second words.")
        await flow.idle()
        await pause(0.2)
        if flow.microphone.started != 2 || flow.paste.pasted.last != "Second words." { fail("other shortcut", "started \(flow.microphone.started), pasted \(flow.paste.pasted)") }
        dictation.handle(.toggle)
        await pause(0.1)
        if flow.microphone.started != 3 { fail("after it", "the next press didn't record") }
        dictation.cancel(silently: true)
        await flow.dictate()
        await pause(0.4)
        dictation.handle(.pushToTalkDown)
        dictation.cancelForScreenLock()
        await pause(0.2)
        if dictation.phase != .idle || flow.microphone.started != 4 { fail("lock", "\(dictation.phase), started \(flow.microphone.started)") }
        flow.model.say("Never.")
        await pause(0.1)
        if flow.paste.pasted.contains("Never.") { fail("lock", "the text was pasted") }
        // The key let go while the Mac slept: no recording starts by itself.
        await flow.dictate()
        await pause(0.4)
        dictation.handle(.pushToTalkDown)
        flow.hotkeys.resetHolds()
        flow.model.say("Before sleep.")
        await flow.idle()
        await pause(0.2)
        if dictation.isRecording { fail("sleep", "a recording started without its key") }
        // Something else was copied before the paste arrived: nothing to say, and the pill goes.
        flow.paste.outcome = nil
        await flow.dictate()
        flow.model.say("Third words.")
        _ = await waitUntil(timeout: 3) { flow.overlay.model.phase == .hidden }
        if flow.overlay.model.phase != .hidden { fail("no outcome", "the pill stays: \(flow.overlay.model.phase)") }
    }

    /// The translate key held along with push to talk (#307, D-160), with a stand-in for the translator, so no language pair is
    /// needed: the real check of the translation, the paste and the languages in the history (D-159).
    private static func checkTranslateWhileTalking() async {
        guard AppleTranslator.isAvailable else { return }
        func fail(_ part: String, _ detail: String) { DemoCheck.fail("dictation", part, detail) }
        struct Refused: Error {}
        let german = "Wir treffen uns morgen im Büro und sprechen über den neuen Vertrag."
        let english = "We are meeting at the office tomorrow and talking about the new contract."
        let flow = Flow(), dictation = flow.dictation
        flow.settings.spokenLanguages = ["de", "en"]
        flow.settings.translationTarget = "en"
        dictation.translation = { text, source, target in
            guard text == german, source == "de", target == "en" else { throw Refused() }
            return english
        }
        let languages = DictationHistory.Translation(from: "de", to: "en")
        /// What was pasted and kept last, the newest history entry first.
        func expect(_ part: String, pasted: [String], languages: DictationHistory.Translation?) async {
            _ = await waitUntil(timeout: 3) { flow.history.history.entries.count == flow.paste.pasted.count }
            let entry = flow.history.history.entries.first
            if Array(flow.paste.pasted.suffix(pasted.count)) != pasted { fail(part, "pasted \(flow.paste.pasted)") }
            if entry?.text != pasted.last || entry?.translation != languages {
                fail(part, "the history has \(entry?.text ?? "nothing"), \(String(describing: entry?.translation))")
            }
        }

        // The key joins while it records.
        dictation.handle(.pushToTalkDown)
        _ = await waitUntil(timeout: 3) { flow.microphone.started == 1 }
        await pause(0.3)
        dictation.handle(.pushToTalkTranslate)
        await pause(0.3)
        dictation.handle(.pushToTalkUp)
        _ = await waitUntil(timeout: 3) { flow.model.isWorking }
        flow.model.say(german)
        await flow.idle()
        await expect("translate key", pasted: [english], languages: languages)

        // Push to talk alone right after it: as said.
        await flow.dictate()
        // The key joins a press that waits for this one: only the waiting one is translated.
        await pause(0.4)
        dictation.handle(.pushToTalkDown)
        dictation.handle(.pushToTalkTranslate)
        flow.model.say(german)
        _ = await waitUntil { flow.microphone.started == 3 }
        await expect("push to talk after a translation", pasted: [english, german], languages: nil)
        await pause(0.5)
        dictation.handle(.pushToTalkUp)
        _ = await waitUntil(timeout: 3) { flow.model.isWorking }
        flow.model.say(german)
        await flow.idle()
        await expect("translate key while writing", pasted: [german, english], languages: languages)

        // The translation fails: as said, and the pill says so.
        dictation.translation = { _, _, _ in throw Refused() }
        await flow.dictate(.pushToTalkDown, .pushToTalkTranslate)
        dictation.handle(.pushToTalkUp)
        _ = await waitUntil(timeout: 3) { flow.model.isWorking }
        flow.model.say(german)
        await flow.idle()
        await expect("failed translation", pasted: [english, german], languages: nil)
        if flow.message != String(localized: "Not translated. Pasted as you said it") {
            fail("failed translation", "the pill shows \(flow.overlay.model.phase)")
        }
    }

    // MARK: Shortcuts with the push-to-talk key (#305, D-161)

    /// The five actions a combination can have besides push to talk.
    private static let combinations: [(id: HotkeyManager.HotKeyID, name: String, action: HotkeyManager.Action)] = [
        (.toggle, "hands-free", .toggle), (.pasteLast, "paste last", .pasteLast), (.note, "note", .note),
        (.translate, "translate", .translate), (.readAloud, "read aloud", .readAloud),
    ]

    /// `key` goes down or up, with `held` the modifier keys down after it, as macOS reports it.
    private static func change(_ hotkeys: HotkeyManager, _ key: ModifierKey, held: [ModifierKey],
                               at time: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        let raw = held.reduce(UInt(0)) { $0 | $1.flag.rawValue | $1.deviceMask }
        guard let event = NSEvent.keyEvent(with: .flagsChanged, location: .zero, modifierFlags: .init(rawValue: raw), timestamp: time,
                                           windowNumber: 0, context: nil, characters: "", charactersIgnoringModifiers: "",
                                           isARepeat: false, keyCode: key.rawValue) else {
            return fail("dictation", "shortcut", "no event for \(key)")
        }
        hotkeys.handle(event)
    }

    /// The combination's last key, which macOS hands over only as the registered combination.
    private static func press(_ hotkeys: HotkeyManager, _ id: HotkeyManager.HotKeyID,
                              at time: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        hotkeys.handleHotKey(id.rawValue, pressed: true, at: time)
        hotkeys.handleHotKey(id.rawValue, pressed: false, at: time)
    }

    /// What the keys send, for every action: the hold ends without a word before the action, whichever ⌥ is held and with the
    /// translate key in it.
    private static func checkShortcutActions() {
        typealias Keys = (name: String, keys: [ModifierKey], translateKey: ModifierKey?, before: [HotkeyManager.Action])
        let cases: [Keys] = [
            ("right ⌥", [.rightOption], nil, [.pushToTalkDown, .pushToTalkCancelled]),
            ("left ⌥", [.leftOption], nil, []),
            ("right ⌥, ⇧", [.rightOption, .leftShift], .leftShift, [.pushToTalkDown, .pushToTalkTranslate, .pushToTalkCancelled]),
            ("⇧, right ⌥", [.leftShift, .rightOption], .leftShift, [.pushToTalkDown, .pushToTalkTranslate, .pushToTalkCancelled]),
            ("left ⌥, ⇧", [.leftOption, .leftShift], .leftShift, []),
        ]
        for keys in cases {
            for combination in combinations {
                let hotkeys = HotkeyManager(registers: false)
                var actions: [HotkeyManager.Action] = []
                hotkeys.onAction = { actions.append($0) }
                hotkeys.configure(pushToTalk: .defaultPushToTalk, toggle: nil, translateKey: keys.translateKey)
                var held: [ModifierKey] = []
                for key in keys.keys { held.append(key); change(hotkeys, key, held: held) }
                press(hotkeys, combination.id)
                for key in keys.keys.reversed() { held.removeLast(); change(hotkeys, key, held: held) }
                if actions != keys.before + [combination.action] {
                    fail("dictation", "shortcut", "\(combination.name) with \(keys.name) sends \(actions)")
                }
            }
        }
    }

    /// Each shortcut pressed in time with the right ⌥ does its own action, and nothing is left of the hold.
    private static func checkShortcutWithTalkKey() async {
        func fail(_ part: String, _ detail: String) { DemoCheck.fail("dictation", part, detail) }
        let flow = Flow(), dictation = flow.dictation, hotkeys = flow.hotkeys
        var readings = 0
        dictation.readSelection = { readings += 1 }
        flow.settings.spokenLanguages = ["de", "en"]
        dictation.translation = { _, _, _ in "We are meeting at the office tomorrow." }
        hotkeys.configure(pushToTalk: .defaultPushToTalk, toggle: nil, translateKey: .leftShift)
        func shortcut(_ id: HotkeyManager.HotKeyID, with others: [ModifierKey] = []) async {
            change(hotkeys, .rightOption, held: [.rightOption])
            await pause(0.2)
            var held: [ModifierKey] = [.rightOption]
            for key in others { held.append(key); change(hotkeys, key, held: held) }
            press(hotkeys, id)
            await pause(0.1)
            for key in others.reversed() { held.removeLast(); change(hotkeys, key, held: held) }
            change(hotkeys, .rightOption, held: [])
            await pause(0.2)
        }
        func written(_ text: String) async {
            _ = await waitUntil(timeout: 3) { flow.model.isWorking }
            flow.model.say(text)
            await flow.idle()
        }

        // The keys' own times count, not when a main thread held up by a slow microphone gets to them.
        let time = ProcessInfo.processInfo.systemUptime
        change(hotkeys, .rightOption, held: [.rightOption], at: time)
        press(hotkeys, .toggle, at: time + ModifierHoldTracker.interruptWindow + 0.5)
        if dictation.phase == .recording(hold: false) { fail("late by the keys", "\(dictation.phase)") }
        dictation.cancel(silently: true)
        change(hotkeys, .rightOption, held: [])
        await flow.idle()
        change(hotkeys, .rightOption, held: [.rightOption], at: time)
        await pause(ModifierHoldTracker.interruptWindow + 0.2)
        press(hotkeys, .toggle, at: time + 0.2)
        if dictation.phase != .recording(hold: false) { fail("slow microphone", "\(dictation.phase)") }
        dictation.cancel(silently: true)
        change(hotkeys, .rightOption, held: [])

        // Push to talk alone, with the same keys: records while held, pastes on release.
        change(hotkeys, .rightOption, held: [.rightOption])
        await pause(0.6)
        if dictation.phase != .recording(hold: true) { fail("right ⌥ alone", "\(dictation.phase)") }
        change(hotkeys, .rightOption, held: [])
        await written("Said before.")
        if flow.paste.pasted != ["Said before."] { fail("right ⌥ alone", "pasted \(flow.paste.pasted)") }
        // Esc ends it with its message.
        change(hotkeys, .rightOption, held: [.rightOption])
        await pause(0.4)
        press(hotkeys, .escape)
        if dictation.phase != .idle || flow.message != String(localized: "Canceled") { fail("Esc", "\(dictation.phase), \(flow.overlay.model.phase)") }
        change(hotkeys, .rightOption, held: [])

        let dictations = flow.stats.stats.totalDictations
        await shortcut(.pasteLast)
        if flow.paste.pasted != ["Said before.", "Said before."] { fail("paste last", "pasted \(flow.paste.pasted)") }
        await shortcut(.readAloud)
        if readings != 1 || dictation.phase != .idle { fail("read aloud", "\(readings) readings, \(dictation.phase)") }
        if flow.model.heard.count != 1 || flow.history.history.entries.count != 1 || flow.stats.stats.totalDictations != dictations {
            fail("dropped hold", "\(flow.model.heard.count) transcribed, \(flow.history.history.entries.count) kept, \(flow.stats.stats.totalDictations) counted")
        }
        // The press of ⌥ stops a reading; the shortcut it belongs to doesn't start it again, the next one does.
        dictation.speaker.readForCheck()
        await shortcut(.readAloud)
        if readings != 1 || dictation.speaker.isReading { fail("stop reading", "\(readings) readings, still reading \(dictation.speaker.isReading)") }
        await shortcut(.readAloud)
        if readings != 2 { fail("read again", "\(readings) readings") }
        // ⇧ in time and S slowly after it: still the shortcut that stopped the reading.
        hotkeys.configure(pushToTalk: .defaultPushToTalk, toggle: nil)
        dictation.speaker.readForCheck()
        change(hotkeys, .rightOption, held: [.rightOption])
        change(hotkeys, .leftShift, held: [.rightOption, .leftShift])
        await pause(ModifierHoldTracker.interruptWindow + 0.1)
        press(hotkeys, .readAloud)
        await pause(0.1)
        if readings != 2 { fail("stop reading slowly", "it was read again") }
        change(hotkeys, .leftShift, held: [.rightOption])
        change(hotkeys, .rightOption, held: [])
        // A reading stopped by another shortcut's ⌥ is read again by the next press, here with the left ⌥.
        dictation.speaker.readForCheck()
        change(hotkeys, .rightOption, held: [.rightOption])
        press(hotkeys, .pasteLast)
        change(hotkeys, .rightOption, held: [])
        press(hotkeys, .readAloud)
        await pause(0.3)
        if readings != 3 { fail("read after another shortcut", "\(readings) readings") }
        hotkeys.configure(pushToTalk: .defaultPushToTalk, toggle: nil, translateKey: .leftShift)

        await shortcut(.toggle)
        if dictation.phase != .recording(hold: false) { fail("hands-free", "\(dictation.phase)") }
        await pause(0.4)
        dictation.handle(.toggle)
        await written("Hands free.")
        if flow.paste.pasted.last != "Hands free." { fail("hands-free", "pasted \(flow.paste.pasted)") }
        // With the translate key in it, a voice note is a voice note (#305, point 3).
        await shortcut(.note, with: [.leftShift])
        if dictation.phase != .recording(hold: false) { fail("note", "\(dictation.phase)") }
        await pause(0.4)
        dictation.handle(.note)
        await written("Buy milk.")
        _ = await waitUntil(timeout: 3) { !flow.noteFiles.isEmpty }
        if flow.noteFiles.count != 1 || flow.paste.pasted.count != 4 { fail("note", "\(flow.noteFiles.count) notes, pasted \(flow.paste.pasted)") }

        // While the last dictation is written, every shortcut says so, and nothing records while ⌥ is still held.
        await flow.dictate()
        for combination in combinations where combination.id != .translate || AppleTranslator.isAvailable {
            await pause(0.3)
            change(hotkeys, .rightOption, held: [.rightOption])
            press(hotkeys, combination.id)
            if flow.message != String(localized: "Still writing the last dictation") { fail("\(combination.name) while writing", "\(flow.overlay.model.phase)") }
            flow.overlay.showTranscribing()
        }
        let started = flow.microphone.started
        await written("Last words.")
        await pause(0.2)
        if flow.microphone.started != started || dictation.phase != .idle { fail("while writing", "a recording started, \(dictation.phase)") }
        change(hotkeys, .rightOption, held: [])

        guard AppleTranslator.isAvailable else { return }
        await shortcut(.translate)
        if dictation.phase != .recording(hold: false) { fail("translate", "\(dictation.phase)") }
        await pause(0.4)
        await shortcut(.translate)
        await written("Wir treffen uns morgen im Büro.")
        if flow.paste.pasted.last != "We are meeting at the office tomorrow." { fail("translate", "pasted \(flow.paste.pasted)") }
        // The translate key without another key still translates the dictation.
        change(hotkeys, .rightOption, held: [.rightOption])
        change(hotkeys, .leftShift, held: [.rightOption, .leftShift])
        await pause(0.6)
        change(hotkeys, .leftShift, held: [.rightOption])
        change(hotkeys, .rightOption, held: [])
        await written("Wir treffen uns morgen im Büro.")
        if flow.paste.pasted.count != 7 || flow.history.history.entries.first?.translation != .init(from: "de", to: "en") {
            fail("translate key", "pasted \(flow.paste.pasted)")
        }
        // Hands-free on a tap of the same key: the shortcut is no tap.
        hotkeys.configure(pushToTalk: nil, toggle: .modifierKey(.rightOption))
        await shortcut(.translate)
        if dictation.phase != .recording(hold: false) { fail("tap", "the translation ended with the key: \(dictation.phase)") }
        dictation.cancel(silently: true)
    }

    /// Later than a second after push to talk the dictation goes on (decision in #305); Hands-free ends and pastes it.
    private static func checkLateShortcut() async {
        func fail(_ part: String, _ detail: String) { DemoCheck.fail("dictation", part, detail) }
        let flow = Flow(), dictation = flow.dictation, hotkeys = flow.hotkeys
        var readings = 0
        dictation.readSelection = { readings += 1 }
        hotkeys.configure(pushToTalk: .defaultPushToTalk, toggle: nil)
        change(hotkeys, .rightOption, held: [.rightOption])
        await pause(ModifierHoldTracker.interruptWindow + 0.2)
        for combination in combinations where combination.id != .toggle { press(hotkeys, combination.id) }
        await pause(0.2)
        if dictation.phase != .recording(hold: true) || readings != 0 || !flow.paste.pasted.isEmpty {
            fail("late shortcut", "\(dictation.phase), \(readings) readings, pasted \(flow.paste.pasted)")
        }
        press(hotkeys, .toggle)
        _ = await waitUntil(timeout: 3) { flow.model.isWorking }
        change(hotkeys, .rightOption, held: [])
        flow.model.say("All of it.")
        await flow.idle()
        if flow.paste.pasted != ["All of it."] || flow.microphone.started != 1 { fail("late hands-free", "pasted \(flow.paste.pasted)") }
    }

    /// #283 AC7 to AC9: the recording goes on with another input, several changes in a row lose nothing, and with no input
    /// left what was said is written.
    private static func checkInputChange() async {
        func fail(_ part: String, _ detail: String) { DemoCheck.fail("dictation", part, detail) }
        let flow = Flow(), dictation = flow.dictation
        dictation.handle(.toggle)
        await pause(0.5)
        flow.microphone.onInterrupted?()
        await pause(0.1)
        flow.microphone.onInterrupted?()
        flow.microphone.onInterrupted?()
        await pause(0.7)
        if !dictation.isRecording || !flow.microphone.isRecording { fail("input change", "the recording ended") }
        dictation.handle(.toggle)
        _ = await waitUntil(timeout: 3) { flow.model.isWorking }
        let marks = Set(flow.model.heard.last ?? []).sorted()
        if marks.first != 1 || marks.count < 3 || marks.count > 4 { fail("input change", "sound of the inputs \(marks)") }
        flow.model.say("Both parts.")
        await flow.idle()

        // Away for a moment, as headphones connecting: tried again until it is back.
        dictation.handle(.toggle)
        await pause(0.5)
        flow.microphone.isGone = true
        flow.microphone.onInterrupted?()
        await pause(0.7)
        flow.microphone.isGone = false
        _ = await waitUntil(timeout: 2) { flow.microphone.isRecording }
        if !flow.microphone.isRecording { fail("input back", "it doesn't record again") }
        // Gone for good: what was said is written, and the pill says why it ended.
        flow.input = InputDeviceChoice.Result.none
        flow.microphone.onInterrupted?()
        _ = await waitUntil(timeout: 4) { flow.model.isWorking }
        let seconds = Double(flow.model.heard.last?.count ?? 0) / AudioRecorder.sampleRate
        if seconds < 0.4 { fail("microphone gone", "\(seconds) s of sound transcribed") }
        flow.model.say("Said before.")
        await flow.idle()
        if flow.paste.pasted.last != "Said before." || flow.message != String(localized: "The microphone is gone. What you said before is written") {
            fail("microphone gone", "pasted \(flow.paste.pasted), pill \(flow.overlay.model.phase)")
        }
        // Esc while no input is there.
        flow.input = .systemDefault
        dictation.handle(.toggle)
        await pause(0.4)
        flow.microphone.isGone = true
        flow.microphone.onInterrupted?()
        dictation.handle(.cancel)
        await pause(0.4)
        if dictation.phase != .idle || flow.model.isWorking { fail("microphone gone", "Esc didn't end it") }
    }

    /// #289 AC9 to AC14.
    private static func checkTryAgain() async {
        func fail(_ part: String, _ detail: String) { DemoCheck.fail("dictation", part, detail) }
        let flow = Flow(), dictation = flow.dictation
        let offer = String(localized: "Transcription failed. Click to try again")
        if dictation.canTryAgain { fail("try again", "offered before a failure") }
        await flow.dictate()
        flow.model.fail()
        await flow.idle()
        if flow.message != offer || !dictation.canTryAgain || flow.hotkeys.claimsEscape || !flow.said.contains(offer) {
            fail("try again", "pill \(flow.overlay.model.phase), menu \(dictation.canTryAgain), Esc \(flow.hotkeys.claimsEscape), said \(flow.said)")
        }
        // A click on the pill, through its panel; the first retry fails too.
        _ = await waitUntil { flow.overlay.pillOnScreen != nil }
        await pause(0.7)
        guard let panel = flow.overlay.panel, let pill = flow.overlay.pillOnScreen else { return fail("try again", "no pill") }
        clickOnce(panel, at: NSPoint(x: pill.midX, y: pill.midY))
        _ = await waitUntil(timeout: 2) { flow.model.isWorking }
        if flow.model.heard.count != 2 || flow.model.heard.first != flow.model.heard.last { fail("try again", "not the same recording") }
        flow.model.fail()
        await flow.idle()
        if flow.message != offer { fail("try again", "a second failure doesn't offer it again") }
        // While the speech model isn't ready the pill says so, and the recording stays for the next try.
        flow.engine.showStateForPreview(.loading)
        dictation.tryAgain()
        if flow.message != String(localized: "Getting the speech model ready…") || !dictation.canTryAgain || flow.model.isWorking {
            fail("try again", "without the model: pill \(flow.overlay.model.phase), still offered \(dictation.canTryAgain)")
        }
        flow.engine.showStateForPreview(.ready)
        dictation.tryAgain()
        _ = await waitUntil(timeout: 2) { flow.model.isWorking }
        flow.model.say("At last.")
        await flow.idle()
        if flow.paste.pasted != ["At last."] || dictation.canTryAgain { fail("try again", "pasted \(flow.paste.pasted), still offered \(dictation.canTryAgain)") }

        // A voice note stays one, and one into a note goes there.
        await flow.dictate(.note, .note)
        flow.model.fail()
        await flow.idle()
        dictation.tryAgain()
        _ = await waitUntil(timeout: 2) { flow.model.isWorking }
        flow.model.say("A note.")
        await flow.idle()
        if flow.noteFiles.count != 1 || flow.paste.pasted.count != 1 { fail("try again", "note files \(flow.noteFiles)") }
        var inserted: [String] = []
        dictation.dictateIntoNote { inserted.append($0) }
        await pause(0.5)
        dictation.dictateIntoNote { _ in }
        _ = await waitUntil(timeout: 3) { flow.model.isWorking }
        flow.model.fail()
        await flow.idle()
        dictation.tryAgain()
        _ = await waitUntil(timeout: 2) { flow.model.isWorking }
        flow.model.say("Into it.")
        await flow.idle()
        if inserted != ["Into it."] { fail("try again", "put into the note: \(inserted)") }

        // Dropped by the next dictation, a lock, Esc and when the time is up.
        func failOnce() async {
            await flow.dictate()
            flow.model.fail()
            await flow.idle()
            if !dictation.canTryAgain { fail("try again", "a failure isn't offered") }
        }
        await failOnce()
        dictation.handle(.toggle)
        if dictation.canTryAgain { fail("try again", "kept while the next dictation records") }
        await pause(0.4)
        dictation.handle(.cancel)
        if dictation.canTryAgain { fail("try again", "a canceled dictation is offered") }
        await failOnce()
        dictation.cancelForScreenLock()
        if dictation.canTryAgain { fail("try again", "kept after a lock") }
        await failOnce()
        dictation.tryAgain()
        _ = await waitUntil(timeout: 3) { flow.model.isWorking }
        dictation.handle(.cancel)
        if dictation.canTryAgain { fail("try again", "offered after Esc") }
        flow.model.fail()
        dictation.failedKept = 1.5
        await failOnce()
        _ = await waitUntil(timeout: 4) { !dictation.canTryAgain }
        if dictation.canTryAgain { fail("try again", "kept after its time") }
    }

    /// #289 AC4 to AC8.
    private static func checkEscape() async {
        func fail(_ part: String, _ detail: String) { DemoCheck.fail("dictation", part, detail) }
        let flow = Flow(), dictation = flow.dictation
        let words = flow.stats.stats
        await flow.dictate()
        await pause(0.3)
        if !flow.hotkeys.claimsEscape { fail("Esc", "not claimed while the text is written") }
        dictation.handle(.cancel)
        if flow.message != String(localized: "Canceled") || dictation.phase != .idle || flow.hotkeys.claimsEscape {
            fail("Esc", "pill \(flow.overlay.model.phase), \(dictation.phase), claimed \(flow.hotkeys.claimsEscape)")
        }
        // The next one starts at once, and the canceled text never comes.
        dictation.handle(.pushToTalkDown)
        flow.model.say("Canceled words.")
        await pause(0.5)
        dictation.handle(.pushToTalkUp)
        _ = await waitUntil(timeout: 3) { flow.model.isWorking }
        if !flow.paste.pasted.isEmpty || !flow.history.history.entries.isEmpty || flow.stats.stats != words || dictation.lastDictationText != nil {
            fail("Esc", "the canceled text got through: \(flow.paste.pasted)")
        }
        flow.model.say("Next words.")
        await flow.idle()
        if flow.paste.pasted != ["Next words."] || flow.hotkeys.claimsEscape { fail("Esc", "pasted \(flow.paste.pasted), claimed \(flow.hotkeys.claimsEscape)") }
        await flow.dictate(.note, .note)
        dictation.handle(.cancel)
        flow.model.say("No note.")
        await pause(0.3)
        if !flow.noteFiles.isEmpty { fail("Esc", "a canceled note was saved") }
        var inserted: [String] = []
        dictation.dictateIntoNote { inserted.append($0) }
        await pause(0.5)
        dictation.dictateIntoNote { _ in }
        _ = await waitUntil(timeout: 3) { flow.model.isWorking }
        dictation.handle(.cancel)
        flow.model.say("Nor this.")
        await pause(0.3)
        if !inserted.isEmpty || dictation.isDictatingIntoNote { fail("Esc", "a canceled text reached the note") }
    }

    /// #289 AC15 to AC17, with a limit of seconds.
    private static func checkLimit() async {
        func fail(_ part: String, _ detail: String) { DemoCheck.fail("dictation", part, detail) }
        let flow = Flow(), dictation = flow.dictation
        // The notice after 2 s, so the look after half a second is before it on a busy Mac too.
        dictation.maximumDuration = 3.5
        dictation.limitNotice = 1.5
        dictation.handle(.toggle)
        await pause(0.5)
        if flow.overlay.model.notice != nil { fail("limit", "announced from the start") }
        _ = await waitUntil(timeout: 4) { flow.overlay.model.notice != nil }
        if flow.overlay.model.notice != String(localized: "Recording ends in 30 seconds") || flow.overlay.model.phase != .listening || !flow.said.isEmpty {
            fail("limit", "notice \(flow.overlay.model.notice ?? "none"), pill \(flow.overlay.model.phase), said \(flow.said)")
        }
        _ = await waitUntil(timeout: 4) { flow.model.isWorking }
        if flow.overlay.model.notice != String(localized: "10 minutes are reached. Your text is being written") {
            fail("limit", "while it is written: \(flow.overlay.model.notice ?? "none")")
        }
        // Another shortcut meanwhile: its message goes and the notice is back.
        dictation.handle(.toggle)
        if flow.message == nil { fail("limit", "a press while it is written says nothing") }
        _ = await waitUntil(timeout: 3) { flow.overlay.model.phase == .transcribing }
        if flow.overlay.model.notice == nil { fail("limit", "the notice didn't come back after another message") }
        flow.model.say("A long one.")
        await flow.idle()
        if flow.paste.pasted != ["A long one."] || flow.message != String(localized: "Recording ended after 10 minutes") || flow.overlay.model.notice != nil {
            fail("limit", "pasted \(flow.paste.pasted), pill \(flow.overlay.model.phase), notice \(flow.overlay.model.notice ?? "none")")
        }
        // Stopped right after the first notice: it no longer says that the recording will end.
        dictation.handle(.toggle)
        _ = await waitUntil(timeout: 4) { flow.overlay.model.notice != nil }
        dictation.handle(.toggle)
        if flow.overlay.model.notice != nil { fail("limit", "still says the recording ends after it did") }
        _ = await waitUntil(timeout: 3) { flow.model.isWorking }
        flow.model.say("Stopped before.")
        await flow.idle()
        // One that ends before says neither.
        await flow.dictate()
        flow.model.say("A short one.")
        await flow.idle()
        if flow.overlay.model.phase != .done { fail("limit", "a short dictation ends with \(flow.overlay.model.phase)") }
    }

    /// #284 AC1 to AC3: every message whole on at most two lines, in the language of this run.
    private static func checkMessages() async {
        let messages = [
            String(localized: "A meeting is being recorded. Dictation works again after it."),
            String(localized: "Allow Accessibility access to read selected text aloud"),
            String(localized: "Allow microphone access, then try again"),
            String(localized: "Copied. Press ⌘V to paste (allow Accessibility to paste automatically)"),
            String(localized: "Copied. Press ⌘V to paste"),
            String(localized: "Downloading the speech model… \(1.0.formatted(.percent.precision(.fractionLength(0))))"),
            String(localized: "Getting the speech model ready…"),
            String(localized: "Microphone access is off. Turn it on in System Settings"),
            String(localized: "Not pasted. Press ⌘V to paste"),
            String(localized: "Not translated. Pasted as you said it"),
            String(localized: "Note not saved. It is on the clipboard"),
            String(localized: "Recording ended after 10 minutes"),
            String(localized: "Still writing the last dictation"),
            String(localized: "The microphone is gone. What you said before is written"),
            String(localized: "The microphone sends no sound"),
            String(localized: "The microphone was not ready. Try again"),
            String(localized: "The speech model could not be loaded. Open Settings to retry"),
            String(localized: "Transcription failed. Click to try again"),
            String(localized: "Transcription failed"),
            String(localized: "Canceled"),
            String(localized: "Nothing to write"),
            String(localized: "Nothing to paste yet"),
            String(localized: "Select some text first"),
            String(localized: "Select text in another app"),
            String(localized: "Passwords are never read aloud"),
            String(localized: "Reading aloud · Esc to stop"),
            RecorderError.noInputDevice.localizedDescription,
            RecorderError.converterUnavailable.localizedDescription,
            DictationController.savedTo(URL(fileURLWithPath: "/" + String(repeating: "Wasserzeichen ", count: 18), isDirectory: true)),
        ]
        let overlay = OverlayController()
        DemoMode.keepAlive.append(overlay)
        overlay.announce = { _ in }
        overlay.pointer = { NSPoint(x: -100_000, y: -100_000) }
        func height(_ text: String, width: CGFloat) -> CGFloat {
            (text as NSString).boundingRect(with: NSSize(width: width, height: .greatestFiniteMagnitude), options: .usesLineFragmentOrigin,
                                            attributes: [.font: OverlayController.messageFont]).height
        }
        let line = height("A", width: 1_000)
        for text in messages where height(text, width: OverlayController.messageWidth) > 2 * line + 1 {
            fail("overlay", "message", "takes more than two lines: \(text)")
        }
        // The widest one, drawn: two lines in a pill at least as high as before, and off its corners clicks go through.
        let widest = messages.max { ($0 as NSString).size(withAttributes: [.font: OverlayController.messageFont]).width
            < ($1 as NSString).size(withAttributes: [.font: OverlayController.messageFont]).width } ?? ""
        overlay.showMessage(widest)
        _ = await waitUntil { overlay.pillOnScreen != nil }
        await pause(0.8)
        guard let pill = overlay.pillOnScreen else { return fail("overlay", "message", "no pill") }
        if pill.height < 44 || pill.height > 60 || pill.width > OverlayController.messageWidth + 70 {
            fail("overlay", "message", "the two-line pill is \(pill.size)")
        }
        if overlay.pillContains(NSPoint(x: pill.minX + 2, y: pill.maxY - 2)) { fail("overlay", "message", "its corner takes clicks") }
        if OverlayController.readingTime(widest, atLeast: 2.6) != 4 || OverlayController.readingTime("Copied", atLeast: 0.9) != 0.9 {
            fail("overlay", "message", "the time it stays")
        }
        overlay.showMessage(String(localized: "Copied"), duration: 5)
        await pause(0.8)
        if let one = overlay.pillOnScreen, abs(one.height - 44) > 0.5 { fail("overlay", "message", "a one-line pill is \(one.height) pt high") }
        overlay.hide()
    }

    /// #284 AC4 to AC6: another stage stands for the displays changing. Alone, since the stage is shared.
    private static func checkDisplays() async {
        guard let stage = WindowStage.area else { return }
        defer { WindowStage.area = stage }
        let overlay = OverlayController()
        DemoMode.keepAlive.append(overlay)
        overlay.pointer = { NSPoint(x: -100_000, y: -100_000) }
        for place in [PillPlace.bottom, .top, .left, .right] {
            WindowStage.area = stage
            overlay.place = place
            overlay.showListening()
            await pause(0.4)
            let smaller = NSRect(x: stage.minX + 60, y: stage.minY + 90, width: stage.width - 200, height: stage.height - 160)
            WindowStage.area = smaller
            overlay.displaysChanged()
            await pause(0.5)
            guard let panel = overlay.panel else { return fail("overlay", "displays", "no pill") }
            let origin = place.panelOrigin(panel: OverlayController.panelSize, in: smaller)
            if abs(panel.frame.minX - origin.x) > 1 || abs(panel.frame.minY - origin.y) > 1 || overlay.model.phase != .listening {
                fail("overlay", "displays", "\(place): \(panel.frame.origin), expected \(origin), \(overlay.model.phase)")
            }
            overlay.hide()
            await pause(0.1)
        }
    }

    private static func clickOnce(_ panel: PillPanel, at point: NSPoint) {
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            if let event = NSEvent.mouseEvent(with: type, location: panel.convertPoint(fromScreen: point), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                              windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) {
                panel.sendEvent(event)
            }
        }
    }
}
#endif
