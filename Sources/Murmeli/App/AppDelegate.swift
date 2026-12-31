import AppKit
import MurmeliKit
import SwiftUI
import Combine

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, AppMenuTarget {
    private let settings: AppSettings
    private let engine = TranscriptionEngine()
    /// One for the meetings and their switch in Settings (#311, D-164).
    private let speakers = SpeakerSeparator()
    private let permissions = Permissions()
    private let hotkeys = HotkeyManager()
    private let overlay = OverlayController()
    private let stats: StatsStore
    private let languageUsage: LanguageUsageStore
    private let updater = Updater()
    private let rewriteModel = RewriteModel()
    /// Mutes the sound output while dictating, when turned on (#74).
    private let muter: OutputMuter
    private var rewriter: LlamaRewriter!
    private var dictionaryStore: DictionaryStore!
    /// Settings synced between Macs through the dictionary's folder (#121, D-80); none in a test session.
    private var settingsSync: SettingsSyncer?
    private var corrections: CorrectionStore!
    private var notes: NoteStore!
    private var dictation: DictationController!
    private var statusItem: StatusItemController!
    private var history: HistoryStore!
    private var settingsWindow: SettingsWindowController!
    private var mainWindow: HostingWindowController<MainWindowView>!
    private var mainModel: MainWindowModel!
    /// The setup assistant (#125, D-51): on the first launch, and its tutorial from Settings → About.
    private var setupWindow: HostingWindowController<SetupAssistantView>!
    private let setupAssistant = SetupAssistant()
    private var cancellables: Set<AnyCancellable> = []
    private var notesList: NotesList?
    /// Transcribed files' windows (#117, D-78); files opened before launch finished wait in `pendingFiles`.
    private var fileWindows: FileTranscriptWindows?
    private var meetings: MeetingController?
    private var calls: CallWatcher?
    private var pendingFiles: [URL] = []
    private let fileServices = FileServices()
    #if MURMELI_TEST_HOOKS
    private let testSession = TestSession.from(CommandLine.arguments)
    private var testCommands: TestCommands?
    /// The model lines already written, each once (#93).
    private var testModelLines: Set<String> = []
    /// Keeps a test session out of App Nap while it measures the main thread (#95).
    private var testActivity: NSObjectProtocol?
    #endif

    override init() {
        #if MURMELI_TEST_HOOKS
        let defaults = TestSession.from(CommandLine.arguments) != nil
            ? ThrowawayDefaults.make(prefix: "murmeli.test") : UserDefaults.standard
        #else
        let defaults = UserDefaults.standard
        #endif
        settings = AppSettings(defaults: defaults)
        muter = OutputMuter(defaults: defaults)
        stats = StatsStore(defaults: defaults)
        languageUsage = LanguageUsageStore(defaults: defaults)
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        #if !MURMELI_TEST_HOOKS
        // Only the app itself keeps and loads website icons; the checks, previews and test build never go online for them
        // (#237, D-123). A rule removed anywhere, also by settings sync while Settings is closed, takes its icon along.
        WebsiteIcons.shared.folder = WebsiteIcons.defaultFolder
        WebsiteIcons.shared.loader = { await WebsiteIconLoader.load(host: $0) }
        settings.$websiteTemplates
            .sink { WebsiteIcons.shared.prune(keeping: $0.map(\.host)) }
            .store(in: &cancellables)
        #endif
        #if MURMELI_TEST_HOOKS
        if let testSession {
            startTestSession(testSession)
            return
        }
        if let probe = PageHostProbe.from(CommandLine.arguments) {
            probe.run()
            return
        }
        #endif
        // An output left muted by a quit or crash during a dictation is unmuted first (#74).
        muter.restore()
        dictionaryStore = DictionaryStore(folder: settings.dictionaryFolder.map { URL(fileURLWithPath: $0, isDirectory: true) })
        corrections = CorrectionStore(dictionaryStore: dictionaryStore)
        settingsSync = SettingsSyncer(settings: settings, dictionaryStore: dictionaryStore)
        settingsSync?.start()
        notes = NoteStore(settings: settings)
        history = HistoryStore(retention: settings.historyRetention)
        rewriter = LlamaRewriter(modelURL: rewriteModel.url)
        dictation = DictationController(
            settings: settings, engine: engine, dictionaryStore: dictionaryStore,
            permissions: permissions, hotkeys: hotkeys, overlay: overlay, stats: stats, history: history,
            languageUsage: languageUsage, rewriting: .init(model: rewriteModel, rewriter: rewriter), muter: muter,
            corrections: corrections, notes: notes)
        finishLaunching()
    }

    /// Everything after the stores and the dictation flow exist, shared with a test session.
    private func finishLaunching(showSettings: Bool = true) {
        // A Dock icon and menus only while one of Murmeli's windows is open (#149, D-76).
        AppPresence.shared = AppPresence.live { [unowned self] in
            MainMenu.make(openSettings: #selector(openSettingsFromMenu(_:)), target: self)
        }
        Sounds.prepare()
        // Counters of entries gone from the file go too, only after a real read of it (#109, D-53).
        dictionaryStore.onLoaded = { [unowned self] dictionary in stats.pruneDictionaryUsage(keeping: dictionary) }
        // The first read came before that: entries removed while Murmeli was closed lose their counters now.
        if dictionaryStore.hasReadFileInUse { stats.pruneDictionaryUsage(keeping: dictionaryStore.dictionary) }
        settingsWindow = SettingsWindowController { [unowned self] pane in
            switch pane {
            case .general:
                AnyView(GeneralPane(settings: settings, permissions: permissions, speakers: speakers, sync: settingsSync))
            case .dictation:
                AnyView(DictationPane(settings: settings, hotkeys: hotkeys, permissions: permissions,
                                      words: WordsSection(settings: settings, engine: engine,
                                                          dictionaryStore: dictionaryStore)))
            case .languages:
                AnyView(LanguagesPane(settings: settings, engine: engine, languageUsage: languageUsage))
            case .rewriting:
                AnyView(RewritingPane(settings: settings, model: rewriteModel,
                                      unloadModel: { [unowned self] in rewriter.unload() }))
            case .about:
                AnyView(AboutPane(updater: updater, showTutorial: { [unowned self] in showSetup(.tutorial) }))
            }
        }
        setupWindow = HostingWindowController(
            title: String(localized: "Welcome to \(AppInfo.name)"),
            size: SetupAssistantView.size, minimumSize: SetupAssistantView.size,
            resizable: false, followsActiveSpace: true, clearTitleBar: true
        ) { [unowned self] in
            SetupAssistantView(assistant: setupAssistant, settings: settings, permissions: permissions, engine: engine,
                               folders: settingsSync?.folders)
        }
        setupAssistant.onFinish = { [unowned self] in setupWindow.close() }
        // The main window with history, notes and statistics (#118, D-54); it replaces the history window.
        mainModel = MainWindowModel()
        let notesList = NotesList(settings: settings, noteStore: notes)
        self.notesList = notesList
        // The Meetings page's button, connected to the meeting controller once it is made (#240).
        let meetingAction = MeetingAction()
        mainWindow = HostingWindowController(
            title: AppInfo.name, size: MainWindowView.size, minimumSize: MainWindowView.minimumSize,
            followsActiveSpace: true, fullSizeContent: true
        ) { [unowned self] in
            MainWindowView(model: mainModel, history: history, settings: settings, stats: stats, notes: notesList,
                           meetingAction: meetingAction,
                           dictionaryStore: dictionaryStore, corrections: corrections,
                           copy: { [unowned self] text in dictation.copy(text, confirm: false) },
                           settingsPages: settingsWindow)
        }
        // Settings are pages of the main window (#181, D-93).
        settingsWindow.present = { [unowned self] pane, activating in
            showMain(MainSection(pane), activating: activating)
        }
        settingsWindow.hostWindow = { [unowned self] in mainWindow.window }
        settingsWindow.hostPane = { [unowned self] in mainModel.section?.pane }
        mainWindow.shownPage = { [unowned self] in settingsWindow.shownPage }
        // The note typed in is saved and named after its first line before the window closes (#199, D-106).
        mainWindow.shouldClose = { notesList.detail.mayLeave() }
        // The section's name as the window's title, never drawn, for VoiceOver and the Window menu (#197, D-101; #214, D-109).
        MainWindowChrome.follow(mainModel, in: mainWindow).store(in: &cancellables)
        statusItem = StatusItemController(
            settings: settings, engine: engine, dictation: dictation, dictionaryStore: dictionaryStore,
            stats: stats, history: history, updater: updater,
            openSettings: { [unowned self] in settingsWindow.show() },
            openHistory: { [unowned self] in showMain(.history) },
            openMain: { [unowned self] in showMain() },
            corrections: corrections, openDictionaryWindow: { [unowned self] in
                showMain(.dictionary)
                // The section may already be shown, so its appearing doesn't mark the added words seen (#169, AC4).
                if mainModel.section == .dictionary { corrections.markSeen() }
            },
            notes: notes)

        let fileWindows = FileTranscriptWindows(engine: engine) { [unowned self] in
            FileTranscriber.Cleanup(dictionary: dictionaryStore.dictionary, languages: settings.spokenLanguages,
                                    removeDisfluencies: settings.removeDisfluencies, usage: languageUsage.usage)
        }
        self.fileWindows = fileWindows
        let meetings = MeetingController(engine: engine, settings: settings, notes: notes, speakers: speakers) { [unowned self] in
            FileTranscriber.Cleanup(dictionary: dictionaryStore.dictionary, languages: settings.spokenLanguages,
                                    removeDisfluencies: settings.removeDisfluencies, usage: languageUsage.usage)
        }
        self.meetings = meetings
        // A note a meeting still writes is never renamed under it (#199).
        notesList.detail.isBeingWritten = { meetings.isWriting($0) }
        // Nothing moves into the Murmeli folder while a meeting writes its transcript (#200).
        settingsSync?.folders.isBusy = { meetings.isBusy }
        // The note typed in is saved and let go before notes move (#199).
        settingsSync?.folders.beforeMove = { [weak notesList] in
            guard let notesList, notesList.detail.mayLeave() else { return false }
            notesList.detail.show([])
            return true
        }
        // Dictate into this note (#199, AC13): the button follows the dictation; a meeting says so on a press, as the
        // dictation shortcuts do.
        notesList.detail.dictate = { [unowned self] insert in dictation.dictateIntoNote(insert) }
        dictation.$phase.combineLatest(dictation.$intoNote.map { $0 != nil })
            .map { phase, intoNote -> NoteDetailModel.Dictation in
                if intoNote { return .intoNote }
                return phase == .idle ? .idle : .busy
            }
            .removeDuplicates()
            .sink { [weak notesList] in notesList?.detail.dictation = $0 }
            .store(in: &cancellables)
        dictation.$phase.combineLatest(dictation.$intoNote.map { $0 != nil })
            .map { phase, intoNote in intoNote && phase == .recording(hold: false) }
            .removeDuplicates()
            .sink { [weak notesList] in notesList?.detail.canStopDictation = $0 }
            .store(in: &cancellables)
        // A call noticed in another app offers the meeting reminder (#226, D-119), while the switch in General is on.
        let calls = CallWatcher()
        self.calls = calls
        calls.isBusy = { [unowned self] in meetings.isShown || dictation.phase != .idle || dictation.isReadingAloud }
        calls.offer = { meetings.offer($0) }
        calls.withdraw = { meetings.withdrawOffer() }
        meetings.onAnswer = { calls.answered() }
        // A reminder opened from the menu names the app Murmeli recognizes (#311, D-164).
        meetings.followCard = { calls.followCard($0) }
        calls.recognized = { meetings.recognized($0) }
        // The pill's place (#263, D-136): from the setting, and stored when the pill is dragged to another one.
        settings.$pillPlace.removeDuplicates().sink { [overlay] in overlay.place = $0 }.store(in: &cancellables)
        overlay.onPlaceChosen = { [weak settings] in settings?.pillPlace = $0 }
        overlay.meetingBar = { [weak meetings] in meetings?.panelForChecks.flatMap { $0.isVisible ? $0.frame : nil } }
        // While a meeting records an app, the same reads tell it when the call ended (#264, D-135).
        meetings.watchMeeting = { calls.meetingApp = $0 }
        calls.onMeetingActivity = { meetings.callActivity(input: $0?.input, output: $0?.output) }
        settings.$offerMeetings.removeDuplicates().sink { calls.isOn = $0 }.store(in: &cancellables)
        meetingAction.toggle = { meetings.toggle() }
        meetings.$busy.sink { [weak notesList] busy in
            meetingAction.busy = busy
            // The meeting's note is read-only while it records and editable after Stop (#275, D-139), also when Stop
            // changes no text.
            DispatchQueue.main.async { notesList?.detail.updateRecording() }
        }.store(in: &cancellables)
        // The bar's Open shows the meeting in its page (#240, AC10).
        meetings.showInApp = { [unowned self] url in
            notesList.requested = url
            showMain(.meetings)
            // Leaving a note that can't be saved was refused: the request goes, so a later visit doesn't jump to it.
            if mainModel.section != .meetings { notesList.requested = nil }
        }
        statusItem.isMeetingRecording = { meetings.isRecording }
        statusItem.toggleMeeting = { meetings.toggle() }
        dictation.isMeetingRecording = { meetings.isRecording }
        statusItem.chooseFiles = { fileWindows.choose() }
        statusItem.transcribeFiles = { fileWindows.transcribe($0) }
        fileServices.transcribe = { fileWindows.transcribe($0) }
        NSApp.servicesProvider = fileServices
        NSUpdateDynamicServices()
        if !pendingFiles.isEmpty {
            fileWindows.transcribe(pendingFiles)
            pendingFiles = []
        }

        settings.$historyRetention
            .sink { [unowned self] retention in history.retention = retention }
            .store(in: &cancellables)

        settings.$pushToTalk.combineLatest(settings.$toggle, settings.$pasteLast, settings.$note)
            .combineLatest(settings.$translate, settings.$readAloud, settings.$translateKey)
            .sink { [unowned self] shortcuts, translate, readAloud, translateKey in
                let (pushToTalk, toggle, pasteLast, note) = shortcuts
                // The translate shortcut needs macOS 26 (D-52); elsewhere it stays unregistered.
                hotkeys.configure(pushToTalk: pushToTalk, toggle: toggle, pasteLast: pasteLast, note: note,
                                  translate: AppleTranslator.isAvailable ? translate : nil, readAloud: readAloud,
                                  translateKey: AppleTranslator.isAvailable ? translateKey : nil)
            }
            .store(in: &cancellables)

        // Turning the note shortcut on makes the default folder, so macOS asks for Documents then (D-42).
        settings.$note.combineLatest(settings.$notesFolder)
            .dropFirst()
            .filter { note, folder in note != nil && folder == nil }
            .sink { [unowned self] _ in notes.prepareFolder() }
            .store(in: &cancellables)

        dictionaryStore.$dictionary
            .sink { [unowned self] dictionary in
                engine.updateVocabulary(dictionary)
                // Only a file that was really read says which words are gone; a fallback or a failed read keeps the marks.
                if dictionaryStore.hasReadFileInUse { corrections.dictionaryChanged(dictionary) }
            }
            .store(in: &cancellables)

        settings.$learnFromCorrections
            .dropFirst()
            .filter { !$0 }
            .sink { [unowned self] _ in dictation.stopLearningFromCorrections() }
            .store(in: &cancellables)

        settings.$useScreenWords
            .sink { [unowned self] on in engine.wantsKeywordModel = on }
            .store(in: &cancellables)

        // Event monitors installed before Accessibility was granted stay deaf; add them again.
        // D-19: allowing it in System Settings can leave the settings window on another desktop; bring it
        // back while it is still open (a window the user closed stays closed).
        permissions.onAccessibilityGranted = { [unowned self] in
            hotkeys.reinstallMonitors()
            settingsWindow.accessibilityWasGranted()
            setupWindow.bringBackIfOpen()
        }
        // D-51: allowing the microphone in System Settings brings the assistant back the same way.
        permissions.onMicrophoneGranted = { [unowned self] in setupWindow.bringBackIfOpen() }

        #if MURMELI_TEST_HOOKS
        // The update check's build loads no model: it only updates itself (#97).
        if TestSession.isUpdateSession {
            testSession?.log("model skipped")
        } else {
            Task { await engine.prepare() }
        }
        #else
        Task { await engine.prepare() }
        #endif

        // D-51: the assistant once per installation; later, Settings → General while a permission is missing.
        switch FirstLaunch.decide(isFirstLaunch: settings.isFirstLaunch, allGranted: permissions.allGranted,
                                  showSettings: showSettings) {
        case .assistant: showSetup(.full)
        case .settings: settingsWindow.show(.general)
        case .nothing: break
        }
        Log.app.info("\(AppInfo.name, privacy: .public) \(AppInfo.version, privacy: .public) started")
    }

    /// Opens the main window (#118, D-54), at a section when one is given. Leaving an unsaved note asks first, as a
    /// click in the sidebar does (#169, AC6); kept, the window opens on the note.
    func showMain(_ section: MainSection? = nil, activating: Bool = true) {
        // Opened from closed with no section asked for: the app section used last, not a settings page (D-90).
        let closed = (mainWindow.window as? PagedWindow).map { $0.isClosed } ?? true
        let wanted = section ?? (closed && mainModel.section?.pane != nil ? mainModel.lastAppSection : nil)
        if let wanted, let next = MainWindowView.sectionChange(from: mainModel.section, to: wanted,
                                                               mayLeave: { [unowned self] in notesList?.detail.mayLeave() ?? true }) {
            mainModel.section = next
        }
        mainWindow.show(activating: activating)
    }

    /// Opens the setup assistant at its first step (D-51); `activating: false` is for `demo check`.
    func showSetup(_ steps: SetupSteps, activating: Bool = true) {
        // "Show tutorial" while the first-launch assistant is still open keeps its place in the full flow.
        if !(setupWindow.isOpen && setupAssistant.flow.steps.count > steps.steps.count) {
            setupAssistant.start(steps)
        }
        setupWindow.show(activating: activating)
    }

    #if MURMELI_TEST_HOOKS
    /// A test session (#45): throwaway data, fixed test shortcuts, the clip instead of the microphone, no
    /// Settings window, and each step in the session's log.
    private func startTestSession(_ session: TestSession) {
        // Rewriting is off in the throwaway settings; the rewriter exists so quitting can unload it (#38).
        rewriter = LlamaRewriter(modelURL: rewriteModel.url)
        session.log(AXIsProcessTrusted() ? "accessibility trusted" : "accessibility missing")
        // A mirror without its own model folder would download into the owner's folder: refused too.
        if TestSession.registryRefused || (TestSession.registry != nil && TestSession.modelsOverride == nil) {
            session.log("test registry refused")
        }
        settings.spokenLanguages = ["en"]
        settings.playSounds = false
        settings.historyRetention = .week
        // Words from corrections on, so the harness checks a hand correction and the main thread with it (#77).
        settings.learnFromCorrections = true
        settings.pushToTalk = TestSession.pushToTalk
        settings.toggle = TestSession.toggle
        // Paste last dictation has a standard shortcut on a new installation (D-116); never the installed copy's.
        settings.pasteLast = TestSession.pasteLast
        // Voice notes (#85) into the session's own folder.
        settings.note = TestSession.note
        settings.notesFolder = nil
        // Never the owner's Murmeli folder (#200, AC11).
        settings.murmeliFolder = nil
        // Translation (#65) into English.
        settings.translate = TestSession.translate
        // Read aloud (#132), silent: the check follows the steps, not the speakers.
        settings.readAloud = TestSession.readAloud
        settings.translationTarget = "en"
        dictionaryStore = DictionaryStore(fileURL: session.dictionaryURL)
        corrections = CorrectionStore(dictionaryStore: dictionaryStore,
                                      fileURL: session.dictionaryURL.deletingLastPathComponent()
                                          .appendingPathComponent("Corrections.json"))
        notes = NoteStore(settings: settings, defaultFolder: session.folder.appendingPathComponent("Notes", isDirectory: true))
        history = HistoryStore(retention: .week, directory: nil)
        // Rewriting by app (#95): the model from the models folder (read only), an app rule, a website rule and a
        // notes style, in the throwaway settings only.
        var rewritingSetup: DictationController.Rewriting?
        if TestSession.rewriting {
            settings.rewriteByApp = true
            settings.appTemplates = [AppTemplate(bundleID: TestSession.ruleAppBundleID, appName: "Rule Target", style: .formal)]
            settings.websiteTemplates = [WebsiteTemplate(host: TestSession.websiteHost, style: .short)]
            settings.noteStyle = .formal
            rewritingSetup = .init(model: rewriteModel, rewriter: rewriter)
        }
        let clip = FileAudioSource(clipURL: session.clipURL)
        clip.onStop = { session.log("audio source stopped") }
        // Without a microphone (#98): the real check (D-26) runs on an empty device list, with microphone access
        // taken as granted, so macOS never asks the test build for it.
        let noMicrophone = TestSession.noMicrophone
        dictation = DictationController(
            settings: settings, engine: engine, dictionaryStore: dictionaryStore,
            permissions: noMicrophone ? Permissions(preview: .authorized, accessibility: AXIsProcessTrusted()) : permissions,
            hotkeys: hotkeys, overlay: overlay, stats: stats, history: history,
            languageUsage: languageUsage, rewriting: rewritingSetup, corrections: corrections, notes: notes,
            recorder: clip,
            checksMicrophone: noMicrophone,
            inputChoice: { _ in InputDeviceChoice.choose(preferredUID: nil, defaultUID: nil, devices: []) })
        dictation.onStep = { step in session.log(step) }
        finishLaunching(showSettings: false)
        if TestSession.rewriting {
            // Loaded right after the start ("rewriting model loaded"), so the first dictation never waits for a cold
            // model; the check waits for that line. Held as latency-critical work, so App Nap never delays the
            // main thread the check measures.
            testActivity = ProcessInfo.processInfo.beginActivity(
                options: [.userInitiated, .latencyCritical], reason: "Murmeli rewriting check")
            if rewriteModel.isReady {
                let started = Date()
                let rewriter = rewriter!
                Task { @MainActor in
                    let loaded = await rewriter.loadForTest()
                    session.log(loaded ? "rewriting model loaded \(Int(Date().timeIntervalSince(started) * 1000)) ms"
                                       : "rewriting model failed")
                }
            } else {
                session.log("rewriting model missing")
            }
        }
        session.log(hotkeys.unavailable.isEmpty ? "shortcuts registered" : "shortcut unavailable")
        if TestSession.isUpdateSession {
            session.log("version \(AppInfo.version) \(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "")")
            UpdateTestLog.shared.attach { session.log($0) }
        }
        // Last, so the harness reads the lines above as soon as it sees this one.
        session.log("started \(TestSession.marker)")
        // Each model state once, states only (#93, D-43). FluidAudio also reports "downloading" for files already
        // on disk and loads in several passes, so downloading counts only with files to fetch.
        let once = { [unowned self] (line: String) in
            if testModelLines.insert(line).inserted { session.log(line) }
        }
        engine.onTestProgress = { progress in
            if case .downloading(_, let total) = progress.phase, total > 0 { once("model downloading") }
        }
        // The dictionary in use and the word boosting list, as counts only (#96, D-43).
        dictionaryStore.$dictionary
            .map { "dictionary \($0.terms.count) terms \($0.replacements.count) replacements \($0.snippets.count) snippets" }
            .removeDuplicates()
            .sink { line in session.log(line) }
            .store(in: &cancellables)
        // How many entries have a counter, as a count only (#109): a folder that can't be reached keeps them.
        stats.$dictionaryUsage
            .map { "dictionary usage stored \($0.storedEntries)" }
            .removeDuplicates()
            .sink { line in session.log(line) }
            .store(in: &cancellables)
        engine.$vocabularyState
            .compactMap { state -> String? in
                switch state {
                case .active(let count): return "vocabulary active \(count)"
                case .off: return "vocabulary off"
                case .failed: return "vocabulary failed"
                case .loading: return nil
                }
            }
            .removeDuplicates()
            .sink { line in session.log(line) }
            .store(in: &cancellables)
        // The rewriting model's state, each change once (#94, D-43).
        rewriteModel.$state
            .map { state -> String in
                switch state {
                case .absent: return "absent"
                case .downloading: return "downloading"
                case .verifying: return "verifying"
                case .ready: return "ready"
                case .failed: return "failed"
                }
            }
            .removeDuplicates()
            .sink { name in session.log("rewriting model \(name)") }
            .store(in: &cancellables)
        engine.$state
            .sink { state in
                switch state {
                case .compiling, .loading: once("model preparing")
                case .ready: once("model ready")
                case .failed: once("model failed")
                case .idle, .downloading: break
                }
            }
            .store(in: &cancellables)
        testCommands = TestCommands(session: session, handlers: [
            "quit": { _ in NSApp.terminate(nil) },
            // Reads the front page's host as a website rule would and logs whether it matches (#95).
            "page-host": { arguments in
                Task { session.log(await TestSession.pageHostLine(expected: arguments.first ?? "")) }
            },
            // Shows a Settings pane without taking the focus and logs what it showed (#94): states only.
            "open-settings": { [unowned self] arguments in
                guard let pane = arguments.first.flatMap(SettingsWindowController.Pane.init(rawValue:)) else { return }
                UIProbe.isRecording = true
                UIProbe.reset()
                settingsWindow.show(pane, activating: false)
                Task { @MainActor [unowned self] in
                    try? await Task.sleep(for: .milliseconds(700))
                    switch pane {
                    case .languages:
                        session.log("settings languages: files deleted \(UIProbe.count("languages.filesDeleted") > 0 ? "yes" : "no"), show model files \(self.engine.modelOnDisk ? "on" : "off")")
                    case .rewriting:
                        session.log("settings rewriting: not downloaded \(UIProbe.count("rewriting.modelAbsent") > 0 ? "yes" : "no")")
                    default:
                        session.log("settings \(pane.rawValue) shown")
                    }
                }
            },
            "close-settings": { [unowned self] _ in settingsWindow.window?.close() },
            // The update check (#97): what the menu's "Check for Updates…" does, and a button of Sparkle's window.
            "update-check": { [unowned self] _ in updater.checkForUpdates() },
            "update-press": { arguments in
                let titles: [String]
                switch arguments.first {
                case "install": titles = ["Install Update"]
                case "relaunch": titles = ["Install and Relaunch", "Relaunch"]
                // Never "Cancel": that button of the "Checking for updates" window would end the check.
                default: titles = ["Cancel Update", "OK", "Done", "Remind Me Later"]
                }
                session.log("update press \(arguments.first ?? "") \(UpdateTestLog.press(titles))")
            },
            // A screen lock and a wake, inside this process only (#98): never the system-wide notifications, which
            // other apps react to.
            "lock": { _ in
                NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.sessionDidResignActiveNotification,
                                                           object: NSWorkspace.shared)
            },
            "wake": { _ in
                NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.didWakeNotification, object: NSWorkspace.shared)
            },
            // The input changes while recording, as when headphones connect; "gone" also takes the last one away, "back"
            // brings it back (#283).
            "input": { arguments in
                if let state = arguments.first { clip.isGone = state == "gone" }
                clip.onInterrupted?()
            },
            // Chooses a dictionary folder as Settings → General does, without the panel (#96): the rest of the
            // line is the path, so a space works. Logs the outcome as a state.
            "dictionary-folder": { [unowned self] arguments in
                let folder = URL(fileURLWithPath: arguments.joined(separator: " "), isDirectory: true)
                do {
                    switch try dictionaryStore.choose(folder, settings: settings) {
                    case .copied: session.log("dictionary folder copied")
                    case .usedExisting: session.log("dictionary folder used existing")
                    case nil: session.log("dictionary folder default")
                    }
                } catch DictionaryLocation.Failure.unreachable {
                    session.log("dictionary folder unreachable")
                } catch {
                    session.log("dictionary folder failed")
                }
            },
            // Imports a dictionary file as the main window's Dictionary does, without the panel (#110): the rest of the line
            // is the path. Logs counts or the kind of failure only, never an entry.
            "dictionary-import": { [unowned self] arguments in
                let file = URL(fileURLWithPath: arguments.joined(separator: " "))
                Task { @MainActor in
                    do {
                        let preview = try await dictionaryStore.previewImport(from: file)
                        let result = try await dictionaryStore.importEntries(preview)
                        session.log("dictionary import added \(result.added) duplicates \(result.duplicates) invalid \(result.invalid)")
                    } catch {
                        session.log("dictionary import failed \(Self.failureKind(error))")
                    }
                }
            },
            // Exports the dictionary file to the path (#110).
            "dictionary-export": { [unowned self] arguments in
                let file = URL(fileURLWithPath: arguments.joined(separator: " "))
                Task { @MainActor in
                    do {
                        try await dictionaryStore.export(to: file)
                        session.log("dictionary export done")
                    } catch {
                        session.log("dictionary export failed \(Self.failureKind(error))")
                    }
                }
            },
            // Your languages, e.g. "de en" (#65): a German clip is then heard as German.
            "spoken-languages": { [unowned self] arguments in
                settings.spokenLanguages = arguments
            },
            // The style of the rule stand-in's app rule: a style's raw value (#140).
            "rule-style": { [unowned self] arguments in
                guard let style = arguments.first.flatMap(RewriteStyle.init(rawValue:)) else { return }
                settings.appTemplates = [AppTemplate(bundleID: TestSession.ruleAppBundleID, appName: "Rule Target", style: style)]
            },
            // The notes style: a style's raw value or "none" (#95).
            "note-style": { [unowned self] arguments in
                settings.noteStyle = arguments.first.flatMap(RewriteStyle.init(rawValue:))
            },
        ])
        testCommands?.start()
    }

    /// A dictionary import or export failure as a state for the test log (#110), never a path or an entry.
    private static func failureKind(_ error: Error) -> String {
        switch error {
        case DictionaryLocation.Failure.unreachable: return "unreachable"
        case DictionaryLocation.Failure.notDownloaded: return "not downloaded"
        case DictionaryStore.EditFailure.notWritable: return "read-only"
        case DictionaryStore.ImportFailure.notText: return "not text"
        case DictionaryStore.ImportFailure.noEntries: return "no entries"
        default: return "other"
        }
    }
    #endif

    /// llama.cpp stops the process at exit while a model is loaded, so the rewriting model goes first (#38).
    func applicationWillTerminate(_ notification: Notification) {
        muter.restore()
        dictation?.finishPendingPaste()
        history.finishWriting()
        corrections?.finishWriting()
        rewriter?.unload(wait: true)
        AppRelauncher.reopenAfterQuit()
    }

    /// Window state AppKit saves for Murmeli is only read back with secure coding.
    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
        true
    }

    /// The app menu's "About Murmeli": Settings → About, with the version, the licences and updates (#149).
    @objc func showAbout(_ sender: Any?) {
        settingsWindow.show(.about)
    }

    /// The app menu's "Settings…" (⌘,), while a Murmeli window is open (#149).
    @objc func openSettingsFromMenu(_ sender: Any?) {
        settingsWindow.show()
    }

    /// Open With → Murmeli on an audio or video file (#117, D-78); Murmeli is never the default app for one.
    func application(_ application: NSApplication, open urls: [URL]) {
        if let fileWindows { fileWindows.transcribe(urls) } else { pendingFiles += urls }
    }

    /// Quitting with an unsaved note asks first (#147).
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if notesList?.detail.mayLeave() == false {
            AppRelauncher.cancel()
            return .terminateCancel
        }
        // A meeting under way is stopped and its last pieces written before quitting (#112, D-82).
        // One that couldn't be saved is asked about first (#281, D-143).
        if let meetings, meetings.isBusy || meetings.hasUnsavedTranscript {
            Task { @MainActor in
                await meetings.stopForQuit()
                let quits = await meetings.mayLetGo()
                if !quits { AppRelauncher.cancel() }
                NSApp.reply(toApplicationShouldTerminate: quits)
            }
            return .terminateLater
        }
        return .terminateNow
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        // Opening the app again (from Finder, Spotlight or a click on its Dock icon) shows the main window (#118,
        // D-54), restoring it when minimized; with one of Murmeli's own windows on screen, macOS just brings it forward
        // (#149). macOS's `flag` may count the status item or the pill, so Murmeli asks its own windows.
        let ownWindowShown = mainWindow.isOpen || settingsWindow.window?.isVisible == true || setupWindow?.isOpen == true
        if !ownWindowShown { showMain() }
        return true
    }
}
