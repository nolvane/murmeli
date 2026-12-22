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
    /// The main window with history, notes and statistics (#118, D-54).
    private let openMain: () -> Void
    /// Words from corrections (#77, D-41): the menu line and where it leads.
    private let corrections: CorrectionStore?
    private let openDictionaryWindow: () -> Void
    /// Voice notes (#85): "Open last note".
    private let notes: NoteStore?
    /// "Transcribe file…" and files dropped on the icon (#117, D-78).
    var chooseFiles: () -> Void = {}
    var transcribeFiles: ([URL]) -> Void = { _ in }
    /// "Record meeting…" and "Stop meeting" (#112, D-82); the reminder also appears by itself when a call starts (#226, D-119).
    var isMeetingRecording: () -> Bool = { false }
    var toggleMeeting: () -> Void = {}
    private var cancellables: Set<AnyCancellable> = []

    init(settings: AppSettings, engine: TranscriptionEngine, dictation: DictationController,
         dictionaryStore: DictionaryStore, stats: StatsStore, history: HistoryStore, updater: Updater,
         openSettings: @escaping () -> Void, openHistory: @escaping () -> Void, openMain: @escaping () -> Void = {},
         corrections: CorrectionStore? = nil, openDictionaryWindow: @escaping () -> Void = {},
         notes: NoteStore? = nil) {
        self.settings = settings
        self.engine = engine
        self.dictation = dictation
        self.dictionaryStore = dictionaryStore
        self.stats = stats
        self.history = history
        self.updater = updater
        self.openSettings = openSettings
        self.openHistory = openHistory
        self.openMain = openMain
        self.corrections = corrections
        self.openDictionaryWindow = openDictionaryWindow
        self.notes = notes
        super.init()

        let menu = NSMenu()
        menu.delegate = self
        // The items say themselves when they are enabled (no model yet, nothing to copy).
        menu.autoenablesItems = false
        statusItem.menu = menu
        // `demo check`'s menus are built and read, never shown in the menu bar (#190, D-98): the item leaves the menu bar
        // and keeps its menu and button. Hiding it instead would store the hidden state in the app's defaults, where
        // the installed app's icon is kept too.
        if WindowStage.area != nil { NSStatusBar.system.removeStatusItem(statusItem) }
        statusItem.button?.toolTip = AppInfo.name
        // A menu bar without a notch is only about 24 pt high: never let a symbol overflow it (#15).
        statusItem.button?.imageScaling = .scaleProportionallyDown
        // An audio or video file dropped on the icon is transcribed (#117, D-78); the status bar window forwards
        // the drop to its delegate.
        registerForDrops()
        // macOS may make the status bar's window anew when displays change; register with the new one.
        NotificationCenter.default.addObserver(self, selector: #selector(registerForDrops),
                                               name: NSApplication.didChangeScreenParametersNotification, object: nil)

        dictation.$phase.combineLatest(engine.$state)
            .receive(on: RunLoop.main)
            .sink { [weak self] _, _ in self?.updateIcon() }
            .store(in: &cancellables)
        updateIcon()
        observeDisplayChanges()
        // Once the item has its window and display, record the starting geometry (#20).
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            lastDisplay = currentDisplay()
            logGeometry(reason: "start")
        }
    }

    // MARK: - Icon

    static let iconPointSize: CGFloat = 13

    private func updateIcon() {
        guard let button = statusItem.button else { return }
        button.image = Self.iconImage(for: StatusIcon.look(for: iconPhase))
        button.setAccessibilityLabel(accessibilityName)
    }

    /// What the button tells VoiceOver now, for `demo check`.
    var shownAccessibilityName: String? { statusItem.button?.accessibilityLabel() }

    /// What VoiceOver calls the icon: the app and what it does now, in the words of the menu's status line (#290, D-152).
    var accessibilityName: String {
        "\(AppInfo.name), \(statusLine.replacingOccurrences(of: "…", with: "").trimmingCharacters(in: .whitespaces))"
    }

    /// The dictation wins over the model's state; while the model is not ready, downloading gets its own
    /// badge and everything else (waiting, loading, optimizing) the preparing badge (#40).
    private var iconPhase: StatusIcon.Phase {
        switch dictation.phase {
        case .recording: return .recording
        case .transcribing: return .transcribing
        case .idle: break
        }
        switch engine.state {
        case .ready: return .ready
        case .failed: return .failed
        case .downloading: return .downloading
        case .idle, .loading, .compiling: return .preparing
        }
    }

    /// The icon for a look, drawn into the fixed canvas. Also used by `render-previews`.
    static func iconImage(for look: StatusIcon.Look) -> NSImage? {
        let badge = look.badge.flatMap {
            NSImage(systemSymbolName: $0.symbol, accessibilityDescription: nil)?
                .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: iconPointSize, weight: .bold)
                    .applying(look.tintRed ? NSImage.SymbolConfiguration(paletteColors: [.systemRed]) : .init()))
        }
        return canvasImage(for: marmotImage(tinted: look.tintRed), badge: badge, template: !look.tintRed)
    }

    /// The marmot's height and width in the menu bar: 16 pt, like the system's icons (#15), in a canvas a point taller
    /// above and below (D-22); its
    /// round bottom leaves the corners free, so it doesn't look bigger than they do (#183).
    static let marmotPointSize: CGFloat = 16

    /// The marmot's head at menu bar size (#183, D-94): one color, the eye cut out. Black for a template image,
    /// or the menu bar's opaque text color, resolved when the image is drawn, next to the red recording dot.
    static func marmotImage(tinted: Bool) -> NSImage {
        let size = NSSize(width: marmotPointSize, height: marmotPointSize)
        let image = NSImage(size: size, flipped: true) { _ in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            let box = Marmot.menuBarViewBox
            // Device pixels per point: a display without Retina gets no eye, a blurred pixel there (8.2).
            let oneX = abs(context.userSpaceToDeviceSpaceTransform.d) < 1.5
            context.beginTransparencyLayer(auxiliaryInfo: nil)
            context.clip(to: CGRect(origin: .zero, size: size))
            context.scaleBy(x: size.width / box.width, y: size.height / box.height)
            context.translateBy(x: -box.minX, y: -box.minY)
            context.addPath(Marmot.menuBarFigure())
            context.setFillColor((tinted ? NSColor.textColor : NSColor.black).cgColor)
            context.fillPath()
            if !oneX {
                context.setBlendMode(.clear)
                context.fillEllipse(in: Marmot.menuBarEye)
            }
            context.endTransparencyLayer()
            return true
        }
        image.accessibilityDescription = AppInfo.name
        return image
    }

    /// The icon (the marmot) drawn into a fixed canvas, centered on the pixel grid of whatever it is drawn in, so the
    /// status item redraws it for each display instead of keeping a layout from another one (#20, D-22).
    /// A badge is drawn small into the bottom trailing corner, with a clear gap cut around it; the canvas
    /// comes from the symbol alone, so the badge never makes the icon bigger (#40, D-22).
    private static func canvasImage(for symbol: NSImage, badge: NSImage?, template: Bool) -> NSImage {
        let symbolSize = symbol.size
        let canvas = StatusIconLayout.canvasSize(symbol: symbolSize, thickness: NSStatusBar.system.thickness)
        let image = NSImage(size: canvas, flipped: false) { _ in
            // Device pixels per point of the context this image is drawn into right now (1, 2, or a
            // scaled display's value); without a context, assume Retina.
            let scale = NSGraphicsContext.current.map { abs($0.cgContext.userSpaceToDeviceSpaceTransform.d) } ?? 2
            let context = badge == nil ? nil : NSGraphicsContext.current?.cgContext
            // A layer of its own, so cutting the gap clears only the icon, never what it is drawn onto.
            context?.beginTransparencyLayer(auxiliaryInfo: nil)
            symbol.draw(in: StatusIconLayout.drawRect(symbol: symbolSize, canvas: canvas, scale: scale))
            if let badge, let context {
                let rect = StatusIconLayout.badgeRect(canvas: canvas, scale: scale)
                let gap = StatusIconLayout.badgeGap
                context.saveGState()
                context.setBlendMode(.clear)
                context.fillEllipse(in: rect.insetBy(dx: -gap, dy: -gap))
                context.restoreGState()
                // The glyph is scaled into the badge circle, not drawn at its own (larger) size, keeping its
                // proportions.
                let fit = min(rect.width / badge.size.width, rect.height / badge.size.height)
                let size = CGSize(width: badge.size.width * fit, height: badge.size.height * fit)
                badge.draw(in: CGRect(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2,
                                      width: size.width, height: size.height))
            }
            context?.endTransparencyLayer()
            return true
        }
        image.isTemplate = template
        image.accessibilityDescription = AppInfo.name
        return image
    }

    /// The live status item sits in the active display's menu bar; other displays show a copy the system
    /// draws. When the item moves to another display or scale, set the icon again and lay the button out
    /// again, so nothing laid out for the notched display's taller menu bar is kept (#20, D-22).
    /// Registered once; the controller lives as long as the app, so the observers are never removed.
    private func observeDisplayChanges() {
        let center = NotificationCenter.default
        let windowEvents: [(Notification.Name, String)] = [
            (NSWindow.didChangeScreenNotification, "screen"),
            (NSWindow.didChangeBackingPropertiesNotification, "backing"),
            (NSWindow.didMoveNotification, "move"),
        ]
        for (name, reason) in windowEvents {
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                MainActor.assumeIsolated {
                    guard let self, let window = note.object as? NSWindow,
                          window === self.statusItem.button?.window else { return }
                    self.refreshForDisplay(reason: reason)
                }
            }
        }
        center.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil,
                           queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshForDisplay(reason: "parameters") }
        }
    }

    /// The display, menu bar height and scale the icon was last set for. A move within the same menu bar
    /// (other items shifting) or a repeated display notification changes none of them and is ignored, so
    /// the log stays quiet; a screen or backing change of the item's own window always counts.
    private var lastDisplay: (screen: CGRect, barHeight: CGFloat, scale: CGFloat)?

    private func currentDisplay() -> (screen: CGRect, barHeight: CGFloat, scale: CGFloat) {
        let window = statusItem.button?.window
        return (screen: window?.screen?.frame ?? .zero, barHeight: window?.frame.height ?? 0,
                scale: window?.screen?.backingScaleFactor ?? 0)
    }

    private func refreshForDisplay(reason: String) {
        guard let button = statusItem.button else { return }
        let display = currentDisplay()
        if reason == "move" || reason == "parameters", let last = lastDisplay, last == display { return }
        lastDisplay = display
        updateIcon()
        button.needsLayout = true
        button.needsDisplay = true
        logGeometry(reason: reason)
    }

    /// Sizes only, never text: what an affected display reports, to find the cause if it still happens (#20).
    private func logGeometry(reason: String) {
        guard let button = statusItem.button else { return }
        let window = button.window
        let content = NSStringFromRect(window?.contentView?.bounds ?? .zero)
        let windowFrame = NSStringFromRect(window?.frame ?? .zero)
        let screenFrame = NSStringFromRect(window?.screen?.frame ?? .zero)
        let scale = window?.screen?.backingScaleFactor ?? 0
        let image = NSStringFromSize(button.image?.size ?? .zero)
        let frame = NSStringFromRect(button.frame)
        let bounds = NSStringFromRect(button.bounds)
        Log.statusItem.notice(
            "Status item \(reason, privacy: .public): button \(frame, privacy: .public) bounds \(bounds, privacy: .public) content \(content, privacy: .public) window \(windowFrame, privacy: .public) screen \(screenFrame, privacy: .public) scale \(scale, privacy: .public) image \(image, privacy: .public)")
    }

    // MARK: - Menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        menu.addItem(StatsMenuView.menuItem(stats: stats.stats, typingWordsPerMinute: settings.typingWordsPerMinute))
        menu.addItem(.separator())

        menu.addItem(disabledItem(statusLine, bold: true))
        // One line per shortcut, wrapping at the statistics' width, so the hint never sets the menu's width (#41).
        let hint = shortcutHintLines
        if !hint.isEmpty { menu.addItem(StatsMenuView.hintItem(lines: hint)) }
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

        // For a few minutes after a transcription failed (#289, D-151).
        if dictation.canTryAgain {
            let again = NSMenuItem(title: String(localized: "Transcribe again"), action: #selector(transcribeAgain), keyEquivalent: "")
            again.target = self
            menu.addItem(again)
        }

        let copy = NSMenuItem(title: String(localized: "Copy last dictation"), action: #selector(copyLast), keyEquivalent: "")
        copy.target = self
        copy.isEnabled = dictation.lastDictationText != nil
        menu.addItem(copy)
        menu.addItem(historyItem())

        // The tidier menu (#183, D-99): what you do often, then meetings, files and notes, then the window; what the
        // main window already has (the notes folder, the dictionary, how Murmeli works, the update check) is there.
        menu.addItem(.separator())

        let meeting = NSMenuItem(
            title: isMeetingRecording() ? String(localized: "Stop meeting") : String(localized: "Record meeting…"),
            action: #selector(toggleMeetingRecording), keyEquivalent: "")
        meeting.target = self
        // Meetings are still being tried out (#267, D-134): macOS's own badge, so the title stays as it is.
        meeting.badge = NSMenuItemBadge(string: String(localized: "Beta"))
        menu.addItem(meeting)

        let transcribe = NSMenuItem(title: String(localized: "Transcribe file…"), action: #selector(chooseFilesToTranscribe),
                                    keyEquivalent: "")
        transcribe.target = self
        menu.addItem(transcribe)

        if notes != nil, settings.note != nil {
            let open = NSMenuItem(title: String(localized: "Open last note"), action: #selector(openLastNote), keyEquivalent: "")
            open.target = self
            menu.addItem(open)
        }

        menu.addItem(.separator())

        if let unseen = corrections?.learning.unseen, unseen > 0 {
            let added = NSMenuItem(title: String(localized: "Words added from your corrections: \(unseen)"),
                                   action: #selector(showAddedWords), keyEquivalent: "")
            added.target = self
            added.image = NSImage(systemSymbolName: "sparkles", accessibilityDescription: nil)
            menu.addItem(added)
        }

        let main = NSMenuItem(title: String(localized: "Open \(AppInfo.name)…"), action: #selector(showMain), keyEquivalent: "")
        main.target = self
        menu.addItem(main)

        let settingsItem = NSMenuItem(title: String(localized: "Settings…"), action: #selector(showSettings), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)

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
        case .compiling: return String(localized: "Optimizing model for this Mac…")
        case .ready: return String(localized: "Ready")
        case .failed: return String(localized: "Speech model unavailable")
        }
    }

    private var shortcutHintLines: [String] {
        var lines: [String] = []
        if let pushToTalk = settings.pushToTalk { lines.append(String(localized: "Hold \(KeyNames.display(pushToTalk)) to talk")) }
        if let toggle = settings.toggle { lines.append(String(localized: "\(KeyNames.display(toggle)) to start or stop")) }
        return lines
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

    @objc private func transcribeAgain() {
        // After the menu closed, so the app in front has its focus back.
        DispatchQueue.main.async { [weak self] in self?.dictation.tryAgain() }
    }

    @objc private func toggleDictation() { dictation.toggle() }
    @objc private func copyLast() { dictation.copyLastTranscript() }
    @objc private func copyEntry(_ sender: NSMenuItem) {
        if let text = sender.representedObject as? String { dictation.copy(text) }
    }
    @objc private func showHistory() { openHistory() }
    @objc private func showMain() { openMain() }
    /// The words added from corrections: the main window on Dictionary (#169, D-86).
    @objc private func showAddedWords() { openDictionaryWindow() }
    @objc private func openLastNote() { notes?.openLast() }
    @objc private func chooseFilesToTranscribe() { chooseFiles() }
    @objc private func toggleMeetingRecording() { toggleMeeting() }

    @objc private func registerForDrops() {
        guard let window = statusItem.button?.window else { return }
        window.registerForDraggedTypes([.fileURL])
        if window.delegate == nil || window.delegate === self { window.delegate = self }
    }
    @objc private func showSettings() { openSettings() }
    @objc private func checkForUpdates() { updater.checkForUpdates() }
}

extension StatusItemController: NSWindowDelegate, NSDraggingDestination {
    /// Only audio and video files; anything else is refused, so the icon doesn't take it (AC4).
    static func transcribable(in info: NSDraggingInfo) -> [URL] {
        let urls = info.draggingPasteboard.readObjects(forClasses: [NSURL.self],
                                                        options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        return urls.filter(FileTranscriptWindows.accepts)
    }

    func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        Self.transcribable(in: sender).isEmpty ? [] : .copy
    }

    func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        Self.transcribable(in: sender).isEmpty ? [] : .copy
    }

    func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let urls = Self.transcribable(in: sender)
        guard !urls.isEmpty else { return false }
        transcribeFiles(urls)
        return true
    }
}

private extension NSFont {
    func withWeight(_ weight: NSFont.Weight) -> NSFont {
        NSFont.systemFont(ofSize: pointSize, weight: weight)
    }
}
