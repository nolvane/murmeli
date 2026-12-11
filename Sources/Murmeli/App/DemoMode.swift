import AppKit
import MurmeliKit
import SwiftUI

/// `Murmeli demo <listening|transcribing|done|message|settings-<pane>|settings-switch|history|main|menu|check> [seconds]`,
/// `Murmeli demo file <audio file> [seconds]`
///
/// Shows one overlay state or window on screen with sample data for a few seconds, for checking the
/// design with real Liquid Glass (which offscreen previews cannot draw). Prints the window number for
/// `screencapture -l`. `check` runs the UI checks instead (`DemoCheck`, #44). Uses throwaway settings,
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
                HistoryView(history: history, settings: settings, copy: { _ in }, openSettings: {})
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
            // The Dictionary pane on a screen 600 points tall (D-50), saved as an image to look at.
            SettingsWindowController.heightLimitForChecks = 600
            let controller = SettingsWindowController(defaults: defaults, makePane: samplePanes(settings: settings, history: history))
            controller.show(.dictionary, activating: false)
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
            let controller = SettingsWindowController(defaults: defaults, makePane: samplePanes(settings: settings, history: history))
            controller.show(pane)
            keepAlive.append(controller)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { report(controller.window) }
        } else if target == "settings-switch" {
            let controller = SettingsWindowController(defaults: defaults, makePane: samplePanes(settings: settings, history: history))
            keepAlive.append(controller)
            measureSwitching(window: { controller.window }, show: { controller.show($0, activating: false) },
                             restLimit: DemoCheck.restLimit)
        } else if target == "menu" {
            showMenu(settings: settings, defaults: defaults, history: history)
        } else if target == "check" {
            // Exits by itself when every check has run (#44).
            DemoCheck.run(settings: settings, defaults: defaults, history: history)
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
        case "rewriting": return .rewriting(RewriteStyle.formal.title)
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
                    overlay.showRewriting(style: .formal, text: sampleDictation)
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

    /// The settings panes with sample data, for `settings-<pane>` and `settings-switch`.
    static func samplePanes(settings: AppSettings, history: HistoryStore) -> (SettingsWindowController.Pane) -> AnyView {
        let defaults = ThrowawayDefaults.make(prefix: "murmeli.demo")
        let engine = TranscriptionEngine()
        engine.showStateForPreview(.ready)
        let stats = StatsStore(defaults: defaults)
        stats.showForPreview(PreviewRenderer.yearOfStats())
        let usage = LanguageUsageStore(defaults: defaults)
        usage.showForPreview(LanguageUsage(counts: ["de": 41, "en": 12]))
        let dictionaryURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("murmeli-demo-\(UUID().uuidString)").appendingPathComponent("Dictionary.txt")
        try? FileManager.default.createDirectory(at: dictionaryURL.deletingLastPathComponent(),
                                                 withIntermediateDirectories: true)
        try? "Kubernetes\nZürichsee\nBrönnimann\nmac book -> MacBook\nmy email => name@example.com\nmy signature => Best regards\\nAlex Example\n".write(to: dictionaryURL, atomically: true, encoding: .utf8)
        let dictionaryStore = DictionaryStore(fileURL: dictionaryURL)
        // One word added from corrections (#77), with its mark and its remove button.
        let corrections = CorrectionStore.throwaway(dictionaryStore: dictionaryStore, added: [.term("Brönnimann")])
        // How often each entry was used (#109).
        stats.showDemoUsage(for: dictionaryStore.dictionary)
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
        keepAlive.append(contentsOf: [engine, stats, usage, dictionaryStore, corrections, permissions, hotkeys, updater,
                                      rewriteModel] as [AnyObject])
        return { pane in
            switch pane {
            case .general: AnyView(GeneralPane(settings: settings, permissions: permissions))
            case .dictation: AnyView(DictationPane(settings: settings, hotkeys: hotkeys))
            case .languages: AnyView(LanguagesPane(settings: settings, engine: engine, languageUsage: usage))
            case .dictionary: AnyView(DictionaryPane(settings: settings, engine: engine, dictionaryStore: dictionaryStore,
                                                     corrections: corrections, stats: stats))
            case .rewriting: AnyView(RewritingPane(settings: settings, model: rewriteModel, unloadModel: {}))
            case .history: AnyView(HistoryPane(settings: settings, history: history, openHistory: {}))
            case .about: AnyView(AboutPane(updater: updater, showTutorial: {}))
            }
        }
    }

    /// One switch between settings panes, as measured by `measureSwitching`.
    struct SwitchResult {
        let pane: SettingsWindowController.Pane
        /// Names the switch in a failure line; the second click says so.
        let label: String
        /// Milliseconds since the switch started and heights, printed when it fails (#54).
        let path: String
        let heightBefore: Double
        let heightAfter: Double
        let resizes: Int
        let reversals: Int
        let settledMs: Double
        /// How long showing the pane held the main thread before the window could move (#59).
        let blockedMs: Double
        let topMoved: Double
        let gaps: [Double]
    }

    /// The switches `measureSwitching` makes: once with a second click right after the first.
    static let switchSteps: [(at: Double, pane: SettingsWindowController.Pane, secondClick: Bool)] = [
        (0.8, .dictation, false), (1.6, .languages, false), (2.4, .about, false), (3.2, .general, false),
        (4.0, .history, false), (4.08, .languages, true), (5.0, .dictionary, false), (5.8, .general, false),
    ]

    /// How far the visible scroll views sit below the top of the window's content, in points.
    static func visibleScrollViewGaps(in window: NSWindow) -> [Double] {
        guard let content = window.contentView else { return [] }
        let contentTop = content.convert(content.bounds, to: nil).maxY
        var gaps: [Double] = []
        func visit(_ view: NSView, alpha: CGFloat) {
            let alpha = alpha * view.alphaValue
            guard !view.isHidden, alpha > 0.05 else { return }
            // The pane's own scroll view (D-50) holds the pane; the gap is the one of the scroll views inside it.
            if let scroll = view as? NSScrollView, !(scroll is PaneScrollView) {
                gaps.append(Double(contentTop - scroll.convert(scroll.bounds, to: nil).maxY))
                return
            }
            view.subviews.forEach { visit($0, alpha: alpha) }
        }
        visit(content, alpha: 1)
        return gaps
    }

    /// Opens the settings, switches through the panes and samples the window 120 times a second, then
    /// prints per switch how often the window changed size, when it settled, whether its top edge moved,
    /// and how far the visible content sat from the top of the window.
    private static func measureSwitching(window: @escaping () -> NSWindow?,
                                         show: @escaping (SettingsWindowController.Pane) -> Void,
                                         restLimit: Double) {
        measureSwitching(window: window, show: show, restLimit: restLimit) { results in
            for result in results {
                let gapText = result.gaps.isEmpty ? "no scroll view"
                    : String(format: "%.0f...%.0f", result.gaps.min()!, result.gaps.max()!)
                print(result.label.padding(toLength: max(11, result.label.count + 1), withPad: " ", startingAt: 0) + String(
                    format: "height %4.0f -> %4.0f, %d resize(s), %d reversal(s), settled after %3.0f ms, blocked %3.0f ms, top moved %.0f, content gap %@",
                    result.heightBefore, result.heightAfter, result.resizes, result.reversals, result.settledMs, result.blockedMs,
                    result.topMoved, gapText as NSString))
            }
            fflush(stdout)
            exit(0)
        }
    }

    /// The measurement behind `settings-switch` and `demo check`: the numbers per switch.
    static func measureSwitching(window: @escaping () -> NSWindow?,
                                 show: @escaping (SettingsWindowController.Pane) -> Void,
                                 restLimit: Double = 0.04,
                                 done: @escaping @MainActor ([SwitchResult]) -> Void) {
        let steps = switchSteps
        show(.general)
        final class Sample { let time: Double; let height: Double; let top: Double; let gaps: [Double]
            init(_ time: Double, _ height: Double, _ top: Double, _ gaps: [Double]) {
                self.time = time; self.height = height; self.top = top; self.gaps = gaps } }
        // Only touched on the main thread, by the sampling timer, the switches and the report.
        final class Recorder: @unchecked Sendable {
            var samples: [Sample] = []
            /// When each switch really ran: a run loop timer can fire late on a busy main thread (#54).
            var started: [Int: Double] = [:]
            /// When `show` returned: the main thread was busy in between (#59).
            var returned: [Int: Double] = [:]
        }
        let recorder = Recorder()
        let start = CACurrentMediaTime()

        let sampler = Timer(timeInterval: 1.0 / 120, repeats: true) { _ in
            MainActor.assumeIsolated {
                guard let window = window() else { return }
                recorder.samples.append(Sample(CACurrentMediaTime() - start, Double(window.frame.height),
                                               Double(window.frame.maxY), visibleScrollViewGaps(in: window)))
            }
        }
        RunLoop.main.add(sampler, forMode: .common)
        keepAlive.append(sampler)
        for (index, step) in steps.enumerated() {
            onMenuRunLoop(after: step.at) {
                recorder.started[index] = CACurrentMediaTime() - start
                show(step.pane)
                recorder.returned[index] = CACurrentMediaTime() - start
            }
        }
        onMenuRunLoop(after: 6.8) {
            sampler.invalidate()
            let samples = recorder.samples
            guard let firstTop = samples.first(where: { $0.time >= 0.5 })?.top else {
                done([])
                return
            }
            // A sleeping display gives no frames, so the animation then runs on its fallback timer.
            print(CGDisplayIsAsleep(CGMainDisplayID()) != 0 ? "display asleep: timer-paced" : "display awake: display-paced")
            let heights = samples.map { UICheck.HeightSample(time: $0.time, height: $0.height) }
            var results: [SwitchResult] = []
            for (index, step) in steps.enumerated() {
                // Each switch from the moment it ran until the next one ran, so the movement of a switch a
                // second click took over is not counted against the next one.
                guard let began = recorder.started[index] else { continue }
                let end = recorder.started[index + 1] ?? 6.8
                guard let movement = UICheck.movement(of: heights, from: began, until: end, restLimit: restLimit)
                else { continue }
                let window = samples.filter { $0.time >= began && $0.time < end }
                let label = step.secondClick ? "\(step.pane.rawValue) after \(steps[index - 1].pane.rawValue) (second click)"
                    : step.pane.rawValue
                results.append(SwitchResult(
                    pane: step.pane, label: label,
                    path: UICheck.heightPath(heights.filter { $0.time >= began && $0.time < end }, from: began),
                    heightBefore: movement.heightBefore, heightAfter: movement.heightAfter,
                    resizes: movement.resizes, reversals: movement.reversals, settledMs: movement.settledMs,
                    blockedMs: ((recorder.returned[index] ?? began) - began) * 1000,
                    topMoved: window.map { abs($0.top - firstTop) }.max() ?? 0, gaps: window.flatMap(\.gaps)))
            }
            done(results)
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
        // Toolbar items that don't fit go into an overflow menu; long pane names in some languages could.
        if let toolbar = window.toolbar {
            let panes = toolbar.items.filter { $0.itemIdentifier != .flexibleSpace }
            let visible = (toolbar.visibleItems ?? []).filter { $0.itemIdentifier != .flexibleSpace }
            print("toolbar shows \(visible.count) of \(panes.count) panes")
        }
        fflush(stdout)
    }

    /// The main window (#118, D-54) with sample statistics and a notes folder of sample notes, kept alive.
    struct SampleMain {
        let controller: HostingWindowController<MainWindowView>
        let model: MainWindowModel
        let notes: NotesList
        let noteStore: NoteStore
        let folder: URL
    }

    static func sampleMainWindow(settings: AppSettings, defaults: UserDefaults, history: HistoryStore,
                                 section: MainSection? = nil, open: @escaping (URL) -> Void = { _ in },
                                 reveal: @escaping (URL) -> Void = { _ in }) -> SampleMain {
        let stats = StatsStore(defaults: defaults)
        stats.showForPreview(PreviewRenderer.yearOfStats())
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("murmeli-demo-notes-\(UUID().uuidString)", isDirectory: true)
        writeSampleNotes(to: folder)
        settings.notesFolder = folder.path
        if settings.note == nil { settings.note = .defaultNote }
        let noteStore = NoteStore(settings: settings)
        let notes = NotesList(settings: settings, noteStore: noteStore, open: open, reveal: reveal)
        let model = MainWindowModel(defaults: defaults)
        if let section { model.section = section }
        let controller = HostingWindowController(
            title: AppInfo.name, size: MainWindowView.size, minimumSize: MainWindowView.minimumSize,
            followsActiveSpace: true, fullSizeContent: true
        ) {
            MainWindowView(model: model, history: history, settings: settings, stats: stats, notes: notes,
                           copy: { _ in }, openSettings: { _ in })
        }
        keepAlive.append(contentsOf: [stats, noteStore, notes, model, controller] as [AnyObject])
        return SampleMain(controller: controller, model: model, notes: notes, noteStore: noteStore, folder: folder)
    }

    /// A few notes as the note shortcut names them, in German like the other samples.
    nonisolated static let sampleNoteNames = [
        "2026-12-09 18.40 Garage anrufen wegen Winterreifen.md",
        "2026-12-08 07.55 Ideen fürs Teamessen.md",
        "2026-12-05 12.10 Einkauf für Samstag.md",
        "2026-11-28 21.03 Buchempfehlung von Anna.md",
    ]

    static func writeSampleNotes(to folder: URL, names: [String] = sampleNoteNames) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for name in names {
            try? Data("Notiz\n".utf8).write(to: folder.appendingPathComponent(name))
        }
    }

    /// `count` sample dictations, one every 20 minutes back from now, for the long-list checks (#135).
    static func longHistory(count: Int) -> DictationHistory {
        let now = Date()
        let texts = sampleHistory().entries
        return DictationHistory(entries: (0..<count).map { index in
            let sample = texts[index % texts.count]
            return .init(date: now.addingTimeInterval(-Double(index) * 20 * 60),
                         text: "\(index + 1). \(sample.text)", appName: sample.appName)
        })
    }

    static func sampleHistory() -> DictationHistory {
        let now = Date()
        return DictationHistory(entries: [
            .init(date: now.addingTimeInterval(-4 * 60),
                  text: "Danke für die Unterlagen. Ich schaue sie mir bis Freitag an und melde mich dann.",
                  appName: "Mail"),
            .init(date: now.addingTimeInterval(-52 * 60), text: "Brot, Milch, Äpfel und Kaffee", appName: "Notes"),
            .init(date: now.addingTimeInterval(-3 * 3600),
                  text: "Können wir das Meeting auf 15 Uhr verschieben? Vorher habe ich noch einen Termin.",
                  appName: "Slack"),
            .init(date: now.addingTimeInterval(-26 * 3600),
                  text: "Bitte die neue Version vor dem Release noch einmal auf allen Geräten testen.", appName: nil),
        ])
    }
}
