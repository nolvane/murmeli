import AppKit
import SwiftUI
import Combine

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let settings = AppSettings()
    private let engine = TranscriptionEngine()
    private let permissions = Permissions()
    private let hotkeys = HotkeyManager()
    private let overlay = OverlayController()
    private let stats = StatsStore()
    private let languageUsage = LanguageUsageStore()
    private let updater = Updater()
    private let rewriteModel = RewriteModel()
    private var rewriter: LlamaRewriter!
    private var dictionaryStore: DictionaryStore!
    private var dictation: DictationController!
    private var statusItem: StatusItemController!
    private var history: HistoryStore!
    private var settingsWindow: SettingsWindowController!
    private var historyWindow: HostingWindowController<HistoryView>!
    private var cancellables: Set<AnyCancellable> = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        dictionaryStore = DictionaryStore(folder: settings.dictionaryFolder.map { URL(fileURLWithPath: $0, isDirectory: true) })
        history = HistoryStore(retention: settings.historyRetention)
        rewriter = LlamaRewriter(modelURL: rewriteModel.url)
        dictation = DictationController(
            settings: settings, engine: engine, dictionaryStore: dictionaryStore,
            permissions: permissions, hotkeys: hotkeys, overlay: overlay, stats: stats, history: history,
            languageUsage: languageUsage, rewriting: .init(model: rewriteModel, rewriter: rewriter))
        settingsWindow = SettingsWindowController { [unowned self] pane in
            switch pane {
            case .general:
                AnyView(GeneralPane(settings: settings, permissions: permissions))
            case .dictation:
                AnyView(DictationPane(settings: settings, hotkeys: hotkeys))
            case .statistics:
                AnyView(StatisticsPane(settings: settings, stats: stats))
            case .languages:
                AnyView(LanguagesPane(settings: settings, engine: engine, languageUsage: languageUsage))
            case .dictionary:
                AnyView(DictionaryPane(settings: settings, engine: engine, dictionaryStore: dictionaryStore))
            case .rewriting:
                AnyView(RewritingPane(settings: settings, model: rewriteModel,
                                      unloadModel: { [unowned self] in rewriter.unload() }))
            case .history:
                AnyView(HistoryPane(settings: settings, history: history,
                                    openHistory: { [unowned self] in historyWindow.show() }))
            case .about:
                AnyView(AboutPane(updater: updater))
            }
        }
        historyWindow = HostingWindowController(
            title: String(localized: "History"),
            size: NSSize(width: 520, height: 600), minimumSize: NSSize(width: 460, height: 360)
        ) { [unowned self] in
            HistoryView(history: history, settings: settings,
                        copy: { [unowned self] text in dictation.copy(text, confirm: false) },
                        openSettings: { [unowned self] in settingsWindow.show(.history) })
        }
        statusItem = StatusItemController(
            settings: settings, engine: engine, dictation: dictation, dictionaryStore: dictionaryStore,
            stats: stats, history: history, updater: updater,
            openSettings: { [unowned self] in settingsWindow.show() },
            openHistory: { [unowned self] in historyWindow.show() })

        settings.$historyRetention
            .sink { [unowned self] retention in history.retention = retention }
            .store(in: &cancellables)

        settings.$pushToTalk.combineLatest(settings.$toggle)
            .sink { [unowned self] pushToTalk, toggle in
                hotkeys.configure(pushToTalk: pushToTalk, toggle: toggle)
            }
            .store(in: &cancellables)

        dictionaryStore.$dictionary
            .sink { [unowned self] dictionary in engine.updateVocabulary(dictionary) }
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
        }

        Task { await engine.prepare() }

        if settings.isFirstLaunch || !permissions.allGranted {
            settingsWindow.show(.general)
        }
        Log.app.info("\(AppInfo.name, privacy: .public) \(AppInfo.version, privacy: .public) started")
    }

    /// llama.cpp stops the process at exit while a model is loaded, so the rewriting model goes first (#38).
    func applicationWillTerminate(_ notification: Notification) {
        rewriter?.unload(wait: true)
    }

    /// Window state AppKit saves for Murmeli is only read back with secure coding.
    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
        true
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        // Opening the app again (e.g. from Finder or Spotlight) shows the settings.
        settingsWindow.show()
        return true
    }
}
