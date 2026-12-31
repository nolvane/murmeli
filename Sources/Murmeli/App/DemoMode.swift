#if MURMELI_TOOLS
import AppKit
import MurmeliKit
import SwiftUI

/// `Murmeli demo <listening|transcribing|done|message|settings-<pane>|history|main|menu|check|restore-check> [seconds]`,
/// `Murmeli demo file <audio file> [seconds]`
///
/// Shows one overlay state or window on screen with sample data for a few seconds, for checking the
/// design with real Liquid Glass (which offscreen previews cannot draw). Prints the window number for
/// `screencapture -l`. `check` runs the UI checks instead (`DemoCheck`, #44), `restore-check` the restore of a minimized
/// window from the Dock (#260, D-132). Uses throwaway settings,
/// never yours.
@MainActor
enum DemoMode {
    static var keepAlive: [AnyObject] = []

    static func run(_ arguments: [String]) {
        guard arguments.count >= 2 else {
            FileHandle.standardError.write(Data("Usage: Murmeli demo <state or window> [seconds]\n".utf8))
            exit(2)
        }
        let target = arguments[1]
        let seconds = arguments.count >= 3 ? Double(arguments[2]) ?? 5 : 5
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)

        let defaults = ThrowawayDefaults.make(prefix: "murmeli.demo")
        let settings = AppSettings(defaults: defaults)
        settings.spokenLanguages = ["de-CH", "en"]
        let history = HistoryStore(retention: .week, directory: nil)
        history.showForPreview(sampleHistory())

        if let phase = overlayPhase(target) {
            showOverlay(phase)
        } else if target == "file", arguments.count >= 3 {
            // A file's transcript window (#117, D-78), transcribed with the real model; `seconds` is the fourth argument.
            let engine = TranscriptionEngine()
            let windows = FileTranscriptWindows(engine: engine) {
                .init(dictionary: .empty, languages: settings.spokenLanguages, removeDisfluencies: true, usage: LanguageUsage())
            }
            let started = windows.transcribe([URL(fileURLWithPath: arguments[2])])
            keepAlive.append(windows)
            keepAlive.append(engine)
            Task { await engine.prepare() }
            report(NSApp.windows.first { $0.isVisible && $0.title == started.first?.url.lastPathComponent })
            let stay = arguments.count >= 4 ? Double(arguments[3]) ?? 30 : 30
            for (name, delay) in [("running", 3.0), ("done", stay - 1)] {
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                    guard let frame = NSApp.windows.first(where: { $0.isVisible })?.contentView?.superview,
                          let rep = frame.bitmapImageRepForCachingDisplay(in: frame.bounds) else { return }
                    frame.cacheDisplay(in: frame.bounds, to: rep)
                    let url = FileManager.default.temporaryDirectory.appendingPathComponent("murmeli-demo-file-\(name).png")
                    try? rep.representation(using: .png, properties: [:])?.write(to: url)
                    print("file image \(url.path)")
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + stay) { exit(0) }
            app.run()
            return
        } else if target == "history" {
            let controller = HostingWindowController(
                title: String(localized: "History"), size: NSSize(width: 520, height: 560),
                minimumSize: NSSize(width: 460, height: 360)
            ) {
                HistoryView(history: history, settings: settings, copy: { _ in })
            }
            controller.show()
            keepAlive.append(controller)
            report(controller.window)
        } else if target == "main" {
            // The main window with sample history, notes and statistics (#118, D-54).
            let controller = sampleMainWindow(settings: settings, defaults: defaults, history: history).controller
            controller.show()
            report(controller.window)
        } else if target == "settings-small" {
            // The longest pane, Rewriting, on a screen 600 points tall (D-50), saved as an image to look at.
            SettingsWindowController.heightLimitForChecks = 600
            let controller = SettingsWindowController(makePane: samplePanes(settings: settings, history: history))
            controller.show(.rewriting, activating: false)
            keepAlive.append(controller)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                guard let window = controller.window, let frame = window.contentView?.superview else { return }
                if let rep = frame.bitmapImageRepForCachingDisplay(in: frame.bounds) {
                    frame.cacheDisplay(in: frame.bounds, to: rep)
                    let url = FileManager.default.temporaryDirectory.appendingPathComponent("murmeli-demo-settings-small.png")
                    try? rep.representation(using: .png, properties: [:])?.write(to: url)
                    print("settings image \(url.path)")
                }
                report(window)
                exit(0)
            }
        } else if target.hasPrefix("settings"),
                  let pane = SettingsWindowController.Pane(rawValue: String(target.dropFirst("settings-".count))) {
            let controller = SettingsWindowController(makePane: samplePanes(settings: settings, history: history))
            controller.show(pane)
            keepAlive.append(controller)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { report(controller.window) }
        } else if target == "menu" {
            showMenu(settings: settings, defaults: defaults, history: history)
        } else if target == "check" {
            // Exits by itself when every check has run (#44).
            DemoCheck.run(settings: settings, defaults: defaults, history: history)
            app.run()
        } else if target == "restore-check" {
            // Exits by itself (#260, D-132).
            DemoCheck.runRestore(settings: settings, history: history)
            app.run()
        } else {
            FileHandle.standardError.write(Data("Unknown demo target \(target)\n".utf8))
            exit(2)
        }
        keepAlive.append(contentsOf: [settings, history] as [AnyObject])
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { exit(0) }
        app.run()
    }

    /// The live text of the overlay demos, in the interface language, so the README's picture is English (#68).
    private static var sampleDictation: String {
        switch Bundle.main.preferredLocalizations.first {
        case "de": return "Können wir das Meeting auf morgen um 15 Uhr verschieben?"
        case "fr": return "Pouvons-nous déplacer la réunion à demain 15 heures ?"
        case "it": return "Possiamo spostare la riunione a domani alle 15?"
        case "es": return "¿Podemos mover la reunión a mañana a las 15:00?"
        default: return "Can we move the meeting to tomorrow at 3 pm?"
        }
    }

    private static func overlayPhase(_ target: String) -> OverlayModel.Phase? {
        switch target {
        case "listening": return .listening
        case "transcribing": return .transcribing
        case "rewriting": return .rewriting
        case "done": return .done
        case "message": return .message(String(localized: "Nothing to write"), symbol: "waveform.slash")
        default: return nil
        }
    }

    private static func showOverlay(_ phase: OverlayModel.Phase) {
        let overlay = OverlayController()
        keepAlive.append(overlay)
        overlay.showListening()
        var step = 0.0
        let timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 45.0, repeats: true) { _ in
            MainActor.assumeIsolated {
                step += 1
                let level = 0.45 + 0.4 * sin(step * 0.35) * sin(step * 0.11)
                overlay.pushLevel(Float(max(0.05, level)))
            }
        }
        keepAlive.append(timer)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            switch phase {
            case .listening:
                overlay.setPreview(sampleDictation)
            case .transcribing:
                overlay.setPreview(sampleDictation)
                overlay.showTranscribing()
            case .rewriting:
                overlay.showTranscribing()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                    overlay.showRewriting(text: sampleDictation)
                }
            case .done:
                overlay.showTranscribing()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { overlay.showDone(hideAfter: 30) }
            case .message(let text, let symbol):
                overlay.showMessage(text, symbol: symbol, duration: 30)
            case .hidden:
                break
            }
            if CommandLine.arguments.contains("--backdrop"), let panel = overlay.panel { showBackdrop(behind: panel) }
            report(overlay.panel)
        }
    }

    /// A plain gradient right behind the overlay, so a capture for the README shows nothing of the desktop (#68).
    private static func showBackdrop(behind panel: NSPanel) {
        let window = NSWindow(contentRect: panel.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.level = NSWindow.Level(rawValue: panel.level.rawValue - 1)
        window.ignoresMouseEvents = true
        window.contentView = NSHostingView(rootView: LinearGradient(
            colors: [Color(red: 0.56, green: 0.62, blue: 0.75), Color(red: 0.79, green: 0.76, blue: 0.85)],
            startPoint: .top, endPoint: .bottom))
        window.orderFront(nil)
        keepAlive.append(window)
    }

    /// A sample dictionary with words, replacements and snippets, one word added from corrections (#77) with its mark, and how
    /// often each entry was used (#109).
    static func sampleDictionary(stats: StatsStore, text: String? = nil,
                                 corrected: String = "Brönnimann") -> (DictionaryStore, CorrectionStore) {
        let dictionaryURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("murmeli-demo-\(UUID().uuidString)").appendingPathComponent("Dictionary.txt")
        try? FileManager.default.createDirectory(at: dictionaryURL.deletingLastPathComponent(),
                                                 withIntermediateDirectories: true)
        let german = "Kubernetes\nZürichsee\nBrönnimann\nmac book -> MacBook\nmy email => name@example.com\nmy signature => Best regards\\nAlex Example\n"
        try? (text ?? german).write(to: dictionaryURL, atomically: true, encoding: .utf8)
        let dictionaryStore = DictionaryStore(fileURL: dictionaryURL)
        let corrections = CorrectionStore.throwaway(dictionaryStore: dictionaryStore, added: [.term(corrected)])
        stats.showDemoUsage(for: dictionaryStore.dictionary)
        keepAlive.append(contentsOf: [dictionaryStore, corrections] as [AnyObject])
        return (dictionaryStore, corrections)
    }

    /// The settings panes with sample data, for `settings-<pane>` and `demo check`.
    static func samplePanes(settings: AppSettings, history: HistoryStore) -> (SettingsWindowController.Pane) -> AnyView {
        let defaults = ThrowawayDefaults.make(prefix: "murmeli.demo")
        let engine = TranscriptionEngine()
        engine.showStateForPreview(.ready)
        let stats = StatsStore(defaults: defaults)
        stats.showForPreview(PreviewRenderer.yearOfStats())
        let usage = LanguageUsageStore(defaults: defaults)
        usage.showForPreview(LanguageUsage(counts: ["de": 41, "en": 12]))
        let (dictionaryStore, corrections) = sampleDictionary(stats: stats)
        let dictionaryURL = dictionaryStore.fileURL
        let permissions = Permissions()
        let hotkeys = HotkeyManager()
        let updater = Updater(preview: true)
        // Sample rules, and a model folder of its own, so nothing real is read or downloaded.
        let rewriteModel = RewriteModel(folder: dictionaryURL.deletingLastPathComponent())
        if settings.appTemplates.isEmpty {
            // Enough apps for the list to scroll, one with a long name, every style (#55).
            settings.appTemplates = [
                AppTemplate(bundleID: "com.apple.mail", appName: "Mail", style: .formal),
                AppTemplate(bundleID: "com.tinyspeck.slackmacgap", appName: "Slack", style: .informal),
                AppTemplate(bundleID: "com.apple.Notes", appName: "Notes", style: .formal),
                AppTemplate(bundleID: "com.apple.MobileSMS", appName: "Messages", style: .short),
                AppTemplate(bundleID: "com.microsoft.teams2", appName: "Microsoft Teams", style: .formal),
                AppTemplate(bundleID: "com.example.long", appName: "A sample app with a very long name for the list",
                            style: .informal),
                AppTemplate(bundleID: "com.apple.iWork.Pages", appName: "Pages", style: .formal),
            ]
        }
        if settings.websiteTemplates.isEmpty {
            settings.websiteTemplates = [
                WebsiteTemplate(host: "mail.google.com", style: .formal),
                WebsiteTemplate(host: "web.whatsapp.com", style: .informal),
            ]
        }
        // Never started: the pane shows its sync section as on a Mac without a chosen folder (#121).
        let sync = SettingsSyncer(settings: settings, dictionaryStore: dictionaryStore,
                                  defaults: ThrowawayDefaults.make(prefix: "murmeli.demo.sync"))
        // As before the speaker model's download, on every Mac; never downloads (#311).
        let speakers = SpeakerSeparator(standIn: {})
        keepAlive.append(contentsOf: [engine, speakers, stats, usage, dictionaryStore, corrections, permissions, hotkeys, updater,
                                      rewriteModel, sync] as [AnyObject])
        return { pane in
            switch pane {
            case .general: AnyView(GeneralPane(settings: settings, permissions: permissions, speakers: speakers, sync: sync))
            case .dictation: AnyView(DictationPane(settings: settings, hotkeys: hotkeys, permissions: permissions,
                                                   words: WordsSection(settings: settings, engine: engine,
                                                                       dictionaryStore: dictionaryStore)))
            case .languages: AnyView(LanguagesPane(settings: settings, engine: engine, languageUsage: usage))
            case .rewriting: AnyView(RewritingPane(settings: settings, model: rewriteModel, unloadModel: {}))
            case .about: AnyView(AboutPane(updater: updater, showTutorial: {}))
            }
        }
    }

    /// Opens the real menu bar menu with sample statistics, prints how wide the statistics are next to the
    /// menu, and saves a picture of the menu's layout (without the glass, which only the screen draws).
    private static func showMenu(settings: AppSettings, defaults: UserDefaults, history: HistoryStore) {
        let engine = TranscriptionEngine()
        engine.showStateForPreview(.ready)
        let stats = StatsStore(defaults: defaults)
        var sample = DictationStats()
        for index in 0..<52 {
            sample.record(text: Array(repeating: "Wort", count: index < 34 ? 29 : 28).joined(separator: " "),
                          speakingSeconds: 12, at: Date().addingTimeInterval(-Double(index) * 600))
        }
        stats.showForPreview(sample)
        let dictionaryURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("murmeli-demo-\(UUID().uuidString)").appendingPathComponent("Dictionary.txt")
        let dictionaryStore = DictionaryStore(fileURL: dictionaryURL)
        let hotkeys = HotkeyManager()
        let dictation = DictationController(
            settings: settings, engine: engine, dictionaryStore: dictionaryStore, permissions: Permissions(),
            hotkeys: hotkeys, overlay: OverlayController(), stats: stats, history: history,
            languageUsage: LanguageUsageStore(defaults: defaults))
        let controller = StatusItemController(
            settings: settings, engine: engine, dictation: dictation, dictionaryStore: dictionaryStore,
            stats: stats, history: history, updater: Updater(preview: true), openSettings: {}, openHistory: {})
        keepAlive.append(contentsOf: [engine, stats, dictionaryStore, hotkeys, dictation, controller] as [AnyObject])

        let menu = NSMenu()
        controller.menuNeedsUpdate(menu)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            // The menu's tracking loop does not run the main queue, only run loop timers.
            onMenuRunLoop(after: 0.6) {
                guard let view = menu.items.first?.view, let window = view.window,
                      let content = window.contentView else {
                    print("menu has no stats view")
                    fflush(stdout)
                    return
                }
                print("stats view \(Int(view.frame.minX)),\(Int(view.frame.width))x\(Int(view.frame.height)) in menu \(Int(window.frame.width))")
                if let rep = content.bitmapImageRepForCachingDisplay(in: content.bounds) {
                    content.cacheDisplay(in: content.bounds, to: rep)
                    let url = FileManager.default.temporaryDirectory.appendingPathComponent("murmeli-demo-menu.png")
                    try? rep.representation(using: .png, properties: [:])?.write(to: url)
                    print("menu image \(url.path)")
                }
                report(window)
            }
            onMenuRunLoop(after: 2.5) { exit(0) }
            menu.popUp(positioning: nil, at: NSPoint(x: 400, y: 900), in: nil)
        }
    }

    static func onMenuRunLoop(after seconds: TimeInterval, _ action: @escaping @MainActor () -> Void) {
        let timer = Timer(timeInterval: seconds, repeats: false) { _ in MainActor.assumeIsolated { action() } }
        RunLoop.main.add(timer, forMode: .common)
        RunLoop.main.add(timer, forMode: .eventTracking)
    }

    /// Prints the window number and its frame in screen points from the top left, for screencapture.
    private static func report(_ window: NSWindow?) {
        guard let window, let screen = window.screen ?? NSScreen.main else { return }
        let frame = window.frame
        let top = screen.frame.maxY - frame.maxY
        print("window \(window.windowNumber) rect \(Int(frame.minX)),\(Int(top)),\(Int(frame.width)),\(Int(frame.height))")
        fflush(stdout)
    }

    /// The main window (#118, D-54) with sample statistics and a notes folder of sample notes, kept alive.
    struct SampleMain {
        let controller: HostingWindowController<MainWindowView>
        let model: MainWindowModel
        let notes: NotesList
        let noteStore: NoteStore
        let folder: URL
        /// The demo's own Trash, where Delete moves notes.
        let trash: URL
        let dictionaryStore: DictionaryStore
        let settingsPages: SettingsWindowController
        /// The Meetings page's button, with a stand-in for the meeting controller (#240).
        let meetingAction: MeetingAction
    }

    /// The shortcut rows alone, for `checkShortcutFields`.
    static func shortcutsWindow(settings: AppSettings, hotkeys: HotkeyManager? = nil) -> NSWindow {
        // A fixed state, as in the check's other windows (#44), not this Mac's.
        let hotkeys = hotkeys ?? HotkeyManager(), permissions = Permissions(preview: .authorized, accessibility: true)
        let rows = VStack { ForEach(HotkeyManager.Role.allCases, id: \.self) { ShortcutRow(role: $0, settings: settings, hotkeys: hotkeys, permissions: permissions) } }
            .padding().frame(width: 560).murmeliLook()
        let hosting = NSHostingView(rootView: rows)
        let window = StagedWindow(contentRect: NSRect(origin: .zero, size: hosting.fittingSize), styleMask: [.borderless],
                                  backing: .buffered, defer: false)
        window.contentView = hosting
        window.isReleasedWhenClosed = false
        keepAlive.append(contentsOf: [hotkeys, permissions, window] as [AnyObject])
        window.orderFrontRegardless()
        return window
    }

    static func sampleMainWindow(settings: AppSettings, defaults: UserDefaults, history: HistoryStore,
                                 section: MainSection? = nil, open: @escaping (URL) -> Void = { _ in },
                                 reveal: @escaping (URL) -> Void = { _ in }, notesFolder: URL? = nil,
                                 writeNotes: ((URL) -> Void)? = nil, dictionary: String? = nil,
                                 corrected: String = "Brönnimann") -> SampleMain {
        let stats = StatsStore(defaults: defaults)
        stats.showForPreview(PreviewRenderer.yearOfStats())
        let folder = notesFolder ?? FileManager.default.temporaryDirectory
            .appendingPathComponent("murmeli-demo-notes-\(UUID().uuidString)", isDirectory: true)
        if let writeNotes { writeNotes(folder) } else { writeSampleNotes(to: folder) }
        settings.notesFolder = folder.path
        if settings.note == nil { settings.note = .defaultNote }
        let noteStore = NoteStore(settings: settings)
        // The demo's notes are throwaway files: Delete moves them into a Trash folder of their own.
        let trash = FileManager.default.temporaryDirectory
            .appendingPathComponent("murmeli-demo-trash-\(UUID().uuidString)", isDirectory: true)
        let notes = NotesList(settings: settings, noteStore: noteStore, open: open, reveal: reveal,
                              trash: { url in
            try FileManager.default.createDirectory(at: trash, withIntermediateDirectories: true)
            let place = trash.appendingPathComponent(url.lastPathComponent)
            try FileManager.default.moveItem(at: url, to: place)
            return place
        })
        let model = MainWindowModel(defaults: defaults)
        if let section { model.section = section }
        let meetingAction = MeetingAction()
        let (dictionaryStore, corrections) = sampleDictionary(stats: stats, text: dictionary, corrected: corrected)
        let pages = SettingsWindowController(makePane: samplePanes(settings: settings, history: history))
        let controller = HostingWindowController(
            title: AppInfo.name, size: MainWindowView.size, minimumSize: MainWindowView.minimumSize,
            followsActiveSpace: true, fullSizeContent: true
        ) {
            MainWindowView(model: model, history: history, settings: settings, stats: stats, notes: notes,
                           meetingAction: meetingAction,
                           dictionaryStore: dictionaryStore, corrections: corrections,
                           copy: { _ in }, settingsPages: pages)
        }
        // The settings pages in this window, as in the app (#181).
        pages.present = { pane, activating in
            if let next = MainWindowView.sectionChange(from: model.section, to: MainSection(pane),
                                                       mayLeave: { notes.detail.mayLeave() }) {
                model.section = next
            }
            controller.show(activating: activating)
        }
        pages.hostWindow = { controller.window }
        pages.hostPane = { model.section?.pane }
        controller.shownPage = { pages.shownPage }
        // The title bar as in the app (#197, D-101).
        let chrome = MainWindowChrome.follow(model, in: controller)
        keepAlive.append(contentsOf: [stats, noteStore, notes, model, controller, pages, chrome, meetingAction] as [AnyObject])
        return SampleMain(controller: controller, model: model, notes: notes, noteStore: noteStore, folder: folder,
                          trash: trash, dictionaryStore: dictionaryStore, settingsPages: pages, meetingAction: meetingAction)
    }

    /// A few notes as the note shortcut names them, in German like the other samples.
    nonisolated static let sampleNoteNames = [
        "2026-12-09 18.40 Garage anrufen wegen Winterreifen.md",
        "2026-12-08 07.55 Ideen fürs Teamessen.md",
        "2026-12-05 12.10 Einkauf für Samstag.md",
        "2026-11-28 21.03 Buchempfehlung von Anna.md",
    ]

    /// A note with Markdown, for the formatted view's previews (#147).
    nonisolated static let sampleNoteMarkdown = """
    # Ideen fürs Teamessen

    Wir treffen uns am **Freitag** um 19 Uhr. Reservation bei *Anna* nachfragen.

    - Fondue oder Raclette
    - Vegetarische Variante
      1. Käse ohne Lab
      2. Brot vom Bäcker

    > Bitte bis Mittwoch zusagen.

    Mehr auf [der Website](https://example.com).
    """

    static func writeSampleNotes(to folder: URL, names: [String] = sampleNoteNames, meetings: Bool = true) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // Each note starts with its title, as voice notes do (#199), then a line of text for the list's preview.
        for name in names {
            let title = VoiceNote.parse(fileName: name)?.title ?? "Notiz"
            try? Data("\(title)\n\nEin paar Zeilen zu \(title).\n".utf8).write(to: folder.appendingPathComponent(name))
        }
        // Two recorded meetings, as a meeting writes them, for the Meetings page (#240).
        guard meetings else { return }
        for (name, text) in zip(sampleMeetingNames, sampleMeetingTexts) {
            try? Data(text.utf8).write(to: folder.appendingPathComponent(name))
        }
    }

    /// Two meetings, newest first, in German like the other samples.
    nonisolated static let sampleMeetingNames = [
        "2026-12-10 09.00 Besprechung FaceTime.md",
        "2026-12-03 14.30 Besprechung.md",
    ]

    /// The first as meetings are written since #272 (D-138), the second as meetings recorded before were.
    nonisolated static let sampleMeetingTexts = [
        """
        Besprechung in FaceTime, 10. Dezember 2026 um 09:00

        Ich (0:00): Guten Morgen. Wollen wir mit dem Budget anfangen?

        Andere (0:06): Ja, gern. Die Zahlen vom dritten Quartal sind da.

        Ich (0:15): Gut, dann gehen wir sie bis Freitag durch.

        """,
        """
        # Besprechung, 3. Dezember 2026 um 14:30

        **Ich** (0:00): Kurz zum Umzug: Die Kisten kommen am Montag.

        **Anna** (0:09): Ich kann ab acht Uhr helfen.

        """,
    ]

    /// `count` sample dictations, one every 20 minutes back from now, for the long-list checks (#135).
    static func longHistory(count: Int) -> DictationHistory {
        let now = Date()
        let texts = sampleHistory().entries
        return DictationHistory(entries: (0..<count).map { index in
            let sample = texts[index % texts.count]
            return .init(date: now.addingTimeInterval(-Double(index) * 20 * 60),
                         text: "\(index + 1). \(sample.text)", appName: sample.appName,
                         appBundleID: sample.appBundleID)
        })
    }

    static func sampleHistory() -> DictationHistory {
        let now = Date()
        return DictationHistory(entries: [
            .init(date: now.addingTimeInterval(-4 * 60),
                  text: "Danke für die Unterlagen. Ich schaue sie mir bis Freitag an und melde mich dann.",
                  appName: "Mail", appBundleID: "com.apple.mail"),
            .init(date: now.addingTimeInterval(-52 * 60), text: "Brot, Milch, Äpfel und Kaffee", appName: "Notes",
                  appBundleID: "com.apple.Notes"),
            .init(date: now.addingTimeInterval(-3 * 3600),
                  text: "Können wir das Meeting auf 15 Uhr verschieben? Vorher habe ich noch einen Termin.",
                  appName: "Slack", appBundleID: "com.tinyspeck.slackmacgap"),
            .init(date: now.addingTimeInterval(-26 * 3600),
                  text: "Bitte die neue Version vor dem Release noch einmal auf allen Geräten testen.", appName: nil),
            // A long dictation that wraps over several lines, also at the window's smallest width (#181).
            .init(date: now.addingTimeInterval(-27 * 3600),
                  text: "Kurz zum Stand: Die Offerte für die neuen Fenster ist gestern gekommen, sie liegt etwas über dem Budget, "
                      + "dafür sind Montage und Entsorgung inbegriffen. Ich schlage vor, dass wir sie nächste Woche zusammen "
                      + "anschauen und dann entscheiden.",
                  appName: "Mail", appBundleID: "com.apple.mail"),
        ])
    }
}
#endif
