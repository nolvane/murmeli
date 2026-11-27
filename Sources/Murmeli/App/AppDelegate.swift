import AppKit
import Combine

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let settings = AppSettings()
    private let engine = TranscriptionEngine()
    private let permissions = Permissions()
    private let hotkeys = HotkeyManager()
    private let overlay = OverlayController()
    private let stats = StatsStore()
    private var dictionaryStore: DictionaryStore!
    private var dictation: DictationController!
    private var statusItem: StatusItemController!
    private var settingsWindow: SettingsWindowController!
    private var cancellables: Set<AnyCancellable> = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        dictionaryStore = DictionaryStore()
        dictation = DictationController(
            settings: settings, engine: engine, dictionaryStore: dictionaryStore,
            permissions: permissions, hotkeys: hotkeys, overlay: overlay, stats: stats)
        settingsWindow = SettingsWindowController { [unowned self] in
            SettingsView(settings: settings, engine: engine, dictionaryStore: dictionaryStore,
                         permissions: permissions, hotkeys: hotkeys, stats: stats)
        }
        statusItem = StatusItemController(
            settings: settings, engine: engine, dictation: dictation, dictionaryStore: dictionaryStore,
            stats: stats, openSettings: { [unowned self] in settingsWindow.show() })

        settings.$pushToTalk.combineLatest(settings.$toggle)
            .sink { [unowned self] pushToTalk, toggle in
                hotkeys.configure(pushToTalk: pushToTalk, toggle: toggle)
            }
            .store(in: &cancellables)

        dictionaryStore.$dictionary
            .sink { [unowned self] dictionary in engine.updateVocabulary(dictionary) }
            .store(in: &cancellables)

        // Event monitors installed before Accessibility was granted stay deaf; add them again.
        permissions.onAccessibilityGranted = { [unowned self] in hotkeys.reinstallMonitors() }

        Task { await engine.prepare() }

        if settings.isFirstLaunch || !permissions.allGranted {
            settingsWindow.show()
        }
        Log.app.info("\(AppInfo.name, privacy: .public) \(AppInfo.version, privacy: .public) started")
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        // Opening the app again (e.g. from Finder or Spotlight) shows the settings.
        settingsWindow.show()
        return true
    }
}
