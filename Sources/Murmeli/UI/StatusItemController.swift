import AppKit
import Combine
import MurmeliKit

/// The menu bar icon and its menu.
@MainActor
final class StatusItemController: NSObject, NSMenuDelegate {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let settings: AppSettings
    private let engine: TranscriptionEngine
    private let dictation: DictationController
    private let dictionaryStore: DictionaryStore
    private let stats: StatsStore
    private let history: HistoryStore
    private let updater: Updater
    private let openSettings: () -> Void
    private let openHistory: () -> Void
    private var cancellables: Set<AnyCancellable> = []

    init(settings: AppSettings, engine: TranscriptionEngine, dictation: DictationController,
         dictionaryStore: DictionaryStore, stats: StatsStore, history: HistoryStore, updater: Updater,
         openSettings: @escaping () -> Void, openHistory: @escaping () -> Void) {
        self.settings = settings
        self.engine = engine
        self.dictation = dictation
        self.dictionaryStore = dictionaryStore
        self.stats = stats
        self.history = history
        self.updater = updater
        self.openSettings = openSettings
        self.openHistory = openHistory
        super.init()

        let menu = NSMenu()
        menu.delegate = self
        // The items say themselves when they are enabled (no model yet, nothing to copy).
        menu.autoenablesItems = false
        statusItem.menu = menu
        statusItem.button?.toolTip = AppInfo.name
        // A menu bar without a notch is only about 24 pt high: never let a symbol overflow it (#15).
        statusItem.button?.imageScaling = .scaleProportionallyDown

        dictation.$phase.combineLatest(engine.$state)
            .receive(on: RunLoop.main)
            .sink { [weak self] _, _ in self?.updateIcon() }
            .store(in: &cancellables)
        updateIcon()
    }

    // MARK: - Icon

    static let iconPointSize: CGFloat = 13

    private func updateIcon() {
        guard let button = statusItem.button else { return }
        let (symbol, tint): (String, NSColor?) = {
            switch dictation.phase {
            case .recording: return ("waveform.circle.fill", .systemRed)
            case .transcribing: return ("waveform.circle", nil)
            case .idle: break
            }
            switch engine.state {
            case .ready: return ("waveform", nil)
            case .failed: return ("exclamationmark.triangle", nil)
            default: return ("arrow.down.circle", nil)
            }
        }()

        // 13 pt keeps every state at 16 pt or less, like the system's own menu bar icons (#15).
        var configuration = NSImage.SymbolConfiguration(pointSize: Self.iconPointSize, weight: .medium)
        if let tint {
            configuration = configuration.applying(NSImage.SymbolConfiguration(paletteColors: [.white, tint]))
        }
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: AppInfo.name)?
            .withSymbolConfiguration(configuration)
        image?.isTemplate = tint == nil
        button.image = image
    }

    // MARK: - Menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        menu.addItem(StatsMenuView.menuItem(stats: stats.stats, typingWordsPerMinute: settings.typingWordsPerMinute))
        menu.addItem(.separator())

        menu.addItem(disabledItem(statusLine, bold: true))
        if let hint = shortcutHint { menu.addItem(disabledItem(hint, bold: false)) }
        if let version = updater.availableVersion {
            let update = NSMenuItem(title: String(localized: "Update to version \(version)…"),
                                    action: #selector(checkForUpdates), keyEquivalent: "")
            update.target = self
            menu.addItem(update)
        }
        menu.addItem(.separator())

        let dictate = NSMenuItem(
            title: dictation.isRecording ? String(localized: "Stop dictation") : String(localized: "Start dictation"),
            action: #selector(toggleDictation), keyEquivalent: "")
        dictate.target = self
        dictate.isEnabled = engine.isReady && dictation.phase != .transcribing
        menu.addItem(dictate)

        let copy = NSMenuItem(title: String(localized: "Copy last dictation"), action: #selector(copyLast), keyEquivalent: "")
        copy.target = self
        copy.isEnabled = dictation.lastTranscript != nil
        menu.addItem(copy)
        menu.addItem(historyItem())

        menu.addItem(.separator())

        let dictionary = NSMenuItem(title: String(localized: "Open dictionary…"), action: #selector(openDictionary), keyEquivalent: "")
        dictionary.target = self
        menu.addItem(dictionary)

        let howItWorks = NSMenuItem(title: String(localized: "How Murmeli works"), action: #selector(openHowItWorks),
                                    keyEquivalent: "")
        howItWorks.target = self
        menu.addItem(howItWorks)

        let settingsItem = NSMenuItem(title: String(localized: "Settings…"), action: #selector(showSettings), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)

        if updater.isAvailable {
            let check = NSMenuItem(title: String(localized: "Check for updates…"), action: #selector(checkForUpdates), keyEquivalent: "")
            check.target = self
            check.isEnabled = updater.canCheck
            menu.addItem(check)
        }

        menu.addItem(.separator())
        let quit = NSMenuItem(title: String(localized: "Quit \(AppInfo.name)"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(quit)
    }

    /// "History" with the latest dictations; choosing one copies it.
    private func historyItem() -> NSMenuItem {
        let item = NSMenuItem(title: String(localized: "History"), action: nil, keyEquivalent: "")
        let submenu = NSMenu()
        let recent = history.history.entries.prefix(Self.recentCount)
        if !history.isOn && recent.isEmpty {
            submenu.addItem(disabledItem(String(localized: "The history is off"), bold: false))
        } else if recent.isEmpty {
            submenu.addItem(disabledItem(String(localized: "No dictations yet"), bold: false))
        } else {
            submenu.addItem(.sectionHeader(title: String(localized: "Click to copy")))
            for entry in recent {
                let entryItem = NSMenuItem(title: entry.preview(maxLength: 48), action: #selector(copyEntry(_:)),
                                           keyEquivalent: "")
                entryItem.target = self
                entryItem.representedObject = entry.text
                entryItem.toolTip = String(entry.text.prefix(600))
                if #available(macOS 14.4, *) { entryItem.subtitle = Self.relativeDetails(of: entry) }
                submenu.addItem(entryItem)
            }
        }
        submenu.addItem(.separator())
        let showAll = NSMenuItem(title: String(localized: "Show history…"), action: #selector(showHistory), keyEquivalent: "")
        showAll.target = self
        submenu.addItem(showAll)
        item.submenu = submenu
        return item
    }

    private static let recentCount = 8

    /// "5 minutes ago · Mail"
    private static func relativeDetails(of entry: DictationHistory.Entry) -> String {
        let when = entry.date.formatted(.relative(presentation: .named))
        guard let app = entry.appName else { return when }
        return "\(when) · \(app)"
    }

    private var statusLine: String {
        switch dictation.phase {
        case .recording: return String(localized: "Listening…")
        case .transcribing: return String(localized: "Transcribing…")
        case .idle: break
        }
        switch engine.state {
        case .idle, .loading: return String(localized: "Loading speech model…")
        case .downloading(let fraction):
            return String(localized: "Downloading the speech model… \(fraction.formatted(.percent.precision(.fractionLength(0))))")
        case .compiling: return String(localized: "Optimising model for this Mac…")
        case .ready: return String(localized: "Ready")
        case .failed: return String(localized: "Speech model unavailable")
        }
    }

    private var shortcutHint: String? {
        var parts: [String] = []
        if let pushToTalk = settings.pushToTalk { parts.append(String(localized: "Hold \(KeyNames.display(pushToTalk)) to talk")) }
        if let toggle = settings.toggle { parts.append(String(localized: "\(KeyNames.display(toggle)) to start or stop")) }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private func disabledItem(_ title: String, bold: Bool) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        let font = bold ? NSFont.menuFont(ofSize: 13).withWeight(.semibold) : NSFont.menuFont(ofSize: 12)
        item.attributedTitle = NSAttributedString(
            string: title,
            attributes: [.font: font, .foregroundColor: bold ? NSColor.labelColor : NSColor.secondaryLabelColor])
        return item
    }

    @objc private func toggleDictation() { dictation.toggle() }
    @objc private func copyLast() { dictation.copyLastTranscript() }
    @objc private func copyEntry(_ sender: NSMenuItem) {
        if let text = sender.representedObject as? String { dictation.copy(text) }
    }
    @objc private func showHistory() { openHistory() }
    @objc private func openDictionary() { dictionaryStore.open() }
    @objc private func openHowItWorks() { NSWorkspace.shared.open(AppInfo.howItWorksURL) }
    @objc private func showSettings() { openSettings() }
    @objc private func checkForUpdates() { updater.checkForUpdates() }
}

private extension NSFont {
    func withWeight(_ weight: NSFont.Weight) -> NSFont {
        NSFont.systemFont(ofSize: pointSize, weight: weight)
    }
}
