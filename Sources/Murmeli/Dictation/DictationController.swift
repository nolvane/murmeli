import AppKit
import AVFoundation
import MurmeliKit

/// The dictation flow: shortcut → record → transcribe → clean up → paste.
@MainActor
final class DictationController: ObservableObject {

    enum Mode {
        case hold
        case toggle
        /// A voice note (#85): press to start, press again to save; nothing is pasted.
        case note
        /// Translated before it is pasted (#65, D-52): press to start, press again to paste.
        case translate
    }

    enum Phase: Equatable {
        case idle
        case recording(hold: Bool)
        case transcribing
    }

    @Published private(set) var phase: Phase = .idle {
        // A dictation that ended without a paste (cancelled, nothing heard) lets waiting words in too (D-41).
        didSet {
            if phase == .idle, oldValue != .idle {
                addWordsFromCorrections()
                intoNote = nil
                // On every way out Esc is the other apps' again (#289, D-151).
                hotkeys.setEscapeActive(false)
                startWaitingHold()
            }
        }
    }
    /// Where a dictation into a note in the main window goes (#199, AC13): text, no paste, no clipboard, no history.
    @Published private(set) var intoNote: ((String) -> Void)? = nil
    private var pendingIntoNote: ((String) -> Void)?
    var isDictatingIntoNote: Bool { intoNote != nil }
    @Published private(set) var lastTranscript: String?
    /// The history entry of `lastTranscript`, so deleting it there forgets it here too (#76).
    private var lastTranscriptEntry: DictationHistory.Entry.ID?
    /// `lastTranscript` is a snippet, pasted again as written (#108, D-56).
    private var lastTranscriptVerbatim = false

    /// What "Paste last dictation" and "Copy last dictation" use: the last one in memory, else the newest in
    /// the history, so both work after a restart (#76).
    var lastDictationText: String? { LastDictation.text(memory: lastTranscript, history: history.history) }
    /// Steps of a dictation for the end-to-end test (#45): recording, transcribed, paste outcome. Unset in
    /// normal use; never the dictated text.
    var onStep: ((String) -> Void)?

    private let settings: AppSettings
    private let engine: TranscriptionEngine
    private let dictionaryStore: DictionaryStore
    private let permissions: Permissions
    private let hotkeys: HotkeyManager
    private let overlay: OverlayController
    private let stats: StatsStore
    private let history: HistoryStore
    private let languageUsage: LanguageUsageStore
    private let recorder: AudioCapturing
    private let inserter: TextInserter
    /// Words from corrections (#77, D-41): the store, and the watch of the field after a paste.
    private let corrections: CorrectionStore?
    private let correctionWatcher = CorrectionWatcher()
    /// Voice notes (#85, D-42): where they go, and the session of the note being recorded, if any.
    private let notes: NoteStore?
    private var noteSession: Int?
    /// The session Esc ended while its text was being written: a note is then dropped, while a screen lock keeps it (D-42, #289).
    private var escapedSessions: Set<Int> = []
    /// What a recording was for, so a failed transcription can be tried again the same way (#289, D-151).
    private enum Purpose {
        case dictation, note, translation
        case intoNote((String) -> Void)
    }
    /// A recording from its end until its text is written, in memory only.
    private struct Recording {
        let samples: [Float]
        let speakingSeconds: Double
        let purpose: Purpose
        /// When it started: a note's date.
        let started: Date
        /// Why it ended by itself, if it did.
        let endNotice: (text: String, symbol: String)?
    }
    /// The recording whose transcription failed, kept for `failedKept` or until something replaces it.
    private var failed: (recording: Recording, until: Date)?
    private var failedEnds: Task<Void, Never>?
    /// The menu offers "Transcribe again" (#289, D-151).
    var canTryAgain: Bool { failed != nil && phase == .idle }
    /// The transcription; a stand-in on `demo check`.
    var transcription: (([Float]) async throws -> String)?
    /// The translation: text, its language and the target; a stand-in on `demo check` (#307).
    var translation: (@Sendable (String, String, String) async throws -> String)?
    /// The notice before the limit was shown for this recording.
    private var limitNoticeShown = false
    /// The session the translate shortcut started (#65, D-52).
    private var translateSession: Int?
    /// Shown in place of the checkmark once the paste lands: a translated dictation pasted untranslated (#65).
    private var pastedNotice: (text: String, symbol: String)?
    /// Said in place of the checkmark when a dictation ended by itself: the microphone went away (#283, D-149).
    private var endNotice: (text: String, symbol: String)?
    /// Push-to-talk pressed while the last dictation is still being written (#283, D-149).
    private var waitingHold = WaitingHold()
    /// The next try to go on with another input after the one in use went away (#283, D-149).
    private var inputRetry: Task<Void, Never>?
    private var lastInputChange = Date.distantPast
    /// Counts pastes and recording starts, so only the latest paste's outcome shows (D-38).
    private var latestPaste = 0
    /// Off only in a test session (#45), which records from a clip instead of a microphone.
    private let checksMicrophone: Bool
    /// Which microphone records (D-26); a test session without a microphone passes one that finds none (#98).
    private let inputChoice: (String?) -> InputDeviceChoice.Result

    private var recordingStarted = Date.distantPast
    /// How long the microphone took to start for the current dictation, `nil` while it is starting.
    private var microphoneDelay: TimeInterval?
    private var previewTimer: Timer?
    private var previewInFlight = false
    private var session = 0
    private var lockObservers: [NSObjectProtocol] = []
    /// The booster with the words on screen for the dictation under way (#37), only once it is ready.
    private var screenBooster = DictationScoped<TranscriptionEngine.ScreenBoost>()
    private var screenTask: Task<Void, Never>?
    /// Rewriting by app (#38): the model and the rewriter, `nil` where the app runs without them.
    private let rewriting: Rewriting?
    /// What the key press decided: the app, the page's host when website rules apply there (D-40), the style.
    private var rewriteTarget: (bundleID: String?, readsPage: Bool, host: String?, style: RewriteStyle)?
    /// The key press's decision while the page is read off the main thread (D-40); the rewrite waits for it.
    private var rewriteDecision: Task<Void, Never>?
    /// Apps macOS opens web links with, read once off the main thread (D-40).
    private nonisolated static let browsers = AccessibilityReader.browserBundleIDs()

    /// A browser for website rules (D-40); in a test build also the test's stand-in with a web field (#95).
    private nonisolated static func isBrowser(_ bundleID: String) -> Bool {
        #if MURMELI_TEST_HOOKS
        if bundleID == TestSession.browserBundleID { return true }
        #endif
        return browsers.contains(bundleID)
    }
    /// The sign for file references (#140, D-71); in a test build the rule stand-in counts as an editor.
    private nonisolated static func fileReferenceSign(bundleID: String?, style: RewriteStyle) -> Character? {
        #if MURMELI_TEST_HOOKS
        if bundleID == TestSession.ruleAppBundleID, style == .developer { return "@" }
        #endif
        return FileReferences.sign(bundleID: bundleID, style: style)
    }
    /// Stops the rewrite under way (screen lock).
    private var cancelRewrite: (() -> Void)?
    /// Mutes the sound output while recording (#74), `nil` in a test session.
    private let muter: OutputMuter?
    /// Reads the selected text aloud (#132, D-72).
    let speaker = SelectionSpeaker()
    /// Selected text is being read aloud: no call is offered meanwhile (#226).
    var isReadingAloud: Bool { speaker.isReading }
    /// Whether a meeting is recording (#112), set by the app.
    var isMeetingRecording: () -> Bool = { false }
    /// Reads the selection; a stand-in on `demo check`, which reads no app and opens no settings.
    var readSelection: (() async -> Void)?
    /// When a press of push to talk stopped a reading.
    private var readingEndedByHold: Date?
    /// A press of the read-aloud shortcut still reading the selection, so a second press can't start another.
    private var readingStarts = false
    /// The release while the microphone still listens for the tail (#74): the phase is already
    /// `.transcribing`, but Esc still cancels.
    private var tail: (session: Int, duration: TimeInterval, releasedSamples: Int)?

    struct Rewriting {
        let model: RewriteModel
        let rewriter: LlamaRewriter
    }

    /// Holds shorter than this are treated as accidental taps.
    private let minimumDuration: TimeInterval = 0.3
    var maximumDuration: TimeInterval = 10 * 60
    /// How long before that the pill says so (#289, D-151).
    var limitNotice: TimeInterval = 30
    /// How long a recording whose transcription failed is kept in memory to try again (#289, D-151).
    var failedKept: TimeInterval = 5 * 60
    /// After the release the microphone keeps listening this long, so a last word still being spoken isn't
    /// cut off (#74, D-37). The pill shows "transcribing" at once.
    static let releaseTail: TimeInterval = 0.25
    /// A microphone that takes this long to start was cold, not just a short hold.
    private static let slowMicrophoneStart: TimeInterval = 0.25
    /// How long a started microphone may deliver nothing at all before it counts as unable to record.
    private static let silentMicrophoneWait: TimeInterval = 0.5
    /// How long an input that changed is tried again: headphones need a moment to connect (#283, D-149).
    private static let inputWait: TimeInterval = 2
    private static let inputPause: TimeInterval = 0.25
    /// The symbol of a dictation that ended because no microphone was left.
    private static let microphoneGone = "mic.slash"

    init(settings: AppSettings, engine: TranscriptionEngine, dictionaryStore: DictionaryStore,
         permissions: Permissions, hotkeys: HotkeyManager, overlay: OverlayController, stats: StatsStore,
         history: HistoryStore, languageUsage: LanguageUsageStore, rewriting: Rewriting? = nil,
         muter: OutputMuter? = nil, corrections: CorrectionStore? = nil, notes: NoteStore? = nil,
         recorder: AudioCapturing = AudioRecorder(),
         inserter: TextInserter? = nil,
         checksMicrophone: Bool = true,
         inputChoice: @escaping (String?) -> InputDeviceChoice.Result = AudioDevices.inputChoice) {
        self.recorder = recorder
        self.inserter = inserter ?? TextInserter()
        self.inputChoice = inputChoice
        self.checksMicrophone = checksMicrophone
        self.settings = settings
        self.engine = engine
        self.dictionaryStore = dictionaryStore
        self.permissions = permissions
        self.hotkeys = hotkeys
        self.overlay = overlay
        self.stats = stats
        self.history = history
        self.languageUsage = languageUsage
        self.rewriting = rewriting
        self.muter = muter
        self.corrections = corrections
        self.notes = notes

        recorder.onLevel = { [weak self] level in
            MainActor.assumeIsolated { self?.overlay.pushLevel(level) }
        }
        recorder.onInterrupted = { [weak self] in
            MainActor.assumeIsolated { self?.inputChanged() }
        }
        self.inserter.onRestored = { [weak self] ms in self?.onStep?("main thread clipboard \(Int(ms.rounded())) ms") }
        hotkeys.onAction = { [weak self] action in self?.handle(action) }
        // A key let go while the Mac slept sends no release: a press that waits is forgotten too (#283).
        hotkeys.onReset = { [weak self] in self?.waitingHold.forget() }
        overlay.model.onStop = { [weak self] in self?.stopFromPill() }
        speaker.onEnd = { [weak self] in self?.readingEnded() }
        VoicePreview.shared.willPlay = { [weak self] in self?.speaker.stop() }
        history.onRemove = { [weak self] removed in
            guard let self, LastDictation.forgets(memoryEntry: lastTranscriptEntry, removed: removed) else { return }
            lastTranscript = nil
            lastTranscriptEntry = nil
        }
        observeScreenLock()
    }

    /// Locking the screen or switching to another user cancels a dictation: the microphone stops
    /// and nothing is pasted into whatever has the focus afterwards.
    private func observeScreenLock() {
        let cancel: @Sendable (Notification) -> Void = { [weak self] _ in
            MainActor.assumeIsolated { self?.cancelForScreenLock() }
        }
        lockObservers = [
            NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.sessionDidResignActiveNotification, object: nil, queue: .main, using: cancel),
            DistributedNotificationCenter.default().addObserver(
                forName: Notification.Name("com.apple.screenIsLocked"), object: nil, queue: .main, using: cancel),
            // The Mac going to sleep never leaves the output muted (#74).
            NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.willSleepNotification, object: nil, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.muter?.restore() }
            },
        ]
    }

    /// Also called by `demo check`, for one flow alone.
    func cancelForScreenLock() {
        // A lock also ends a reading, and gives Esc back (#132).
        speaker.stop()
        waitingHold.forget()
        forgetFailed()
        switch phase {
        case .idle:
            return
        case .recording:
            cancel(silently: true)
        case .transcribing where tail != nil:
            cancel(silently: true)
        case .transcribing:
            stopScreenWords()
            cancelRewrite?()
            // The running transcription sees the new session and drops its text.
            session += 1
            phase = .idle
            overlay.hide()
        }
        Log.app.info("Dictation cancelled: the screen was locked or another user took over")
        onStep?("cancelled: screen locked")
    }

    var isRecording: Bool {
        if case .recording = phase { return true }
        return false
    }

    /// Recording, or listening for the tail after the release: what Esc can still cancel.
    private var isListening: Bool { isRecording || tail != nil }

    // MARK: - Shortcut actions

    func handle(_ action: HotkeyManager.Action) {
        switch action {
        case .pushToTalkDown:
            if phase == .idle {
                readingEndedByHold = speaker.isReading ? Date() : nil
                start(.hold)
            } else if phase == .transcribing {
                waitingHold.pressed()
                onStep?("hold waits")
            }
        case .pushToTalkUp:
            readingEndedByHold = nil
            if waitingHold.released() {
                showStillWriting()
            } else if phase == .recording(hold: true) {
                finish()
            }
        case .pushToTalkCancelled:
            waitingHold.forget()
            if phase == .recording(hold: true) { cancel(silently: true) }
        case .pushToTalkTranslate:
            guard AppleTranslator.isAvailable else { break }
            if waitingHold.isWaiting {
                waitingHold.translate()
            } else {
                translateHeldDictation()
            }
        case .toggle:
            toggle()
        case .cancel:
            if isListening {
                cancel(silently: false)
            } else if phase == .transcribing {
                cancelWriting()
            } else if speaker.isReading {
                speaker.stop()
            }
        case .readAloud:
            // Reads the selection, or stops reading; never during a dictation.
            let ended = readingEndedByHold
            readingEndedByHold = nil
            if speaker.isReading {
                speaker.stop()
            } else if let ended, Date().timeIntervalSince(ended) < ModifierHoldTracker.interruptWindow {
                // The shortcut's own ⌥ is push to talk too and stopped it already (#305, D-161).
                break
            } else if phase == .idle, !readingStarts {
                // Set before the task, so a quick second press can't start a second copy of the selection.
                readingStarts = true
                Task {
                    if let readSelection { await readSelection() } else { await readAloud() }
                    readingStarts = false
                }
            } else {
                showStillWriting()
            }
        case .pasteLast:
            // Never during a dictation, so it can't end or disturb one.
            if phase == .idle { Task { await pasteLast() } } else { showStillWriting() }
        case .note:
            // Starts a note, or saves the one being recorded; never ends a dictation.
            if phase == .idle, notes != nil {
                start(.note)
            } else if phase == .recording(hold: false), noteSession == session {
                finish()
            } else if phase == .transcribing, notes != nil {
                showStillWriting()
            }
        case .translate:
            // Starts a translated dictation, or pastes the one being recorded; never ends another dictation.
            if phase == .idle, AppleTranslator.isAvailable {
                start(.translate)
            } else if phase == .recording(hold: false), translateSession == session {
                finish()
            } else if phase == .transcribing, AppleTranslator.isAvailable {
                showStillWriting()
            }
        }
    }

    /// A press that can't start anything yet says why, and the pill goes back to the work (#283, D-149). A second press right
    /// after the release that ended the recording stays without effect, as before (D-37).
    private func showStillWriting() {
        guard phase == .transcribing, tail == nil else { return }
        overlay.showBriefly(String(localized: "Still writing the last dictation"), symbol: "hourglass")
        onStep?("still writing")
    }

    /// The last dictation is done and push-to-talk is still held since then: recording starts now, as for a new press. On the
    /// next turn, so everything that belongs to the last dictation is finished first.
    private func startWaitingHold() {
        guard waitingHold.isWaiting else { return }
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.phase == .idle else { return }
                let translates = self.waitingHold.translates
                guard self.waitingHold.take() else { return }
                self.start(.hold)
                if translates { self.translateHeldDictation() }
            }
        }
    }

    /// The push-to-talk dictation being recorded is to be translated (D-160): from here on as the translate shortcut's.
    private func translateHeldDictation() {
        guard phase == .recording(hold: true) else { return }
        translateSession = session
        rewriteTarget = nil
        rewriteDecision?.cancel()
        rewriteDecision = nil
        warmTranslation()
        onStep?("hold translates")
    }

    /// Dictate into this note (#199, AC13): press to start, again to put the text at the note's cursor. Starts as a
    /// voice note does, with its notices (microphone, model, a meeting), its pill and Esc; never ends another dictation.
    func dictateIntoNote(_ insert: @escaping (String) -> Void) {
        switch phase {
        case .idle:
            pendingIntoNote = insert
            start(.note)
            pendingIntoNote = nil
        case .recording(hold: false) where intoNote != nil && noteSession == session:
            finish()
        case .transcribing:
            showStillWriting()
        default:
            break
        }
    }

    /// A click on the listening pill (#230, D-124): ends whatever records, as its shortcut would, through the same path, so
    /// a note is saved, a translation pasted and a dictation into a note put at its cursor. A push-to-talk key let go
    /// afterwards finds no recording and ends nothing. Never stops reading aloud.
    func stopFromPill() {
        guard case .recording = phase else { return }
        onStep?("stopped by the pill")
        finish()
    }

    func toggle() {
        switch phase {
        case .idle: start(.toggle)
        case .recording: finish()
        case .transcribing: showStillWriting()
        }
    }

    // MARK: - Another input while recording (#283, D-149)

    /// The input changed or went away: recording goes on with the chosen microphone if it can record, else with the default
    /// one (D-26), and keeps what was said. In the tail there is nothing left to wait for.
    private func inputChanged() {
        if tail != nil { return endTail() }
        guard isRecording else { return }
        inputRetry?.cancel()
        let deadline = Date().addingTimeInterval(Self.inputWait)
        // Headphones that connect change the input several times: after the first go on, a further change waits a moment, so
        // the main thread isn't kept busy starting the microphone.
        if Date().timeIntervalSince(lastInputChange) < Self.inputPause {
            retryInput(session: session, until: deadline)
        } else {
            goOnRecording(session: session, until: deadline)
        }
        lastInputChange = Date()
    }

    private func retryInput(session startSession: Int, until deadline: Date) {
        inputRetry = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Self.inputPause))
            guard !Task.isCancelled else { return }
            self?.goOnRecording(session: startSession, until: deadline)
        }
    }

    private func goOnRecording(session startSession: Int, until deadline: Date) {
        guard startSession == session, isRecording else { return }
        do {
            var deviceUID: String?
            if checksMicrophone {
                switch inputChoice(settings.microphoneUID) {
                case .preferred(let uid): deviceUID = uid
                case .systemDefault: break
                case .none: throw RecorderError.noInputDevice
                }
            }
            try recorder.goOn(deviceUID: deviceUID)
            Log.audio.notice("Recording goes on with another input")
            onStep?("recording goes on")
        } catch {
            guard Date() < deadline else {
                Log.audio.error("No input left: \(error.localizedDescription, privacy: .public)")
                onStep?("microphone gone")
                endNotice = (String(localized: "The microphone is gone. What you said before is written"), Self.microphoneGone)
                finish(tail: false)
                return
            }
            retryInput(session: startSession, until: deadline)
        }
    }

    // MARK: - Flow

    private func start(_ mode: Mode) {
        // A dictation stops the reading first, so the microphone never hears the voice (#132), and a voice sample
        // from Settings (#202).
        if speaker.isReading { speaker.stop() }
        VoicePreview.shared.stop()
        // A meeting records the microphone (#112, D-82): dictation waits until it ends.
        if isMeetingRecording() {
            overlay.showMessage(String(localized: "A meeting is being recorded. Dictation works again after it."),
                                symbol: "person.2")
            return
        }
        guard engine.isReady else {
            showModelNotReady()
            return
        }

        // Before the pill and the start sound: with nothing that can record, say so on every press (D-26, #33).
        var deviceUID: String?
        if checksMicrophone {
            switch permissions.microphone {
            case .authorized:
                break
            case .notDetermined:
                Task { await permissions.requestMicrophone() }
                overlay.showMessage(String(localized: "Allow microphone access, then try again"), symbol: "mic")
                return
            default:
                overlay.showMessage(String(localized: "Microphone access is off. Turn it on in System Settings"), symbol: "mic.slash")
                permissions.openMicrophoneSettings()
                return
            }

            switch inputChoice(settings.microphoneUID) {
            case .preferred(let uid): deviceUID = uid
            case .systemDefault: deviceUID = nil
            case .none:
                overlay.showMessage(RecorderError.noInputDevice.localizedDescription, symbol: "mic.slash")
                if settings.playSounds { Sounds.playError() }
                onStep?("message no microphone, overlay \(overlay.panel?.isVisible == true ? "on screen" : "hidden")")
                return
            }
        }

        dictionaryStore.reload()
        engine.retryVocabulary(dictionaryStore.dictionary)

        // Feedback comes at the key press, before the microphone starts: after a long idle the audio
        // hardware can take a moment to wake up, and a pill that only appears afterwards made the first
        // press look ignored (#11). The hold counts from the key press.
        let pressed = Date()
        session += 1
        let currentSession = session
        recordingStarted = pressed
        microphoneDelay = nil
        noteSession = mode == .note ? currentSession : nil
        intoNote = mode == .note ? pendingIntoNote : nil
        translateSession = mode == .translate ? currentSession : nil
        pastedNotice = nil
        endNotice = nil
        inputRetry?.cancel()
        waitingHold.forget()
        forgetFailed()
        limitNoticeShown = false
        phase = .recording(hold: mode == .hold)
        // A paste still waiting for its app must not replace the listening pill (D-38).
        latestPaste += 1
        // The field of the last dictation is read now, before this one is pasted into it (D-41).
        correctionWatcher.finish()
        overlay.showListening(note: mode == .note)
        hotkeys.setEscapeActive(true)
        if settings.playSounds { Sounds.playStart() }
        if settings.muteWhileDictating, let muter {
            // After the start sound, so it is still heard (#74).
            muter.mute(after: settings.playSounds ? Sounds.startDuration : 0) { [weak self] in
                guard let self else { return false }
                return session == currentSession && isRecording && settings.muteWhileDictating
            }
        }
        startScreenWords(session: currentSession)
        if mode == .note {
            // A note goes to no app: no app or website rule applies (D-42). Text for a note in the window is put in
            // as dictated, so the model isn't loaded for it.
            rewriteTarget = nil
            rewriteDecision?.cancel()
            rewriteDecision = nil
            if intoNote == nil { prepareNote() }
        } else if mode == .translate {
            // Translated as dictated: no app or website rule rewrites it first (D-52). macOS loads the language
            // pair while you speak.
            rewriteTarget = nil
            rewriteDecision?.cancel()
            rewriteDecision = nil
            warmTranslation()
        } else {
            prepareRewriting()
        }
        // The next turn of the main loop, so the pill is drawn before the recorder blocks.
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated {
                self?.startRecorder(session: currentSession, pressed: pressed, deviceUID: deviceUID)
            }
        }
    }

    private func startRecorder(session startSession: Int, pressed: Date, deviceUID: String?) {
        // Released, cancelled or locked before the microphone started: never leave it running.
        guard startSession == session, isRecording else { return }
        do {
            try recorder.start(deviceUID: deviceUID)
        } catch {
            Log.audio.error("Recording failed: \(error.localizedDescription, privacy: .public)")
            session += 1
            phase = .idle
            muter?.restore()
            hotkeys.setEscapeActive(false)
            stopScreenWords()
            let symbol = (error as? RecorderError) == .noInputDevice ? "mic.slash" : "exclamationmark.triangle"
            overlay.showMessage(error.localizedDescription, symbol: symbol)
            if settings.playSounds { Sounds.playError() }
            return
        }
        let delay = Date().timeIntervalSince(pressed)
        microphoneDelay = delay
        onStep?("recording started")
        Log.audio.notice("Microphone started \(delay * 1000, format: .fixed(precision: 0)) ms after the key press")
        startPreview()
    }

    /// Ends the recording at the release. With `tail`, the microphone listens on for `releaseTail` while the
    /// pill already shows "transcribing" (#74); without it (lost microphone, time limit) it stops at once.
    func finish(tail useTail: Bool = true) {
        if tail != nil {
            // Already in the tail: a lost microphone ends it now.
            if !useTail { endTail() }
            return
        }
        guard isRecording else { return }
        let duration = Date().timeIntervalSince(recordingStarted)
        let released = CACurrentMediaTime()
        stopPreview()
        // Released before the microphone started: there is no audio of this dictation yet.
        let releasedSamples = microphoneDelay != nil ? recorder.sampleCount : 0
        guard useTail, duration >= minimumDuration, recorder.isRecording else {
            stopRecording(duration: duration, releasedSamples: releasedSamples, since: released)
            return
        }
        // The pill changes first (D-31); toggling again or a second release can't end it twice.
        overlay.showTranscribing()
        phase = .transcribing
        tail = (session, duration, releasedSamples)
        reportMainThread("release", since: released)
        let tailSession = session
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.releaseTail) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.session == tailSession else { return }
                self.endTail()
            }
        }
    }

    private func endTail() {
        guard let tail else { return }
        self.tail = nil
        stopRecording(duration: tail.duration, releasedSamples: tail.releasedSamples, since: CACurrentMediaTime())
    }

    /// Stops the microphone and transcribes. `duration` and `releasedSamples` are measured at the release,
    /// so the tail neither turns a tap into a dictation nor counts as speaking time (#74).
    private func stopRecording(duration: TimeInterval, releasedSamples: Int, since released: CFTimeInterval) {
        // The pill changes first: stopping the microphone holds the main thread for a moment (#56). A hold
        // that brings too little audio replaces it below with its message, or hides it.
        if duration >= minimumDuration, phase != .transcribing { overlay.showTranscribing() }
        inputRetry?.cancel()
        // Also when the input went away and none came back: what was said until then is there. Nothing is from an earlier
        // dictation, since the recorder keeps nothing after a stop.
        let samples = recorder.stop()
        // Unmuted before any sound plays (#74).
        muter?.restore()
        // Only what is ready at the release: reading the screen never delays the result (#37).
        let screenBooster = self.screenBooster.take(session: session)
        let screenWordsWanted = screenTask != nil
        stopScreenWords()

        guard duration >= minimumDuration else {
            phase = .idle
            overlay.hide()
            return
        }
        guard min(releasedSamples, samples.count) >= Int(AudioRecorder.sampleRate * minimumDuration) else {
            phase = .idle
            if endNotice?.symbol == Self.microphoneGone {
                overlay.showMessage(RecorderError.noInputDevice.localizedDescription, symbol: Self.microphoneGone)
                return
            }
            // Held long enough, but the microphone was slow to start and delivered (almost) nothing: say so
            // instead of vanishing, so the next press doesn't look like the first one was ignored (#11).
            // A quick start means the hold itself was just short: hide quietly, as for a tap.
            if microphoneDelay.map({ $0 >= Self.slowMicrophoneStart }) ?? true {
                Log.audio.notice(
                    "Dropped a \(duration, format: .fixed(precision: 2)) s hold with \(samples.count) samples: the microphone was not ready")
                overlay.showMessage(String(localized: "The microphone was not ready. Try again"), symbol: "mic", duration: 1.6)
            } else if samples.isEmpty, let delay = microphoneDelay, duration - delay >= Self.silentMicrophoneWait {
                // The device is listed and started, yet not a single sample came: it can't record (#33).
                Log.audio.notice("A started microphone delivered no audio in \(duration - delay, format: .fixed(precision: 2)) s")
                overlay.showMessage(String(localized: "The microphone sends no sound"), symbol: "mic.slash")
                if settings.playSounds { Sounds.playError() }
            } else {
                overlay.hide()
            }
            return
        }

        phase = .transcribing
        if settings.playSounds { Sounds.playStop() }
        reportMainThread("stop", since: released)

        let purpose: Purpose = if let intoNote { .intoNote(intoNote) } else if noteSession == session { .note }
            else if translateSession == session { .translation } else { .dictation }
        // Up to the release: the tail is not speaking time (#74).
        process(Recording(samples: samples, speakingSeconds: Double(min(releasedSamples, samples.count)) / AudioRecorder.sampleRate,
                          purpose: purpose, started: recordingStarted, endNotice: endNotice),
                screen: screenBooster, screenWordsWanted: screenWordsWanted)
    }

    /// Transcribes a recording and puts its text where it belongs. When the transcription fails, the recording is kept and
    /// offered again (#289, D-151).
    private func process(_ recording: Recording, screen screenBooster: TranscriptionEngine.ScreenBoost? = nil,
                         screenWordsWanted: Bool = false) {
        let currentSession = session
        let samples = recording.samples
        Task {
            let started = Date()
            let raw: String
            do {
                let context = SpeechContext.language(among: settings.spokenLanguages, usage: languageUsage.usage)
                if screenWordsWanted {
                    Log.engine.info("Screen words \(screenBooster == nil ? "not ready" : "used", privacy: .public)")
                }
                if let transcription {
                    raw = try await transcription(samples)
                } else {
                    raw = try await engine.transcribe(samples, boost: true, script: spokenScript, context: context,
                                                      plainFirst: SpeechContext.plainFirst(
                                                          among: settings.spokenLanguages, context: context),
                                                      screen: screenBooster)
                }
            } catch {
                Log.engine.error("Transcription failed: \(error.localizedDescription, privacy: .public)")
                guard currentSession == session else { return }
                keepFailed(recording)
                return
            }
            guard currentSession == session else { return }
            let (cleaned, learned) = await clean(raw)
            guard currentSession == session else { return }
            if let learned { languageUsage.record(learned) }
            // A retry that worked needs the recording no longer.
            forgetFailed()
            Log.engine.info(
                "Transcribed \(Double(samples.count) / AudioRecorder.sampleRate, format: .fixed(precision: 1)) s in \(Date().timeIntervalSince(started) * 1000, format: .fixed(precision: 0)) ms")
            onStep?("transcribed \(cleaned.text.split(separator: " ").count) words")
            await write(cleaned, of: recording, session: currentSession)
            if currentSession == session { phase = .idle }
        }
    }

    private func write(_ cleaned: Cleaned, of recording: Recording, session currentSession: Int) async {
        let speakingSeconds = recording.speakingSeconds
        let isNote = switch recording.purpose {
        case .note, .intoNote: true
        case .dictation, .translation: false
        }
        // The trigger phrase said on its own pastes its snippet as written: no rewriting or translation, never for a voice
        // note (#108, D-56).
        if let snippet = Snippets.paste(for: cleaned.text, in: dictionaryStore.dictionary, swissSpelling: cleaned.swiss,
                                        isNote: isNote) {
            onStep?("snippet")
            pastedNotice = nil
            await deliver(snippet, dictated: cleaned, speakingSeconds: speakingSeconds, session: currentSession, verbatim: true)
            return
        }
        switch recording.purpose {
        case .intoNote(let insert):
            putIntoNote(cleaned, speakingSeconds: speakingSeconds, insert: insert)
        case .note:
            await saveNote(cleaned, speakingSeconds: speakingSeconds, started: recording.started, session: currentSession)
        case .translation:
            let translation = await translate(cleaned, session: currentSession)
            guard currentSession == session else { return }
            // You asked for a translation: when the text goes in as dictated, the pill says so once it is pasted, instead of
            // the checkmark.
            pastedNotice = translation.untranslated
                ? (String(localized: "Not translated. Pasted as you said it"), "character.bubble") : nil
            await deliver(translation.text, dictated: cleaned, speakingSeconds: speakingSeconds, session: currentSession,
                          translation: translation.languages)
        case .dictation:
            let pasted = await rewrite(cleaned, session: currentSession)
            guard currentSession == session else { return }
            await deliver(pasted, dictated: cleaned, speakingSeconds: speakingSeconds, session: currentSession)
        }
    }

    // MARK: - Trying again, Esc and the limit (#289, D-151)

    /// The transcription failed: the recording stays in memory for a few minutes, and the pill and the menu offer to try again.
    /// A retry that fails again keeps the first try's time.
    private func keepFailed(_ recording: Recording) {
        let until = failed?.until ?? Date().addingTimeInterval(failedKept)
        // A press that waited would start a recording at once and drop this one before you saw that it failed.
        waitingHold.forget()
        phase = .idle
        guard until > Date() else {
            forgetFailed()
            overlay.showMessage(String(localized: "Transcription failed"), symbol: "exclamationmark.triangle")
            return
        }
        failed = (recording, until)
        failedEnds?.cancel()
        failedEnds = Task { [weak self] in
            try? await Task.sleep(for: .seconds(until.timeIntervalSinceNow))
            guard !Task.isCancelled else { return }
            self?.forgetFailed()
        }
        onStep?("transcription failed")
        overlay.showMessage(String(localized: "Transcription failed. Click to try again"), symbol: "arrow.clockwise", duration: 6) {
            [weak self] in self?.tryAgain()
        }
    }

    private func forgetFailed() {
        failedEnds?.cancel()
        failedEnds = nil
        failed = nil
    }

    /// The same recording once more: the text goes where the cursor is now, with the rule of the app in front, as for a new
    /// dictation; a note or a translation stays one.
    func tryAgain() {
        guard phase == .idle, let failed else { return }
        // The recording stays, and the menu bar menu still offers it.
        guard engine.isReady else { return showModelNotReady() }
        let recording = failed.recording
        if speaker.isReading { speaker.stop() }
        session += 1
        latestPaste += 1
        correctionWatcher.finish()
        pastedNotice = nil
        endNotice = recording.endNotice
        noteSession = nil
        translateSession = nil
        rewriteTarget = nil
        phase = .transcribing
        switch recording.purpose {
        case .dictation: prepareRewriting()
        case .note:
            noteSession = session
            prepareNote()
        case .intoNote(let insert): intoNote = insert
        case .translation: translateSession = session
        }
        overlay.showTranscribing()
        hotkeys.setEscapeActive(true)
        onStep?("trying again")
        process(recording)
    }

    /// Esc while the text is being written: nothing is pasted or saved, and the recording isn't kept.
    private func cancelWriting() {
        escapedSessions.insert(session)
        session += 1
        forgetFailed()
        stopScreenWords()
        cancelRewrite?()
        cancelRewrite = nil
        phase = .idle
        onStep?("cancelled")
        overlay.showMessage(String(localized: "Canceled"), symbol: "xmark", duration: 0.9)
    }

    // MARK: - Rewriting by app (#38)

    /// At the key press: notes the front app's rule and loads the model while you speak.
    private func prepareRewriting() {
        rewriteTarget = nil
        rewriteDecision?.cancel()
        rewriteDecision = nil
        guard let rewriting else { return }
        // A model file deleted while Murmeli runs: paste as dictated, without the rewriting pill (#83).
        if settings.rewriteByApp {
            rewriting.model.checkFile()
            if !rewriting.model.isReady { onStep?("rewriting model absent at key press") }
        }
        let app = NSWorkspace.shared.frontmostApplication
        let bundleID = app?.bundleIdentifier
        // Website rules (D-40): the page is read only when one could apply, off the main thread.
        guard settings.rewriteByApp, rewriting.model.isReady, !settings.websiteTemplates.isEmpty,
              AppTemplates.mayRewrite(bundleID: bundleID, ownBundleID: Bundle.main.bundleIdentifier)
        else {
            decideRewriting(bundleID: bundleID, readsPage: false, host: nil)
            return
        }
        let processID = app?.processIdentifier
        let currentSession = session
        rewriteDecision = Task { [weak self] in
            let page = await Task.detached { () -> (browser: Bool, host: String?) in
                guard let bundleID, Self.isBrowser(bundleID) else { return (false, nil) }
                // Chromium builds its page for Accessibility only when asked.
                if let processID { _ = AccessibilityReader.requestAccessibilityOnce(of: processID) }
                return (true, AccessibilityReader.focusedPageHost())
            }.value
            // A later key press started its own decision.
            guard let self, !Task.isCancelled, currentSession == session else { return }
            decideRewriting(bundleID: bundleID, readsPage: page.browser, host: page.host)
        }
    }

    /// The style for this app (or page) and the model warmed for it; nothing without a rule.
    private func decideRewriting(bundleID: String?, readsPage: Bool, host: String?) {
        guard let rewriting else { return }
        guard let style = RewriteDecision.style(
            enabled: settings.rewriteByApp, modelReady: rewriting.model.isReady, bundleID: bundleID,
            templates: settings.appTemplates, ownBundleID: Bundle.main.bundleIdentifier,
            host: readsPage ? host : nil, websiteTemplates: settings.websiteTemplates)
        else { return }
        if WebsiteTemplates.style(forHost: readsPage ? host : nil, in: settings.websiteTemplates) != nil {
            Log.engine.info("Website rule")
            onStep?("rewriting: website rule")
        }
        rewriteTarget = (bundleID, readsPage, host, style)
        rewriting.rewriter.prepare(fixedPart: likelyRewriteLanguage().flatMap { RewritePrompt.fixedPart(language: $0, style: style) })
    }

    /// The language a rewrite most likely needs: the one the context points to, else your most used one.
    private func likelyRewriteLanguage() -> String? {
        let spoken = settings.spokenLanguages.map(SpeechLanguages.baseCode)
        return [SpeechContext.language(among: settings.spokenLanguages, usage: languageUsage.usage),
                languageUsage.usage.mostUsed(among: settings.spokenLanguages)]
            .compactMap { $0 }.first { RewritePrompt.supports($0) }
            ?? spoken.first(where: RewritePrompt.supports)
    }

    /// At the key press of a voice note (#85, D-42): with rewriting on and the model ready, the model loads
    /// while you speak, for the notes style or the title; not when none of your languages can have either.
    private func prepareNote() {
        guard let rewriting, settings.rewriteByApp else { return }
        rewriting.model.checkFile()
        guard rewriting.model.isReady, let language = likelyRewriteLanguage() else { return }
        let style = settings.noteStyle
        rewriting.rewriter.prepare(fixedPart: style.flatMap { RewritePrompt.fixedPart(language: language, style: $0) }
            ?? NoteTitle.fixedPart(language: language))
    }

    /// A voice note with rewriting on (#85, D-42): rewritten in the notes style when one is set and the note is
    /// short enough (with the checks and fallback of rewriting by app), then titled by the model. `nil` for the
    /// title when the model's failed its check or took too long: the caller takes the first words. A screen lock
    /// meanwhile stops the model and keeps the note as spoken. Logs only times and outcomes.
    private func rewriteNote(_ cleaned: Cleaned, session currentSession: Int) async -> (text: String, title: String?) {
        guard let rewriting, settings.rewriteByApp, rewriting.model.isReady else { return (cleaned.text, nil) }
        let style = NoteTitle.rewritesInStyle(cleaned.text) ? settings.noteStyle : nil
        if style != nil, RewritePrompt.supports(cleaned.language) {
            overlay.showRewriting(text: settings.livePreview ? cleaned.text : "")
        }
        let rewriter = rewriting.rewriter
        let isKnownWord = ScreenWords.knownWordCheck(spokenLanguages: settings.spokenLanguages)
        let started = Date()
        #if MURMELI_TEST_HOOKS
        let watch = onStep == nil ? nil : MainThreadWatch()
        #endif
        let task = Task { () -> (text: String, style: String, title: NoteTitle.Outcome) in
            var text = cleaned.text
            var styleOutcome = "as spoken"
            if let style {
                let outcome = await RewriteFlow.run(
                    cleaned.text, language: cleaned.language, style: style, swissSpelling: cleaned.swiss,
                    isKnownWord: isKnownWord) { prompt in try await rewriter.rewrite(prompt) }
                text = outcome.text(original: cleaned.text)
                switch outcome {
                case .rewritten: styleOutcome = "rewritten"
                case .original(let reason): styleOutcome = "not rewritten: \(reason)"
                }
            }
            guard !Task.isCancelled else { return (text, styleOutcome, .timedOut) }
            let title = await NoteTitle.run(text, language: cleaned.language) { prompt in
                try await rewriter.rewrite(prompt, maxTokens: NoteTitle.maxTokens)
            }
            return (text, styleOutcome, title)
        }
        cancelRewrite = { task.cancel() }
        let result = await task.value
        #if MURMELI_TEST_HOOKS
        if let watch { onStep?("main thread rewriting \(watch.stop()) ms") }
        #endif
        if currentSession == session { cancelRewrite = nil }
        if result.style.hasSuffix("failed") || result.title == .failed { rewriting.model.checkFile() }
        Log.engine.info(
            "Note \(result.style, privacy: .public), title \(String(describing: result.title).hasPrefix("titled") ? "by the model" : String(describing: result.title), privacy: .public), \(Date().timeIntervalSince(started) * 1000, format: .fixed(precision: 0)) ms")
        onStep?("note \(result.style), title \(String(describing: result.title).hasPrefix("titled") ? "by the model" : String(describing: result.title))")
        // Locked meanwhile: the note is kept as spoken, with its first words (D-42).
        guard currentSession == session else { return (cleaned.text, nil) }
        return (result.text, result.title.title.map { cleaned.swiss ? SwissSpelling.apply($0) : $0 })
    }

    /// The text to paste: rewritten when the app has a rule and every check passes, else as dictated. Apps
    /// without a rule return at once. Only lengths, times and reasons are logged, never the text.
    private func rewrite(_ cleaned: Cleaned, session currentSession: Int) async -> String {
        // The key press's decision may still be reading the page (D-40).
        if let decision = rewriteDecision {
            await decision.value
            // A later key press may have started its own decision meanwhile: leave that one alone.
            if rewriteDecision == decision { rewriteDecision = nil }
        }
        guard currentSession == session, let target = rewriteTarget, let rewriting, !cleaned.text.isEmpty else {
            if rewriting != nil, settings.rewriteByApp {
                onStep?(rewriteTarget == nil ? "rewriting: no rule" : "rewriting: skipped (locked or empty)")
            }
            return cleaned.text
        }
        rewriteTarget = nil
        let started = Date()
        let readsPage = target.readsPage
        let (secure, host) = await Task.detached {
            (AccessibilityReader.secureFieldHasFocus(), readsPage ? AccessibilityReader.focusedPageHost() : nil)
        }.value
        let currentApp = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        if let skip = RewriteDecision.skip(pressedApp: target.bundleID, currentApp: currentApp,
                                           secureFieldFocused: secure, language: cleaned.language,
                                           pressedHost: target.host, currentHost: host) {
            Log.engine.info("Not rewritten: \(String(describing: skip), privacy: .public)")
            onStep?("not rewritten: \(skip)")
            return cleaned.text
        }
        guard currentSession == session else { return cleaned.text }
        overlay.showRewriting(text: settings.livePreview ? cleaned.text : "")

        let rewriter = rewriting.rewriter
        #if MURMELI_TEST_HOOKS
        // The longest the main thread was busy while the model worked, for the test's 50 ms check (#95, D-31).
        let watch = onStep == nil ? nil : MainThreadWatch()
        #endif
        let task = Task {
            await RewriteFlow.run(
                cleaned.text, language: cleaned.language, style: target.style, swissSpelling: cleaned.swiss,
                isKnownWord: ScreenWords.knownWordCheck(spokenLanguages: settings.spokenLanguages)
            ) { prompt in try await rewriter.rewrite(prompt) }
        }
        cancelRewrite = { task.cancel() }
        let outcome = await task.value
        #if MURMELI_TEST_HOOKS
        if let watch { onStep?("main thread rewriting \(watch.stop()) ms") }
        #endif
        // A screen lock started a new session meanwhile; a dictation after it may have its own handle now.
        if currentSession == session { cancelRewrite = nil }
        if case .original(.failed) = outcome { rewriting.model.checkFile() }
        let milliseconds = Date().timeIntervalSince(started) * 1000
        // The rule was for the app at the key press: switched away meanwhile, the dictation goes as it was.
        if case .rewritten = outcome, NSWorkspace.shared.frontmostApplication?.bundleIdentifier != target.bundleID {
            Log.engine.info("Not rewritten: \(String(describing: RewriteDecision.Skip.otherApp), privacy: .public) while rewriting")
            onStep?("not rewritten: \(RewriteDecision.Skip.otherApp) while rewriting")
            return cleaned.text
        }
        // The same for another tab or website (D-40).
        if case .rewritten = outcome, let pressedHost = target.host {
            let now = await Task.detached { AccessibilityReader.focusedPageHost() }.value
            // Only another website read for sure counts; a page that can't be read now keeps the rewrite.
            if let now, now != pressedHost {
                Log.engine.info("Not rewritten: \(String(describing: RewriteDecision.Skip.otherWebsite), privacy: .public) while rewriting")
                onStep?("not rewritten: \(RewriteDecision.Skip.otherWebsite) while rewriting")
                return cleaned.text
            }
        }
        switch outcome {
        case .rewritten(let text):
            Log.engine.info(
                "Rewritten (\(target.style.rawValue, privacy: .public)) in \(milliseconds, format: .fixed(precision: 0)) ms, \(cleaned.text.count) → \(text.count) characters")
            onStep?("rewritten \(target.style.rawValue) \(Int(milliseconds.rounded())) ms")
        case .original(let reason):
            Log.engine.info(
                "Not rewritten after \(milliseconds, format: .fixed(precision: 0)) ms: \(String(describing: reason), privacy: .public)")
            onStep?("not rewritten: \(reason)")
        }
        // File references in AI editors (#140, D-71): only on a rewrite that passed its checks, so a dictation sent
        // back is pasted as it was. Logs the count only.
        if case .rewritten(let text) = outcome, let sign = Self.fileReferenceSign(bundleID: target.bundleID, style: target.style) {
            let referenced = FileReferences.apply(text, sign: sign)
            let count = referenced.filter { $0 == sign }.count - text.filter { $0 == sign }.count
            Log.engine.info("File references: \(count)")
            onStep?("file references \(count)")
            return referenced
        }
        return outcome.text(original: cleaned.text)
    }

    // MARK: - Reading aloud (#132, D-72)

    /// Reads the front app's selection aloud with a voice of its language. Nothing selected, a password field or app,
    /// or no Accessibility access says so in the pill. Only counts are logged.
    private func readAloud() async {
        guard AXIsProcessTrusted() else {
            overlay.showMessage(String(localized: "Allow Accessibility access to read selected text aloud"),
                                symbol: "hand.raised")
            permissions.openAccessibilitySettings()
            onStep?("read aloud: no accessibility")
            return
        }
        switch await speaker.selection() {
        case .success(let text):
            let language = await speaker.voiceLanguage(for: text)
            // A dictation may have started meanwhile: it wins.
            guard phase == .idle else { return }
            hotkeys.setEscapeActive(true)
            overlay.showReading()
            speaker.speak(text, language: language, chosen: settings.readAloudVoices, rate: settings.readAloudRate)
            onStep?("reading aloud \(text.count) characters")
        case .failure(.nothingSelected):
            overlay.showMessage(String(localized: "Select some text first"), symbol: "text.cursor")
            onStep?("read aloud: nothing selected")
        case .failure(.ownApp):
            overlay.showMessage(String(localized: "Select text in another app"), symbol: "text.cursor")
            onStep?("read aloud: own app")
        case .failure(.protected), .failure(.concealed):
            overlay.showMessage(String(localized: "Passwords are never read aloud"), symbol: "lock")
            onStep?("read aloud: protected")
        }
    }

    private func readingEnded() {
        onStep?("reading ended")
        // A dictation that started meanwhile owns Esc and the pill.
        guard phase == .idle else { return }
        hotkeys.setEscapeActive(false)
        // A message that replaced the reading pill meanwhile (paste last) keeps its own time.
        if overlay.showsReading { overlay.hide() }
    }

    // MARK: - Translation (#65, D-52)

    /// At the key press macOS loads the language pair while you speak; a stand-in needs none.
    private func warmTranslation() {
        guard translation == nil, let language = likelyRewriteLanguage() else { return }
        AppleTranslator.warm(from: language, to: settings.translationTarget)
    }

    /// The text of a translated dictation: translated by the Apple Translation framework when the check passes,
    /// else as dictated (`untranslated` true). A dictation already in the target language goes as it is. `languages`
    /// is set only when the text was translated, for the history (D-159). Only
    /// languages, times and reasons are logged, never the text.
    private func translate(_ cleaned: Cleaned, session currentSession: Int) async
        -> (text: String, untranslated: Bool, languages: DictationHistory.Translation?) {
        let target = settings.translationTarget
        guard !cleaned.text.isEmpty, cleaned.language != target else {
            onStep?("translation: already \(target)")
            return (cleaned.text, false, nil)
        }
        overlay.showRewriting(text: settings.livePreview ? cleaned.text : "")
        let started = Date()
        // Swiss spelling on a German translation when Swiss German is one of your languages.
        let swiss = settings.spokenLanguages.contains(SpeechLanguages.swissGerman)
        let isKnownWord = ScreenWords.knownWordCheck(spokenLanguages: settings.spokenLanguages)
        let translation = translation
        let task = Task {
            await TranslateFlow.run(cleaned.text, language: cleaned.language, target: target, swissSpelling: swiss,
                                    isKnownWord: isKnownWord) { text, source, target in
                if let translation { return try await translation(text, source, target) }
                return try await AppleTranslator.translate(text, from: source, to: target)
            }
        }
        cancelRewrite = { task.cancel() }
        let outcome = await task.value
        if currentSession == session { cancelRewrite = nil }
        let milliseconds = Date().timeIntervalSince(started) * 1000
        switch outcome {
        case .rewritten(let text):
            Log.engine.info(
                "Translated (\(cleaned.language ?? "?", privacy: .public) → \(target, privacy: .public)) in \(milliseconds, format: .fixed(precision: 0)) ms")
            onStep?("translated \(target) \(Int(milliseconds.rounded())) ms")
            // A translated outcome always has the dictation's language.
            return (text, false, cleaned.language.map { .init(from: $0, to: target) })
        case .original(let reason):
            Log.engine.info(
                "Not translated after \(milliseconds, format: .fixed(precision: 0)) ms: \(String(describing: reason), privacy: .public)")
            onStep?("not translated: \(reason)")
            return (cleaned.text, true, nil)
        }
    }

    // MARK: - Screen words (#37)

    /// Reads the screen while you speak and builds a booster with its special words: first the focused
    /// window of the app you dictate into, delivered as soon as it is ready, then the other windows visible
    /// on screen (#104), whose booster replaces the first if it is ready before the key is let go. Off unless
    /// the setting is on; never Murmeli itself, password apps or secure fields, and nothing at all while a
    /// password app is in front or a secure field has the focus. The text and the words stay in this task and
    /// are gone with it; only counts are logged.
    private func startScreenWords(session: Int) {
        stopScreenWords()
        guard settings.useScreenWords, AXIsProcessTrusted(),
              let app = NSWorkspace.shared.frontmostApplication,
              ScreenTextPolicy.mayRead(bundleID: app.bundleIdentifier, ownBundleID: Bundle.main.bundleIdentifier)
        else { return }
        screenBooster.begin(session: session)
        let processID = app.processIdentifier
        let languages = settings.spokenLanguages
        let dictionary = dictionaryStore.dictionary
        let isKnownWord = ScreenWords.knownWordCheck(spokenLanguages: languages)
        let focusedWindow = FocusedWindow()
        screenTask = Task { [weak self] in
            let started = Date()
            /// The focused window's walk, or `nil` when a secure field has the focus (nothing is read then).
            let read: AccessibilityReader.ScreenText? = await withCheckedContinuation { continuation in
                ScreenWords.windowQueue.async {
                    _ = AccessibilityReader.requestAccessibilityOnce(of: processID)
                    guard !AccessibilityReader.hasSecureFocus(processID: processID) else {
                        continuation.resume(returning: nil)
                        return
                    }
                    // The window you dictate into now, left out of the other windows even if the focus moves.
                    focusedWindow.element = AccessibilityReader.focusedWindow(processID: processID)
                    let screen = AccessibilityReader.screenText(processID: processID)
                    // A password field that took the focus during the walk stops everything too.
                    guard !AccessibilityReader.hasSecureFocus(processID: processID) else {
                        continuation.resume(returning: nil)
                        return
                    }
                    continuation.resume(returning: screen ?? AccessibilityReader.ScreenText(text: "", elements: 0, seconds: 0))
                }
            }
            guard let read, !Task.isCancelled, let self else { return }
            let focused = read.text
            let focusedWords: [String] = await withCheckedContinuation { continuation in
                ScreenWords.queue.async {
                    continuation.resume(returning: ScreenWords.candidates(
                        in: focused, spokenLanguages: languages, dictionary: dictionary.boostTerms))
                }
            }
            if !focusedWords.isEmpty, let booster = await engine.screenBooster(
                words: focusedWords, dictionary: dictionary, isKnownWord: isKnownWord), !Task.isCancelled {
                screenBooster.deliver(booster, session: session)
            }
            guard !Task.isCancelled else { return }
            let others: AccessibilityReader.ScreenText? = await withCheckedContinuation { continuation in
                ScreenWords.windowQueue.async {
                    let others = AccessibilityReader.otherWindowsText(
                        focusedWindow: focusedWindow.element, mayRead: AccessibilityReader.mayReadScreenText(of:))
                    continuation.resume(returning: others)
                }
            }
            guard !Task.isCancelled else { return }
            let all: (words: [String], elements: Int, characters: Int) = await withCheckedContinuation { continuation in
                guard let others else { return continuation.resume(returning: (focusedWords, 0, 0)) }
                ScreenWords.queue.async {
                    let words = ScreenWords.candidates(focused: focusedWords, others: others.text,
                                                       spokenLanguages: languages, dictionary: dictionary.boostTerms)
                    continuation.resume(returning: (words, others.elements, others.text.count))
                }
            }
            Log.engine.info(
                "Screen: \(read.elements) elements and \(focused.count) characters in the focused window in \(read.seconds * 1000, format: .fixed(precision: 0)) ms, \(all.elements) elements and \(all.characters) characters in other windows, \(focusedWords.count) then \(all.words.count) words after \(Date().timeIntervalSince(started) * 1000, format: .fixed(precision: 0)) ms")
            guard all.words.count > focusedWords.count, !Task.isCancelled,
                  let booster = await engine.screenBooster(words: all.words, dictionary: dictionary,
                                                           isKnownWord: isKnownWord),
                  !Task.isCancelled
            else { return }
            screenBooster.deliver(booster, session: session)
        }
    }

    /// The focused window found in the first phase of `startScreenWords`, used only on `ScreenWords.windowQueue`.
    private final class FocusedWindow: @unchecked Sendable {
        var element: AXUIElement?
    }

    private func stopScreenWords() {
        screenTask?.cancel()
        screenTask = nil
        screenBooster.clear()
    }

    // MARK: - Languages

    /// The alphabet of the languages you speak, if they share one.
    private var spokenScript: SpeechScript? {
        SpeechLanguages.commonScript(of: settings.spokenLanguages)
    }

    /// A cleaned transcript with the language it was taken to be in and whether Swiss spelling ran.
    struct Cleaned: Sendable {
        let text: String
        let language: String?
        let swiss: Bool
        /// What the dictionary did, recorded once the text is pasted or saved (#109).
        let hits: DictionaryHits
    }

    /// Cleans up a transcript for the language it was spoken in, off the main thread: with a large dictionary it takes a while
    /// (#284, D-150). A single word counts as the language you use most; `learned` is the language to add to that count, when
    /// the text itself was clear.
    private func clean(_ raw: String) async -> (cleaned: Cleaned, learned: String?) {
        let setup = FileTranscriber.Cleanup(dictionary: dictionaryStore.dictionary, languages: settings.spokenLanguages,
                                            removeDisfluencies: settings.removeDisfluencies, usage: languageUsage.usage)
        return await Task.detached(priority: .userInitiated) { Self.clean(raw, setup) }.value
    }

    nonisolated static func clean(_ raw: String, _ setup: FileTranscriber.Cleanup) -> (cleaned: Cleaned, learned: String?) {
        let guess = LanguageGuess.detect(raw, among: setup.languages, usage: setup.usage)
        let swiss = guess.language == "de" && setup.languages.contains(SpeechLanguages.swissGerman)
        let (text, hits) = TextPostProcessor.processCounting(
            raw, dictionary: setup.dictionary, removeDisfluencies: setup.removeDisfluencies, swissSpelling: swiss)
        return (Cleaned(text: text, language: guess.language, swiss: swiss, hits: hits), guess.fromText ? guess.language : nil)
    }

    /// Pastes `text`; the statistics count the words you `dictated` and what the dictionary did in it (before any
    /// rewrite or translation, #109), the history keeps what was pasted. A `verbatim` snippet (D-56) gets no capital
    /// or end fit and is never watched for a correction.
    private func deliver(_ text: String, dictated cleaned: Cleaned, speakingSeconds: Double,
                         session currentSession: Int, verbatim: Bool = false,
                         translation: DictationHistory.Translation? = nil) async {
        let dictated = cleaned.text
        guard !text.isEmpty else {
            showNothingToWrite()
            return
        }
        // The focused field is read off the main thread, so the pill keeps moving meanwhile (#56).
        let target = await inserter.target(readField: settings.learnFromCorrections && corrections != nil,
                                           savesClipboard: settings.restoreClipboard)
        guard currentSession == session else { return }
        // From here on it is pasted: Esc is the app's again.
        hotkeys.setEscapeActive(false)
        lastTranscript = text
        lastTranscriptVerbatim = verbatim
        lastTranscriptEntry = nil
        let pasting = CACurrentMediaTime()
        paste(text, into: target, dictated: verbatim ? nil : dictated, verbatim: verbatim)
        reportMainThread("paste", since: pasting)
        // The bookkeeping after the checkmark has started, so the pill doesn't wait for it.
        let app = Self.frontmostApp()
        await Task.yield()
        let bookkeeping = CACurrentMediaTime()
        stats.record(text: dictated, speakingSeconds: speakingSeconds, dictionary: cleaned.hits)
        lastTranscriptEntry = history.add(text, appName: app?.name, appBundleID: app?.bundleID, verbatim: verbatim,
                                          translation: translation)
        reportMainThread("bookkeeping", since: bookkeeping)
        onStep?(Self.usageStep(cleaned.hits, stats.dictionaryUsage))
        // Words from corrections found while this dictation ran go into the dictionary now (D-41).
        addWordsFromCorrections()
    }

    /// Dictated into a note in the main window (#199, AC13): the text goes to the note, which saves it like typing;
    /// counted in the statistics, never pasted, never on the clipboard, in the history or "Paste last dictation".
    private func putIntoNote(_ cleaned: Cleaned, speakingSeconds: Double, insert: (String) -> Void) {
        guard !cleaned.text.isEmpty else {
            showNothingToWrite()
            return
        }
        insert(cleaned.text)
        onStep?("put into note")
        showDone(or: String(localized: "Added to the note"), symbol: "note.text", duration: 1.2)
        stats.record(text: cleaned.text, speakingSeconds: speakingSeconds, dictionary: cleaned.hits)
        onStep?(Self.usageStep(cleaned.hits, stats.dictionaryUsage))
    }

    private func showNothingToWrite() {
        if endNotice?.symbol == Self.microphoneGone {
            overlay.showMessage(RecorderError.noInputDevice.localizedDescription, symbol: Self.microphoneGone)
        } else {
            overlay.showMessage(String(localized: "Nothing to write"), symbol: "waveform.slash", duration: 1.2)
        }
    }

    /// What a note's dictation says at its end: that it ended by itself, when it did, else `text`.
    private func showDone(or text: String, symbol: String, duration: TimeInterval) {
        if let endNotice {
            overlay.showMessage(endNotice.text, symbol: endNotice.symbol, duration: 3)
        } else {
            overlay.showMessage(text, symbol: symbol, duration: duration)
        }
    }

    /// "Saved to Notes"; a very long folder name is cut, so the message keeps to its two lines.
    static func savedTo(_ folder: URL) -> String {
        let name = folder.lastPathComponent
        return String(localized: "Saved to \(name.count > 50 ? name.prefix(49) + "…" : name)")
    }

    /// Saves a voice note (#85, D-42): a new file in the notes folder, counted in the statistics, never pasted,
    /// never in the history or "Paste last dictation". When it can't be saved, the text goes to the clipboard.
    private func saveNote(_ cleaned: Cleaned, speakingSeconds: Double, started: Date, session currentSession: Int) async {
        guard let notes else { return }
        guard !cleaned.text.isEmpty else {
            showNothingToWrite()
            return
        }
        // Esc or a screen lock after the transcript drops the note.
        guard currentSession == session else { return }
        // A screen lock while the model works still saves the note, as spoken (D-42); Esc drops it (#289, D-151).
        let (text, modelTitle) = await rewriteNote(cleaned, session: currentSession)
        guard escapedSessions.remove(currentSession) == nil else { return }
        if currentSession == session { hotkeys.setEscapeActive(false) }
        do {
            // The model's title is the note's first line too, so the list and Finder agree (#199, D-106); without one
            // the first words name the file and the text starts the note as it is.
            let title = modelTitle ?? VoiceNote.fallbackTitle(from: text)
            let body = modelTitle.map { VoiceNote.withTitleLine($0, text: text) } ?? text
            _ = try await notes.save(body, title: title, date: started)
            onStep?("note saved")
            // Locked meanwhile: the file is written, but nothing more is shown or counted.
            guard currentSession == session else { return }
            showDone(or: Self.savedTo(notes.folder), symbol: "note.text", duration: 2)
            // What you said counts, not its rewrite, as for a dictation.
            stats.record(text: cleaned.text, speakingSeconds: speakingSeconds, dictionary: cleaned.hits)
            onStep?(Self.usageStep(cleaned.hits, stats.dictionaryUsage))
        } catch {
            Log.app.error("Note not saved: \(String(describing: type(of: error)), privacy: .public)")
            onStep?("note not saved")
            inserter.keepOnClipboard(text)
            overlay.showMessage(String(localized: "Note not saved. It is on the clipboard"), symbol: "exclamationmark.triangle",
                                duration: 3.5)
            if settings.playSounds { Sounds.playError() }
        }
    }

    /// Pastes the last dictation again where the cursor is (#76): as it was pasted (rewritten when it was),
    /// with the same spacing, capital and clipboard rules, no new history entry and no statistics.
    private func pasteLast() async {
        pastedNotice = nil
        endNotice = nil
        guard let text = lastDictationText else {
            overlay.showMessage(String(localized: "Nothing to paste yet"), symbol: "clock.arrow.circlepath", duration: 1.5)
            return
        }
        let verbatim = LastDictation.isVerbatim(memory: lastTranscript, memoryVerbatim: lastTranscriptVerbatim,
                                                history: history.history)
        let target = await inserter.target(savesClipboard: settings.restoreClipboard)
        guard phase == .idle else { return }
        onStep?("paste last")
        paste(text, into: target, verbatim: verbatim)
    }

    /// The paste and what the pill says about it, shared by a dictation and "Paste last dictation". The pill
    /// speaks once the app took the text or the wait ran out (D-38), unless a dictation started since.
    /// With `dictated` (a dictation, not "Paste last dictation") and the field read, the field is watched for
    /// a hand correction once the paste arrived (D-41).
    private func paste(_ text: String, into target: TextInserter.Target, dictated: String? = nil, verbatim: Bool = false) {
        latestPaste += 1
        let paste = latestPaste
        var pasted = text
        pasted = inserter.insert(text, into: target, smartSpacing: settings.smartSpacing,
                                 capitalize: settings.capitalizeSentenceStart, verbatim: verbatim,
                                 restoreClipboard: settings.restoreClipboard) { [weak self] outcome in
            guard let self, PasteWatch.showsOutcome(paste: paste, latest: latestPaste) else { return }
            // Something else was copied before an app took the text: nothing to say (D-38), but the pill goes (#283, D-149).
            guard let outcome else {
                onStep?("paste ended without an outcome")
                return overlay.hideWork()
            }
            if outcome == .pasted, let field = target.field, let dictated, settings.learnFromCorrections {
                watchForCorrection(field, pasted: pasted, dictated: dictated)
            }
            showPasteOutcome(outcome)
        }
    }

    private func watchForCorrection(_ field: FieldSnapshot, pasted: String, dictated: String) {
        guard let corrections else { return }
        correctionWatcher.watch(field, pasted: pasted, dictated: dictated) { [weak self] pair in
            guard let self, settings.learnFromCorrections else { return }
            Task {
                let outcome = await corrections.record(pair, spokenLanguages: self.settings.spokenLanguages)
                self.onStep?(outcome == .ignored ? "correction ignored" : "correction counted")
                // During a dictation the word waits for its end, so the file isn't written meanwhile.
                if self.phase == .idle { self.addWordsFromCorrections() }
            }
        }
    }

    /// Writes the words from corrections that waited for the dictation to end, timed like the other steps (D-31).
    private func addWordsFromCorrections() {
        guard let corrections, corrections.hasWaiting else { return }
        let started = CACurrentMediaTime()
        corrections.addWaiting()
        reportMainThread("corrections", since: started)
    }

    /// Words from corrections turned off: the watch ends without reading and the pairs seen once are forgotten.
    func stopLearningFromCorrections() {
        correctionWatcher.stop()
        corrections?.forgetPending()
    }

    /// Ends a paste still waiting for its app when Murmeli quits (D-38).
    func finishPendingPaste() {
        inserter.finishPendingPaste()
    }

    private func showPasteOutcome(_ outcome: TextInserter.Outcome) {
        let notice = pastedNotice ?? endNotice
        pastedNotice = nil
        endNotice = nil
        switch outcome {
        case .pasted:
            onStep?("pasted")
            if let notice {
                overlay.showMessage(notice.text, symbol: notice.symbol, duration: 3)
            } else {
                overlay.showDone()
            }
        case .pastedAndKept:
            onStep?("pasted without a text field")
            overlay.showMessage(String(localized: "Copied. Press ⌘V to paste"), symbol: "doc.on.clipboard", duration: 2.5)
        case .notPasted:
            onStep?("not pasted")
            overlay.showMessage(String(localized: "Not pasted. Press ⌘V to paste"), symbol: "doc.on.clipboard", duration: 3)
        case .copiedOnly:
            onStep?("copied only: no Accessibility")
            overlay.showMessage(String(localized: "Copied. Press ⌘V to paste (allow Accessibility to paste automatically)"),
                                symbol: "doc.on.clipboard", duration: 4)
        }
    }

    /// How long a step held the main thread, in milliseconds only (#56, D-31): logged, and reported to a test
    /// session, whose end-to-end test fails when the pill would visibly stop.
    private func reportMainThread(_ step: String, since start: CFTimeInterval) {
        let ms = (CACurrentMediaTime() - start) * 1000
        Log.engine.debug("Main thread busy \(ms, format: .fixed(precision: 0)) ms for \(step, privacy: .public)")
        onStep?("main thread \(step) \(Int(ms.rounded())) ms")
    }

    /// For a test session (#109): counts only, never an entry.
    static func usageStep(_ hits: DictionaryHits, _ usage: DictionaryUsage) -> String {
        "dictionary usage \(hits.terms.values.reduce(0, +)) words \(hits.replacements.values.reduce(0, +)) replacements, "
            + "\(usage.storedEntries) stored"
    }

    func cancel(silently: Bool) {
        guard isListening else { return }
        session += 1
        tail = nil
        inputRetry?.cancel()
        recorder.stop()
        muter?.restore()
        stopPreview()
        stopScreenWords()
        hotkeys.setEscapeActive(false)
        phase = .idle
        onStep?("cancelled")
        if silently {
            overlay.hide()
        } else {
            overlay.showMessage(String(localized: "Canceled"), symbol: "xmark", duration: 0.9)
        }
    }

    func copyLastTranscript() {
        guard let text = lastDictationText else { return }
        copy(text)
    }

    /// Copies text, for example from the history. `confirm` briefly shows "Copied" in the overlay.
    func copy(_ text: String, confirm: Bool = true) {
        inserter.copyToClipboard(text)
        if confirm {
            overlay.showMessage(String(localized: "Copied"), symbol: "doc.on.clipboard", duration: 0.9)
        }
    }

    /// The app the text goes to, its name and bundle identifier from the same app (#162); Murmeli itself is only in
    /// front while its own windows are open.
    private static func frontmostApp() -> (name: String?, bundleID: String?)? {
        guard let app = NSWorkspace.shared.frontmostApplication,
              app.bundleIdentifier != Bundle.main.bundleIdentifier
        else { return nil }
        return (app.localizedName, app.bundleIdentifier)
    }

    private func showModelNotReady() {
        switch engine.state {
        case .downloading(let fraction):
            overlay.showMessage(String(localized: "Downloading the speech model… \(fraction.formatted(.percent.precision(.fractionLength(0))))"),
                                symbol: "arrow.down.circle")
        case .failed:
            overlay.showMessage(String(localized: "The speech model could not be loaded. Open Settings to retry"),
                                symbol: "exclamationmark.triangle")
        default:
            overlay.showMessage(String(localized: "Getting the speech model ready…"), symbol: "hourglass")
        }
    }

    // MARK: - Live preview

    /// While you speak, the audio so far is transcribed about once a second and shown above the pill.
    /// The model is fast enough that a full pass over the growing clip stays well under real time.
    private func startPreview() {
        previewTimer?.invalidate()
        previewTimer = Timer.scheduledTimer(withTimeInterval: 0.9, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.updatePreview() }
        }
    }

    private func stopPreview() {
        previewTimer?.invalidate()
        previewTimer = nil
    }

    private func updatePreview() {
        guard isRecording else { return }
        let recorded = Date().timeIntervalSince(recordingStarted)
        if recorded > maximumDuration {
            endNotice = (String(localized: "Recording ended after 10 minutes"), "timer")
            onStep?("limit reached")
            finish(tail: false)
            overlay.showNotice(String(localized: "10 minutes are reached. Your text is being written"))
            return
        }
        if recorded > maximumDuration - limitNotice, !limitNoticeShown {
            limitNoticeShown = true
            onStep?("limit announced")
            overlay.showNotice(String(localized: "Recording ends in 30 seconds"), seconds: 5)
        }
        guard settings.livePreview, !previewInFlight,
              recorder.sampleCount > Int(AudioRecorder.sampleRate * 0.8)
        else { return }

        previewInFlight = true
        let samples = recorder.snapshot()
        let currentSession = session
        Task {
            defer { previewInFlight = false }
            guard let raw = try? await engine.transcribe(samples, boost: false, script: spokenScript),
                  currentSession == session, isRecording
            else { return }
            let text = await clean(raw).cleaned.text
            guard currentSession == session, isRecording else { return }
            overlay.setPreview(text)
        }
    }
}
