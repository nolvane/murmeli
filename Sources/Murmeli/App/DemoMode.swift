import AppKit
import MurmeliKit
import SwiftUI

/// `Murmeli demo <listening|transcribing|done|message|settings-<pane>|history|menu> [seconds]`
///
/// Shows one overlay state or window on screen with sample data for a few seconds, for checking the
/// design with real Liquid Glass (which offscreen previews cannot draw). Prints the window number for
/// `screencapture -l`. Uses throwaway settings, never yours.
@MainActor
enum DemoMode {
    private static var keepAlive: [AnyObject] = []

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
        } else if target.hasPrefix("settings"),
                  let pane = SettingsWindowController.Pane(rawValue: String(target.dropFirst("settings-".count))) {
            let engine = TranscriptionEngine()
            engine.showStateForPreview(.ready)
            let stats = StatsStore(defaults: defaults)
            let usage = LanguageUsageStore(defaults: defaults)
            usage.showForPreview(LanguageUsage(counts: ["de": 41, "en": 12]))
            let dictionaryURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("murmeli-demo-\(UUID().uuidString)").appendingPathComponent("Dictionary.txt")
            try? FileManager.default.createDirectory(at: dictionaryURL.deletingLastPathComponent(),
                                                     withIntermediateDirectories: true)
            try? "Kubernetes\nZürichsee\nchat gpt -> ChatGPT\n".write(to: dictionaryURL, atomically: true, encoding: .utf8)
            let dictionaryStore = DictionaryStore(fileURL: dictionaryURL)
            let permissions = Permissions()
            let hotkeys = HotkeyManager()
            let controller = SettingsWindowController(defaults: defaults) { pane in
                switch pane {
                case .general: AnyView(GeneralPane(settings: settings, permissions: permissions))
                case .dictation: AnyView(DictationPane(settings: settings, hotkeys: hotkeys, stats: stats))
                case .languages: AnyView(LanguagesPane(settings: settings, engine: engine, languageUsage: usage))
                case .dictionary: AnyView(DictionaryPane(engine: engine, dictionaryStore: dictionaryStore))
                case .history: AnyView(HistoryPane(settings: settings, history: history, openHistory: {}))
                case .about: AnyView(AboutPane())
                }
            }
            controller.show(pane)
            keepAlive.append(contentsOf: [controller, engine, stats, usage, dictionaryStore, permissions, hotkeys] as [AnyObject])
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { report(controller.window) }
        } else if target == "menu" {
            showMenu(settings: settings, defaults: defaults, history: history)
        } else {
            FileHandle.standardError.write(Data("Unknown demo target \(target)\n".utf8))
            exit(2)
        }
        keepAlive.append(contentsOf: [settings, history] as [AnyObject])
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { exit(0) }
        app.run()
    }

    private static func overlayPhase(_ target: String) -> OverlayModel.Phase? {
        switch target {
        case "listening": return .listening
        case "transcribing": return .transcribing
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
                overlay.setPreview("Können wir das Meeting auf morgen um 15 Uhr verschieben?")
            case .transcribing:
                overlay.setPreview("Können wir das Meeting auf morgen um 15 Uhr verschieben?")
                overlay.showTranscribing()
            case .done:
                overlay.showTranscribing()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { overlay.showDone(hideAfter: 30) }
            case .message(let text, let symbol):
                overlay.showMessage(text, symbol: symbol, duration: 30)
            case .hidden:
                break
            }
            report(overlay.panel)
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
            stats: stats, history: history, openSettings: {}, openHistory: {})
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

    private static func onMenuRunLoop(after seconds: TimeInterval, _ action: @escaping @MainActor () -> Void) {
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

    private static func sampleHistory() -> DictationHistory {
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
