#if MURMELI_TOOLS
import AppKit
import Combine
import MurmeliKit
import SwiftUI

/// Everyday mistakes caught early (#290, D-152): the question before a shorter "Keep dictations", shortcuts other apps need, a
/// dictionary word that is also an ordinary one, the chart's scale and days, and the menu bar icon's name for VoiceOver.
extension DemoCheck {
    static func checkHints() async {
        await checkShorterHistory()
        await checkNeededShortcuts()
        await checkOrdinaryWords()
        checkChartAxes()
        await checkIconName()
    }

    /// AC1 to AC5.
    private static func checkShorterHistory() async {
        func fail(_ message: String) { DemoCheck.fail("history", "keep dictations", message) }
        let settings = AppSettings(defaults: ThrowawayDefaults.make(prefix: "murmeli.check.keep"))
        settings.historyRetention = .week
        let store = HistoryStore(retention: .week, directory: nil)
        store.showForPreview(DictationHistory(entries: [0, 2, 30, 50, 90].map {
            .init(date: Date().addingTimeInterval(-Double($0) * 3_600), text: "Diktat vor \($0) Stunden", appName: nil)
        }))
        // As the app's delegate does it.
        let link = settings.$historyRetention.sink { store.retention = $0 }
        defer { link.cancel() }
        let controller = HostingWindowController(title: String(localized: "History"), size: NSSize(width: 620, height: 480),
                                                 minimumSize: NSSize(width: 460, height: 360)) {
            HistoryView(history: store, settings: settings, copy: { _ in })
        }
        DemoMode.keepAlive.append(contentsOf: [store, controller] as [AnyObject])
        UIProbe.reset()
        controller.show(activating: false)
        await pause(0.5)
        defer {
            controller.window?.close()
            HistoryViewHooks.keep = nil
            HistoryViewHooks.answer = nil
        }
        guard let keep = HistoryViewHooks.keep, let answer = HistoryViewHooks.answer else { return fail("no choice to make") }
        func state() -> String { "\(settings.historyRetention.rawValue), \(store.history.entries.count) dictations" }
        func ask(_ retention: HistoryRetention, _ count: Int, then delete: Bool, expected: String) async {
            UIProbe.clearSeen()
            let before = state()
            keep(retention)
            await pause(0.5)
            if UIProbe.seen["history.asked"] != ["\(count)"] { fail("\(retention.rawValue) asked about \(UIProbe.seen["history.asked"] ?? []), expected \(count)") }
            if state() != before { fail("\(retention.rawValue) changed something before the answer: \(state())") }
            if UIProbe.values["history.question"] != String(localized: "Delete \(count) dictations?") {
                fail("\(retention.rawValue) asks \(UIProbe.values["history.question"] ?? "nothing")")
            }
            answer(delete)
            await pause(0.2)
            if state() != expected { fail("\(retention.rawValue), \(delete ? "Delete" : "Cancel"): \(state()), expected \(expected)") }
        }
        await ask(.day, 3, then: false, expected: "week, 5 dictations")
        await ask(.day, 3, then: true, expected: "day, 2 dictations")
        // Nothing to delete: set at once.
        for (retention, count) in [(HistoryRetention.month, 2), (.forever, 2), (.week, 2)] {
            UIProbe.clearSeen()
            keep(retention)
            await pause(0.2)
            if UIProbe.count("history.asked") != 0 || state() != "\(retention.rawValue), \(count) dictations" { fail("\(retention.rawValue) without a loss: \(state())") }
        }
        await ask(.off, 2, then: true, expected: "off, 0 dictations")
        UIProbe.clearSeen()
        keep(.week)
        keep(.off)
        await pause(0.2)
        if UIProbe.count("history.asked") != 0 || settings.historyRetention != .off { fail("an empty history asks") }
        // One is said in the singular.
        if String(localized: "Delete \(1) dictations?") == String(localized: "Delete \(2) dictations?").replacingOccurrences(of: "2", with: "1") {
            fail("one dictation is named in the plural")
        }
    }

    /// AC6, AC7, AC9 and AC10.
    private static func checkNeededShortcuts() async {
        func fail(_ message: String) { DemoCheck.fail("settings", "needed shortcuts", message) }
        let settings = AppSettings(defaults: ThrowawayDefaults.make(prefix: "murmeli.check.needed"))
        let commandV = Shortcut.combo(keyCode: KeyNames.keyCode(for: "v", fallback: 9), modifiers: .command)
        // One set by an earlier version stays until it is changed.
        settings.pasteLast = commandV
        let hotkeys = HotkeyManager(registers: false)
        let window = DemoMode.shortcutsWindow(settings: settings, hotkeys: hotkeys)
        defer {
            window.close()
            ShortcutHooks.useStandard = [:]
            ShortcutHooks.change = [:]
            ShortcutHooks.stop = [:]
            ShortcutHooks.press = [:]
        }
        await pause(0.5)
        if settings.pasteLast != commandV { fail("a shortcut set before was taken away") }
        func press(_ title: String, _ key: UInt16, _ flags: NSEvent.ModifierFlags) -> Bool {
            guard let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: window.windowNumber,
                                               context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: key) else { return false }
            return ShortcutHooks.press[title]?(event) ?? false
        }
        func key(_ letter: String, _ fallback: UInt16) -> UInt16 { KeyNames.keyCode(for: letter, fallback: fallback) }
        let needed: [(UInt16, NSEvent.ModifierFlags)] = [
            (key("v", 9), .command), (key("c", 8), .command), (key("w", 13), .command), (key("q", 12), .command), (key("a", 0), .shift),
            (key("z", 6), [.shift, .command]),
        ]
        for role in HotkeyManager.Role.allCases {
            let before = settings[keyPath: role.setting]
            ShortcutHooks.change[role.title]?()
            await pause(0.2)
            if UIProbe.values["shortcut.line.\(role)"] != "asks" { fail("\(role.title) doesn't ask for keys") }
            for (code, flags) in needed {
                // The field takes the key, so it neither closes the window nor quits Murmeli.
                if !press(role.title, code, flags) { fail("\(role.title) let key \(code) through") }
                await pause(0.1)
                if settings[keyPath: role.setting] != before || hotkeys.recording != role { fail("\(role.title) took key \(code) or stopped waiting") }
            }
            if UIProbe.values["shortcut.line.\(role)"] != "refused" { fail("\(role.title) doesn't say why") }
            ShortcutHooks.stop[role.title]?()
            await pause(0.1)
        }
        // Another one is still taken.
        ShortcutHooks.change[HotkeyManager.Role.pasteLast.title]?()
        await pause(0.2)
        _ = press(HotkeyManager.Role.pasteLast.title, 96, .command)
        await pause(0.2)
        if settings.pasteLast != .combo(keyCode: 96, modifiers: .command) || hotkeys.recording != nil { fail("⌘F5 was not taken") }
    }

    /// AC11 to AC13, with macOS's own spell checker.
    private static func checkOrdinaryWords() async {
        func fail(_ message: String) { DemoCheck.fail("dictionary", "ordinary words", message) }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("murmeli-check-ordinary-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let defaults = ThrowawayDefaults.make(prefix: "murmeli.check.ordinary")
        let settings = AppSettings(defaults: defaults)
        settings.spokenLanguages = ["en", "de"]
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? Data("Murmeltier\n".utf8).write(to: folder.appendingPathComponent("Dictionary.txt"))
        let store = DictionaryStore(fileURL: folder.appendingPathComponent("Dictionary.txt"))
        let stats = StatsStore(defaults: defaults)
        let controller = HostingWindowController(title: String(localized: "Dictionary"), size: NSSize(width: 640, height: 480),
                                                 minimumSize: NSSize(width: 540, height: 360)) {
            DictionaryPane(settings: settings, dictionaryStore: store, corrections: .throwaway(dictionaryStore: store), stats: stats)
        }
        DemoMode.keepAlive.append(contentsOf: [store, stats, controller] as [AnyObject])
        controller.show(activating: false)
        await pause(0.6)
        defer { controller.window?.close() }
        guard let window = controller.window, let table = views(of: DictionaryTableView.self, in: window.contentView).first,
              let coordinator = table.delegate as? DictionaryTable.Coordinator else { return fail("no dictionary table shown") }
        func type(_ text: String) async {
            guard let editor = window.firstResponder as? NSTextView else { return fail("no field to type \"\(text)\" into") }
            editor.string = text
            editor.doCommand(by: #selector(NSResponder.insertNewline(_:)))
            await pause(0.3)
        }
        UIProbe.clearSeen()
        coordinator.addRow()
        await pause(0.4)
        // One after another, as fast as they are typed: the hint takes neither the field nor the next word.
        for word in ["IT", "Zxqvarn", "Will", "häuslich", "New York"] {
            await type(word)
            if coordinator.editingRow != 0 { fail("after \"\(word)\" no new row is typed in") }
        }
        await type("")
        _ = await waitUntil { (UIProbe.seen["dictionary.lookedUp"]?.count ?? 0) >= 3 }
        await pause(0.2)
        if UIProbe.seen["dictionary.lookedUp"] != ["IT", "Zxqvarn", "Will"] || UIProbe.seen["dictionary.ordinary"] != ["IT", "Will"] {
            fail("looked up \(UIProbe.seen["dictionary.lookedUp"]?.sorted() ?? []), ordinary \(UIProbe.seen["dictionary.ordinary"]?.sorted() ?? [])")
        }
        if store.dictionary.terms.count != 6 { fail("\(store.dictionary.terms.count) words saved, expected 6") }
        let text = String(localized: "“\("Will")” is also an ordinary word. Murmeli now always writes it this way.")
        if UndoHooks.latest?.shown?.text != text { fail("the message says \(UndoHooks.latest?.shown?.text ?? "nothing")") }
        if let frame = UIProbe.frames["undo.text"]?[""], frame.minX < 0 || frame.maxX > window.contentLayoutRect.width || frame.height > 40 {
            fail("the message doesn't fit the page: \(frame)")
        }
    }

    /// AC14 to AC16: in this language, at the page's smallest and default width, nothing overlaps, is cut or is missing.
    private static func checkChartAxes() {
        func fail(_ message: String) { DemoCheck.fail("main", "chart", message) }
        let stats = PreviewRenderer.yearOfStats()
        let margins = 2 * DesignScale.pageMargin + 2 * DesignScale.l
        let widths = [MainWindowView.minimumSize.width, MainWindowView.size.width].map { $0 - DesignScale.sidebarWidth - margins }
        var charts: [(String, [DictationStats.DayWords])] = StatsPeriod.allCases.map { ($0.rawValue, stats.wordBars(in: $0)) }
        charts.append(("empty week", DictationStats().wordBars(in: .week)))
        var busy = DictationStats()
        busy.record(text: Array(repeating: "Wort", count: 250_000).joined(separator: " "), speakingSeconds: 90_000)
        charts.append(("busy month", busy.wordBars(in: .month)))
        for (name, bars) in charts {
            let highest = bars.map(\.words).max() ?? 0
            let scale = WordChart.scale(highest: highest)
            if scale.first != 0 || (scale.last ?? 0) < max(highest, 1) { fail("\(name): the scale \(scale) for \(highest) words") }
            for width in widths {
                let size = CGSize(width: width, height: WordBarsView.height + WordBarsAxes.top + WordBarsAxes.bottom)
                let layout = WordBarsAxes.layout(bars, scale: scale, in: size)
                let bounds = CGRect(origin: .zero, size: size).insetBy(dx: -0.5, dy: -0.5)
                for part in layout.scale + layout.labels where !bounds.contains(part.frame) { fail("\(name) at \(Int(width)) pt: \"\(part.text)\" is cut") }
                for (left, right) in zip(layout.labels, layout.labels.dropFirst()) where right.frame.minX < left.frame.maxX + 5 {
                    fail("\(name) at \(Int(width)) pt: \"\(left.text)\" and \"\(right.text)\" overlap")
                }
                let days = bars.count == 7
                if days ? layout.labels.count != 7 : layout.labels.count < 3 || layout.labels.count > 13 {
                    fail("\(name) at \(Int(width)) pt: \(layout.labels.count) labels")
                }
                if days, layout.labels.last?.text != Date().formatted(.dateTime.weekday(.abbreviated)) { fail("\(name): the last bar isn't today") }
                // Each bar's height fits the scale.
                let most = WordBarsDrawing.most(of: bars)
                for index in bars.indices where bars[index].words > 0 {
                    let bar = WordBarsDrawing.bar(index, of: bars, most: most, in: layout.plot.size).rect
                    let expected = max(3, layout.plot.height * CGFloat(bars[index].words) / CGFloat(scale.last ?? 1))
                    if abs(bar.height - expected) > 0.5 || bar.minY < -0.5 { fail("\(name): bar \(index) is \(bar.height) pt high, expected \(expected)") }
                }
            }
        }
    }

    /// AC20.
    private static func checkIconName() async {
        let defaults = ThrowawayDefaults.make(prefix: "murmeli.check.icon")
        let settings = AppSettings(defaults: defaults), engine = TranscriptionEngine(), stats = StatsStore(defaults: defaults)
        let history = HistoryStore(retention: .week, directory: nil)
        let store = DictionaryStore(fileURL: FileManager.default.temporaryDirectory
            .appendingPathComponent("murmeli-check-\(UUID().uuidString)").appendingPathComponent("Dictionary.txt"))
        let dictation = DictationController(
            settings: settings, engine: engine, dictionaryStore: store, permissions: Permissions(preview: .authorized, accessibility: true),
            hotkeys: HotkeyManager(registers: false), overlay: OverlayController(), stats: stats, history: history,
            languageUsage: LanguageUsageStore(defaults: defaults))
        let controller = StatusItemController(settings: settings, engine: engine, dictation: dictation, dictionaryStore: store, stats: stats,
                                              history: history, updater: Updater(preview: true), openSettings: {}, openHistory: {})
        DemoMode.keepAlive.append(contentsOf: [engine, stats, history, store, dictation, controller] as [AnyObject])
        var names: [String] = []
        for state in [TranscriptionEngine.State.downloading(0.4), .compiling, .ready, .failed("")] {
            engine.showStateForPreview(state)
            await pause(0.2)
            let name = controller.shownAccessibilityName ?? ""
            if !name.hasPrefix(AppInfo.name + ", ") || name.hasSuffix(" ") || name.contains("…") { fail("menu", "icon", "its name is \"\(name)\"") }
            names.append(name)
        }
        if Set(names).count != names.count { fail("menu", "icon", "its name doesn't change with the state: \(names)") }
        if names[2] != "\(AppInfo.name), \(String(localized: "Ready"))" { fail("menu", "icon", "ready, its name is \"\(names[2])\"") }
    }
}
#endif
