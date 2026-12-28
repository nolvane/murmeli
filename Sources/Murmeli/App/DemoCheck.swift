#if MURMELI_TOOLS
import AppKit
import MurmeliKit
import SwiftUI

/// `Murmeli demo check`: opens the settings, history and menu with sample data and checks them, as
/// Local CI's UI checks (#44). Prints one line per failure (`FAIL <window> <pane> <language>: …`) and
/// exits 1 on any failure, 0 when everything passed. Uses throwaway settings, never yours. Its windows open on a
/// stage beyond every display and the app is never activated, so the check is never seen and never takes the
/// keyboard (#190, D-98); it fails when either happens.
@MainActor
enum DemoCheck {
    private static var failures = 0
    /// Keeps App Nap away for the whole check (#192, D-100).
    private static var activity: NSObjectProtocol?
    private static let language = Locale.preferredLanguages.first ?? "?"

    static func run(settings: AppSettings, defaults: UserDefaults, history: HistoryStore) {
        UIProbe.isRecording = true
        // No App Nap while the checks run unseen: their timers and waits keep time (#192, D-100). Held until the
        // process exits in finish().
        activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .latencyCritical],
                                                         reason: "Murmeli UI checks")
        // A check that hangs (a window that never appears) fails instead of holding Local CI up. The whole run took about
        // 205 s with the checks of the shared controls (#213) and about 305 s with the Meetings page (#240; the main window
        // 137 s, the meetings 31 s, measured 2026-12-16), and about 400 s with the checks of #278 to #290 (measured 2026-12-22;
        // two languages passed 420 s on a busy Mac), so the guard is 600 s; it names the step it stopped in.
        DemoMode.onMenuRunLoop(after: 600) {
            fail("check", "-", "did not finish within 600 s (at \(Unseen.step))")
            finish()
        }
        Task { @MainActor in
            // Windows are laid out and measured the same with the screen locked or the display asleep
            // (checked on 2026-12-04), so the check runs then too, as an agent's Local CI may.
            checkDefaults()
            // Every window on a stage beyond the displays, and activations only counted (#190, D-98). An app that may not
            // activate: macOS itself activated the check's app now and then while it showed a window.
            WindowStage.area = WindowStage.offscreen()
            NSApp.setActivationPolicy(.prohibited)
            Unseen.start()
            let panes = DemoMode.samplePanes(settings: settings, history: history)
            await step("checkControls") { await checkControls() }
            await step("checkPanes") { await checkPanes(defaults: defaults, makePane: panes) }
            await step("checkRewritingStyles") { await checkRewritingStyles(settings: settings, defaults: defaults, makePane: panes) }
            await step("checkStyleHelp") { await checkStyleHelp() }
            await step("checkWebsiteIcons") { await checkWebsiteIcons(settings: settings, makePane: panes) }
            await step("checkPillClick") { await checkPillClick() }
            await step("checkDictationFlow") { await checkDictationFlow() }
            await step("checkSwitching") { await checkSwitching(settings: settings, defaults: defaults, makePane: panes) }
            await step("checkSmallScreen") { await checkSmallScreen(defaults: defaults, makePane: panes) }
            await step("checkPermissions") { await checkPermissions(settings: settings, defaults: defaults) }
            await step("checkSetup") { await checkSetup(defaults: defaults, makePane: panes) }
            await step("checkHistory") { await checkHistory(settings: settings) }
            await step("checkMainWindow") { await checkMainWindow(settings: settings) }
            await step("checkPresence") { await checkPresence(defaults: defaults, makePane: panes) }
            await step("checkDictionaryTable") { await checkDictionaryTable(settings: settings) }
            await step("checkHints") { await checkHints() }
            await step("checkSettingValues") { await checkSettingValues() }
            await step("checkSnippetEditor") { await checkSnippetEditor() }
            await step("checkSettingsSync") { await checkSettingsSync() }
            await step("checkMenu") { await checkMenu(settings: settings, defaults: defaults) }
            await step("checkDeletedModel") { await checkDeletedModel(settings: settings, defaults: defaults) }
            await step("checkSettingsMenus") { await checkSettingsMenus(settings: settings, defaults: defaults) }
            await step("checkScreenText") { await checkScreenText() }
            await step("checkNoteDetail") { await checkNoteDetail(settings: settings) }
            await step("checkRegularFiles") { await checkRegularFiles() }
            await step("checkMurmeliFolder") { await checkMurmeliFolder() }
            await step("checkFileTranscription") { await checkFileTranscription() }
            await step("checkMeetings") { await checkMeetings(settings: settings) }
            await step("checkMeetingRecovery") { await checkMeetingRecovery(settings: settings) }
            Unseen.report()
            finish()
        }
    }

    /// `demo check --only checkSettingsSync,checkHistory` runs just these steps, for trying a change; Local CI runs all.
    private static let only: Set<String>? = {
        let arguments = CommandLine.arguments
        guard let index = arguments.firstIndex(of: "--only"), index + 1 < arguments.count else { return nil }
        return Set(arguments[index + 1].split(separator: ",").map(String.init))
    }()

    private static func step(_ name: String, _ check: () async -> Void) async {
        guard only?.contains(name) ?? true else { return }
        Unseen.step = name
        let begun = ProcessInfo.processInfo.systemUptime
        await check()
        // Where the run's time goes, for its guard above.
        let seconds = ProcessInfo.processInfo.systemUptime - begun
        if seconds >= 10 { print(String(format: "%@ took %.0f s", name, seconds)) }
    }

    /// The check is never seen and never takes the keyboard (#190): Murmeli never becomes the active app, and none of
    /// its windows, panels or popovers is on a real display while the check runs, sampled every 50 ms.
    @MainActor
    private enum Unseen {
        private static var activations = 0
        private static var seen: [String: Int] = [:]
        private static var observer: NSObjectProtocol?
        private static var timer: Timer?

        private static var started = Date()
        private static var firstActivation: (seconds: Double, step: String)?
        /// The check running, named in the report.
        static var step = "start"

        static func start() {
            started = Date()
            // A help popover is a window of its own that AppKit keeps on a display next to its button: drawn, but
            // transparent, while a stage is set.
            NotificationCenter.default.addObserver(forName: NSPopover.willShowNotification, object: nil, queue: nil) { note in
                MainActor.assumeIsolated { (note.object as? NSPopover)?.animates = false }
            }
            NotificationCenter.default.addObserver(forName: NSPopover.didShowNotification, object: nil, queue: nil) { note in
                MainActor.assumeIsolated {
                    guard let window = (note.object as? NSPopover)?.contentViewController?.view.window else { return }
                    window.alphaValue = 0
                    // Never in the way of a click of yours; the check's own clicks go to the window directly.
                    window.ignoresMouseEvents = true
                }
            }
            let pid = ProcessInfo.processInfo.processIdentifier
            observer = NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { note in
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                if app?.processIdentifier == pid { MainActor.assumeIsolated { activated() } }
            }
            timer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { _ in
                MainActor.assumeIsolated { sample() }
            }
            RunLoop.main.add(timer!, forMode: .common)
        }

        private static func activated() {
            activations += 1
            if firstActivation == nil { firstActivation = (Date().timeIntervalSince(started), step) }
        }

        private static func sample() {
            if NSApp.isActive, activations == 0 { activated() }
            // Whatever covers it: a window behind another app's window is still on a display.
            for window in NSApp.windows where window.isVisible && window.alphaValue > 0 {
                guard NSScreen.screens.contains(where: { $0.frame.intersects(window.frame) }) else { continue }
                let name = window.title.isEmpty ? String(describing: type(of: window)) : window.title
                seen["\(name) in \(step)", default: 0] += 1
            }
        }

        static func report() {
            timer?.invalidate()
            if activations > 0 {
                let first = firstActivation.map { String(format: ", first at %.1f s in %@", $0.seconds, $0.step) } ?? ""
                fail("check", "unseen", "Murmeli became the active app \(activations) times\(first)")
            }
            if WindowStage.activationsAsked > 0 { print("note: \(WindowStage.activationsAsked) activations asked for and counted") }
            if !seen.isEmpty {
                fail("check", "unseen", "windows on a display: \(seen.sorted { $0.key < $1.key }.map { "\($0.key) ×\($0.value)" })")
            }
        }
    }

    // MARK: - Settings

    /// The Dock icon and menus while a window is open (#149, D-76), with a switch that only records, so the check
    /// never takes the keyboard: the main window and Settings, closed one after the other, a minimized one still
    /// counting; and the menus with their titles and keyboard shortcuts. Showing a minimized window again is
    /// `demo restore-check` (#260, D-132).
    private static func checkPresence(defaults: UserDefaults,
                                      makePane: @escaping (SettingsWindowController.Pane) -> AnyView) async {
        var switches: [Bool] = []
        let presence = AppPresence(setRegular: { switches.append($0) }, makeMenu: { NSMenu() })
        let previous = AppPresence.shared
        AppPresence.shared = presence
        defer { AppPresence.shared = previous }
        let main = HostingWindowController(title: "Main", size: NSSize(width: 400, height: 300),
                                           minimumSize: NSSize(width: 300, height: 200)) { Text(verbatim: "main") }
        let settings = SettingsWindowController(makePane: makePane)
        DemoMode.keepAlive.append(contentsOf: [main, settings] as [AnyObject])
        // Each move names its sub-step, so an activation the guard counts names the call that made it (#245, AC4).
        Unseen.step = "checkPresence: open"
        main.show(activating: false)
        settings.show(.general, activating: false)
        await pause(0.4)
        if switches != [true] { fail("presence", "open", "switches \(switches), expected [true] after two windows") }
        // The minimize is the Dock's animation, waited for to its end, not for a fixed time (#245, D-129). The Dock's
        // restore of a minimized window now and then makes the app active, which no code of Murmeli's reaches, so the
        // minimized window is closed here, which plays no animation, and the restore is `demo restore-check` in the
        // release stage (#260, D-132).
        Unseen.step = "checkPresence: minimize"
        if !(await minimizeAndWait(main.window)) {
            fail("presence", "minimized", "the window wasn't minimized within 5 s")
        }
        if !presence.showsInDock { fail("presence", "minimized", "a minimized window took the Dock icon away") }
        Unseen.step = "checkPresence: close minimized"
        main.close()
        await pause(0.2)
        if main.window?.isMiniaturized == true || main.window?.isVisible == true {
            fail("presence", "closed minimized", "the window is still \(main.window?.isMiniaturized == true ? "minimized" : "visible") after closing")
        }
        if switches != [true] { fail("presence", "one closed", "switches \(switches), expected the Dock icon kept while Settings is open") }
        settings.window?.close()
        await pause(0.2)
        if switches != [true, false] { fail("presence", "all closed", "switches \(switches), expected [true, false]") }
        Unseen.step = "checkPresence: reopen"
        main.show(activating: false)
        await pause(0.2)
        if switches != [true, false, true] { fail("presence", "reopened", "switches \(switches), expected the Dock icon back") }
        if main.window?.isVisible != true || main.window?.isMiniaturized == true {
            fail("presence", "reopened", "the window isn't shown after reopening")
        }
        main.close()
        await pause(0.2)
        Unseen.step = "checkPresence: menus"

        // The menus: app, Edit and Window, each item with its shortcut.
        final class Target: NSObject, AppMenuTarget {
            @objc func showAbout(_ sender: Any?) {}
            @objc func openSettings(_ sender: Any?) {}
        }
        let target = Target()
        let menu = MainMenu.make(openSettings: #selector(Target.openSettings(_:)), target: target)
        let expected: [(menu: Int, title: String, key: String, modifiers: NSEvent.ModifierFlags)] = [
            (0, String(localized: "Settings…"), ",", [.command]),
            (0, String(localized: "Hide \(AppInfo.name)"), "h", [.command]),
            (0, String(localized: "Hide others"), "h", [.command, .option]),
            (0, String(localized: "Quit \(AppInfo.name)"), "q", [.command]),
            (1, String(localized: "Undo"), "z", [.command]),
            (1, String(localized: "Redo"), "z", [.command, .shift]),
            (1, String(localized: "Cut"), "x", [.command]),
            (1, String(localized: "Copy"), "c", [.command]),
            (1, String(localized: "Paste"), "v", [.command]),
            (1, String(localized: "Select all"), "a", [.command]),
            (2, String(localized: "Minimize"), "m", [.command]),
            (2, String(localized: "Close"), "w", [.command]),
        ]
        let submenus = menu.items.compactMap(\.submenu)
        if submenus.count != 3 { fail("presence", "menus", "\(submenus.count) menus, expected app, Edit and Window") }
        for item in expected where item.menu < submenus.count {
            guard let found = submenus[item.menu].items.first(where: { $0.title == item.title }) else {
                fail("presence", "menus", "no \"\(item.title)\"")
                continue
            }
            if found.keyEquivalent != item.key || found.keyEquivalentModifierMask != item.modifiers {
                fail("presence", "menus", "\"\(item.title)\" has ⌘\(found.keyEquivalent), expected \(item.key)")
            }
        }
        for title in [String(localized: "About \(AppInfo.name)"), String(localized: "Show all")]
        where submenus.first?.items.contains(where: { $0.title == title }) != true {
            fail("presence", "menus", "no \"\(title)\"")
        }
        if submenus.count == 3, NSApp.windowsMenu !== submenus[2] { fail("presence", "menus", "the Window menu does not list the windows") }
    }

    /// Settings never set read as their defaults (D-49, D-90): muting while dictating on, words from corrections on.
    private static func checkDefaults() {
        let fresh = AppSettings(defaults: ThrowawayDefaults.make(prefix: "murmeli.check.defaults"))
        if !fresh.muteWhileDictating { fail("settings", "defaults", "mute sound while dictating is off, expected on") }
        if !fresh.learnFromCorrections { fail("settings", "defaults", "words from corrections is off, expected on (D-90)") }
        checkNoteDefault()
    }

    /// Voice notes start on in a new installation, with ⌥⇧N saved once; an installation that never set the shortcut
    /// keeps it off, and a shortcut turned off stays off (#185, D-92).
    private static func checkNoteDefault() {
        let newInstall = ThrowawayDefaults.make(prefix: "murmeli.check.note.new")
        if AppSettings(defaults: newInstall).note != .defaultNote {
            fail("settings", "defaults", "a new installation has no voice note shortcut, expected ⌥⇧N")
        }
        let second = AppSettings(defaults: newInstall)
        if second.note != .defaultNote { fail("settings", "defaults", "the voice note shortcut was not kept on the second launch") }
        second.note = nil
        if AppSettings(defaults: newInstall).note != nil { fail("settings", "defaults", "a voice note shortcut turned off came back") }

        let oldInstall = ThrowawayDefaults.make(prefix: "murmeli.check.note.old")
        oldInstall.set(true, forKey: "hasLaunchedBefore")
        if AppSettings(defaults: oldInstall).note != nil {
            fail("settings", "defaults", "an installation that never set the voice note shortcut got one")
        }
        let custom = ThrowawayDefaults.make(prefix: "murmeli.check.note.custom")
        AppSettings(defaults: custom).note = .defaultReadAloud
        if AppSettings(defaults: custom).note != .defaultReadAloud { fail("settings", "defaults", "a chosen voice note shortcut was not kept") }

        // D-116: Paste last dictation, Translate and Read aloud start with their standard shortcut on a new installation too.
        for role in [HotkeyManager.Role.pasteLast, .translate, .readAloud] {
            let name = role.title
            let fresh = ThrowawayDefaults.make(prefix: "murmeli.check.shortcut.new")
            if AppSettings(defaults: fresh)[keyPath: role.setting] != role.standard {
                fail("settings", "defaults", "a new installation has no \(name) shortcut")
            }
            let again = AppSettings(defaults: fresh)
            if again[keyPath: role.setting] != role.standard { fail("settings", "defaults", "\(name) was not kept on the second launch") }
            again[keyPath: role.setting] = nil
            if AppSettings(defaults: fresh)[keyPath: role.setting] != nil { fail("settings", "defaults", "\(name) turned off came back") }
            let older = ThrowawayDefaults.make(prefix: "murmeli.check.shortcut.old")
            older.set(true, forKey: "hasLaunchedBefore")
            if AppSettings(defaults: older)[keyPath: role.setting] != nil {
                fail("settings", "defaults", "an installation that never set \(name) got a shortcut")
            }
            let chosen = ThrowawayDefaults.make(prefix: "murmeli.check.shortcut.custom")
            AppSettings(defaults: chosen)[keyPath: role.setting] = .defaultPushToTalk
            if AppSettings(defaults: chosen)[keyPath: role.setting] != .defaultPushToTalk { fail("settings", "defaults", "a chosen \(name) shortcut was not kept") }
        }
    }

    private static func checkPanes(defaults: UserDefaults,
                                   makePane: @escaping (SettingsWindowController.Pane) -> AnyView) async {
        let controller = SettingsWindowController(makePane: makePane)
        DemoMode.keepAlive.append(controller)
        // Read on Dictation, checked after every page: the check's own window would change what the page's checks see.
        var shortcutFields: [String: CGRect] = [:]
        for pane in SettingsWindowController.Pane.allCases {
            UIProbe.reset()
            controller.show(pane, activating: false)
            await pause(0.7)
            guard let window = controller.window, let content = window.contentView,
                  let visible = WindowStage.visibleFrame(for: window) else {
                fail("settings", pane.rawValue, "no window")
                continue
            }
            // The page on screen, in its scroll view (D-50, #157).
            guard let shown = controller.shownPage, shown.window === window else {
                fail("settings", pane.rawValue, "no page shown")
                continue
            }
            // Each pane shows the info buttons of its settings (#66).
            let help = Set(HelpTopic.allCases.filter { UIProbe.seen["help.button"]?.contains($0.rawValue) == true })
            if help != Self.helpTopics(of: pane) {
                fail("settings", pane.rawValue, "info buttons \(help.map(\.rawValue).sorted()), expected \(Self.helpTopics(of: pane).map(\.rawValue).sorted())")
            }
            // A setting's help is at most two lines (#215, AC1), at the window's usual size.
            for (text, frame) in UIProbe.frames["settings.help"] ?? [:] where frame.height > 2.5 * DesignScale.help * 1.25 {
                fail("settings", pane.rawValue, "help of \(Int((frame.height / (DesignScale.help * 1.2)).rounded())) lines: \(text.prefix(160))")
            }
            // At most one main button per page (#213, AC3).
            if UIProbe.count("look.main") > 1 { fail("settings", pane.rawValue, "\(UIProbe.count("look.main")) main buttons") }
            // Every pop-up opens Murmeli's menu (#249, AC1, AC8, AC10): its choices in their order, the chosen one checked, or none
            // when the stored choice isn't there, inside the visible area, at least as wide as the pop-up; off, it opens none.
            for popup in descendants(of: shown).compactMap({ $0 as? NSPopUpButton }) where !popup.isHiddenOrHasHiddenAncestor {
                LookMenu.shown?.close()
                popup.performClick(nil)
                await pause(0.1)
                let menu = LookMenu.shown
                defer { menu?.close() }
                let name = popup.accessibilityLabel() ?? popup.titleOfSelectedItem ?? "?"
                guard popup.isEnabled else {
                    if menu != nil { fail("settings", pane.rawValue, "the pop-up \(name) is off and opened its menu") }
                    continue
                }
                guard let menu else {
                    fail("settings", pane.rawValue, "the pop-up \(name) opened no menu")
                    continue
                }
                let checked = menu.entries.compactMap { $0.item?.isChecked == true ? $0.item?.title : nil }
                let chosen = popup.titleOfSelectedItem.map { [$0] } ?? []
                let choices = popup.itemArray.filter { !$0.isSeparatorItem }.map(\.title)
                if titles(menu) != choices || checked != chosen {
                    fail("settings", pane.rawValue, "the pop-up \(name) offers \(titles(menu)), checked \(checked); expected \(choices), \(chosen)")
                }
                let card = menu.cardFrame
                if !visible.insetBy(dx: -0.5, dy: -0.5).contains(card) || card.width < popup.bounds.width - 0.5 {
                    fail("settings", pane.rawValue, "the pop-up \(name)'s menu \(card) leaves \(visible) or is narrower than \(popup.bounds.width)")
                }
            }
            // Only the settings still being tried out show the Beta tag; words from corrections no longer does (D-49).
            let betas = UIProbe.seen["beta.tag"] ?? []
            let expectedBetas = Self.betaTopics(of: pane)
            if betas != expectedBetas {
                fail("settings", pane.rawValue, "Beta tags \(betas.sorted()), expected \(expectedBetas.sorted())")
            }
            // A click on each opens its explanation, also inside a toggle's label; a second click closes it.
            // Every button's frame with the page at its top, read once before anything scrolls: the frames follow
            // a scroll only now and then, so a frame read later may belong to another scroll position (#157).
            let framesAtTop = UIProbe.frames["help.button"] ?? [:]
            for topic in help.sorted(by: { $0.rawValue < $1.rawValue }) {
                // In the settings window `.global` runs from the window's top edge, title bar included (measured
                // 2026-12-06); if that changes, every click misses and fails as "opened nothing". A button below the
                // window's edge is scrolled up into view first, and the click moves up by as much (#157).
                guard let frame = framesAtTop[topic.rawValue] else {
                    fail("settings", pane.rawValue, "info button \(topic.rawValue) has no frame")
                    continue
                }
                let scrolled = scrollIntoView(controller.shownPage, y: frame.midY, windowHeight: window.frame.height)
                if scrolled > 0 { await pause(0.3) }
                let point = NSPoint(x: frame.midX, y: window.frame.height - (frame.midY - scrolled))
                // Waits for the popover rather than a fixed time: under load its first opening took over 0.5 s,
                // and a fixed pause then put every later click out of step (Local CI, 2026-12-11).
                click(window, at: point)
                if !(await waitUntil { popoverShown() }) {
                    fail("settings", pane.rawValue, "info button \(topic.rawValue) opened nothing")
                }
                click(window, at: point)
                if !(await waitUntil { !popoverShown() }) {
                    fail("settings", pane.rawValue, "the explanation of \(topic.rawValue) stayed open")
                }
                controller.shownPage?.scrollToTop()
                await pause(0.3)
            }
            // Push to talk, hands-free, paste last dictation (#76), voice note (#85), read aloud (#132) and, from macOS 26,
            // translate (#65).
            let shortcutRows = AppleTranslator.isAvailable ? 6 : 5
            if pane == .dictation, UIProbe.count("shortcut.row") != shortcutRows {
                fail("settings", pane.rawValue, "\(UIProbe.count("shortcut.row")) shortcut rows, expected \(shortcutRows)")
            }
            if pane == .dictation { shortcutFields = UIProbe.frames["shortcut.field"] ?? [:] }
            // The translation target, or the note that it needs macOS 26 (#65, D-52), under Languages and nowhere else
            // (#201, D-103); the translate shortcut stays under Dictation.
            let translation = UIProbe.count("translation.target") + UIProbe.count("translation.unavailable")
            if pane == .languages,
               UIProbe.count(AppleTranslator.isAvailable ? "translation.target" : "translation.unavailable") != 1 {
                fail("settings", pane.rawValue, AppleTranslator.isAvailable ? "no translation language" : "no note that translation needs macOS 26")
            }
            // A row for each pair from your languages into the target (D-158).
            if pane == .languages, AppleTranslator.isAvailable {
                let checked = AppSettings(defaults: defaults)
                let spoken = Set(checked.spokenLanguages.map(SpeechLanguages.baseCode))
                let pairs = TranslateFlow.sources.filter {
                    $0 != checked.translationTarget && (spoken.isEmpty || spoken.contains($0))
                }.count
                if UIProbe.count("translation.pack") != pairs {
                    fail("settings", pane.rawValue, "\(UIProbe.count("translation.pack")) translation pairs, expected \(pairs)")
                }
            }
            if pane != .languages, translation != 0 { fail("settings", pane.rawValue, "the translation section is on this page") }
            // Read aloud (#202, D-104): a voice row for each spoken language that has a voice on this Mac.
            if pane == .languages {
                let installed = await Task.detached { SelectionSpeaker.installedVoices() }.value
                let expected = Set(AppSettings(defaults: defaults).spokenLanguages.map(SpeechLanguages.baseCode).map { ReadAloud.Voice.base(of: $0) }
                    .filter { !ReadAloud.voices(for: $0, in: installed).isEmpty })
                let shown = UIProbe.seen["readAloud.voice"] ?? []
                if UIProbe.count("readAloud.section") != 1 || shown != expected {
                    fail("settings", pane.rawValue, "read aloud shows voices for \(shown.sorted()), expected \(expected.sorted())")
                }
                let plain = expected.contains { ReadAloud.onlyPlainVoices(for: $0, in: installed) }
                if (UIProbe.count("readAloud.getVoices") == 1) != plain {
                    fail("settings", pane.rawValue, "the hint to more natural voices is \(plain ? "missing" : "shown without a plain-only language")")
                }
            }
            // Voice notes (#85): the style; their folder is the Murmeli folder's since #200.
            if pane == .rewriting, UIProbe.count("rewriting.notes") != 1 {
                fail("settings", pane.rawValue, "the notes style appeared \(UIProbe.count("rewriting.notes")) times, expected once")
            }
            // One folder choice, the Murmeli folder at the top of General (#200, AC1): no other page has one.
            if pane != .general, UIProbe.count("general.murmeliFolder") + UIProbe.count("notes.folder") != 0 {
                fail("settings", pane.rawValue, "has a folder choice of its own")
            }
            // Mute sound while dictating (#74).
            if pane == .dictation, UIProbe.count("dictation.mute") != 1 {
                fail("settings", pane.rawValue, "the mute switch appeared \(UIProbe.count("dictation.mute")) times, expected once")
            }
            // Words from corrections (#77): the switch, in Settings → Dictation's Words section since #169.
            if pane == .dictation, UIProbe.count("dictionary.corrections") != 1 {
                fail("settings", pane.rawValue, "the corrections switch appeared \(UIProbe.count("dictionary.corrections")) times, expected once")
            }
            // The Murmeli folder (#200): first in General; before one is chosen, where the files are and the move.
            if pane == .general {
                if UIProbe.count("general.murmeliFolder") != 1 || UIProbe.count("general.move") != 1
                    || UIProbe.count("general.currentPlaces") != 1 {
                    fail("settings", pane.rawValue, "the Murmeli folder row, the move or the current places are missing")
                }
            }
            // No settings page shows the dictionary's lists any more (#169).
            if UIProbe.count("dictionary.snippets") != 0 {
                fail("settings", pane.rawValue, "shows the dictionary's snippets, which moved to the main window")
            }
            // The page: its title, the sidebar with every pane and this one selected, shown whole or scrolling from
            // its top, and the window on screen (#157, D-70, D-50).
            let problems = UICheck.pageFailures(
                title: UIProbe.seen["settings.title"]?.first, expectedTitle: pane.title,
                sidebar: controller.sidebarPanes.map(\.title),
                expectedSidebar: SettingsWindowController.Pane.allCases.map(\.title),
                selected: controller.selectedPane?.title, shownHeight: shown.frame.height,
                pageHeight: controller.shownPageHeight, scrolls: shown.scrolls, atTop: shown.isAtTop,
                window: window.frame, screen: visible,
                titleTop: UIProbe.frames["page.title"]?[pane.title]?.midY, expectedTitleTop: DesignScale.headerTop + DesignScale.controlHeight / 2)
            problems.forEach { fail("settings", pane.rawValue, $0) }
            // The sidebar's list on screen shows a row per pane.
            let rows = descendants(of: content).compactMap { $0 as? NSTableView }
                .filter { $0.convert($0.bounds, to: nil).maxX <= DesignScale.sidebarWidth + 1 }.map(\.numberOfRows)
            if rows != [SettingsWindowController.Pane.allCases.count] {
                fail("settings", pane.rawValue, "sidebar list rows \(rows), expected [\(SettingsWindowController.Pane.allCases.count)]")
            }
        }
        controller.window?.close()
        await checkShortcutFields(shortcutFields, rows: AppleTranslator.isAvailable ? 6 : 5)
    }

    /// On a screen too short for a pane, the window stays inside it and the pane scrolls from its top (D-50).
    private static func checkSmallScreen(defaults: UserDefaults,
                                         makePane: @escaping (SettingsWindowController.Pane) -> AnyView) async {
        let limit: CGFloat = 600
        SettingsWindowController.heightLimitForChecks = limit
        defer { SettingsWindowController.heightLimitForChecks = nil }
        let controller = SettingsWindowController(makePane: makePane)
        DemoMode.keepAlive.append(controller)
        for pane in [SettingsWindowController.Pane.dictation, .general, .languages, .rewriting] {
            controller.show(pane, activating: false)
            await pause(0.7)
            guard let window = controller.window, let content = window.contentView,
                  let shown = controller.shownPage else {
                fail("settings", "small screen", "\(pane.rawValue): no page shown")
                continue
            }
            let needed = controller.shownPageHeight
            if content.frame.height > limit + 1 {
                fail("settings", "small screen", String(format: "%@: content %.0f pt tall, expected at most %.0f",
                                                        pane.rawValue, content.frame.height, limit))
            }
            if needed > limit + 1, !shown.scrolls { fail("settings", "small screen", "\(pane.rawValue): the pane does not scroll") }
            if !shown.isAtTop { fail("settings", "small screen", "\(pane.rawValue): the pane does not start at its top") }
            // The mouse wheel over the form scrolls the page (#182, D-90), as the scroll bar does: over its first row, below the
            // header, where no list that scrolls by itself is.
            if shown.scrolls {
                scrollWheel(window, at: NSPoint(x: content.frame.width * 0.7, y: content.frame.height - SettingsPageHeader.height - 30))
                await pause(0.3)
                if shown.isAtTop { fail("settings", "wheel", "\(pane.rawValue): the mouse wheel over the page did not scroll it") }
                shown.scrollToTop()
                await pause(0.2)
            }
            // No list scrolls inside a page (#215, AC12).
            if !innerScrollViews(in: shown).isEmpty { fail("settings", "small screen", "\(pane.rawValue): a list scrolls inside the page") }
            if !window.styleMask.contains(.resizable) { fail("settings", "small screen", "the window cannot be resized") }
        }
        controller.window?.close()
    }

    /// Scrolls the page so a point `y` points below the window's top (measured with the page at its top) is in
    /// view; returns how far it scrolled.
    private static func scrollIntoView(_ page: PaneScrollView?, y: CGFloat, windowHeight: CGFloat) -> CGFloat {
        guard let page, y > windowHeight - 40 else { return 0 }
        let most = max(0, (page.documentView?.frame.height ?? 0) - page.contentView.bounds.height)
        let offset = min(most, (y - windowHeight / 2).rounded())
        page.contentView.scroll(to: NSPoint(x: 0, y: offset))
        page.reflectScrolledClipView(page.contentView)
        return page.contentView.bounds.minY
    }

    /// The dictionary's tables in the main window: scrolled down, their column headers look as before, with no row
    /// drawn through them (#184).
    private static func checkTableHeaders(in window: NSWindow) async {
        guard let content = window.contentView else { return }
        func tables(in view: NSView) -> [NSTableView] {
            ((view as? NSTableView).map { [$0] } ?? []) + view.subviews.flatMap { tables(in: $0) }
        }
        func picture(of header: NSTableHeaderView) -> Data? {
            let rect = content.convert(header.bounds, from: header)
            guard let rep = content.bitmapImageRepForCachingDisplay(in: rect) else { return nil }
            content.cacheDisplay(in: rect, to: rep)
            return rep.bitmapData.map { Data(bytes: $0, count: rep.bytesPerRow * rep.pixelsHigh) }
        }
        let scrolling = tables(in: content).filter { $0.headerView != nil && $0.numberOfRows > 3 }
        if scrolling.isEmpty { fail("main", "dictionary", "no dictionary table with a header and rows to scroll") }
        for table in scrolling {
            guard let header = table.headerView, let scroller = table.enclosingScrollView else { continue }
            // The section's form scrolls the table into view first.
            header.scrollToVisible(header.bounds)
            await pause(0.3)
            guard let before = picture(of: header) else {
                fail("main", "dictionary", "the column header could not be pictured")
                continue
            }
            scroller.contentView.scroll(to: NSPoint(x: 0, y: scroller.contentView.bounds.minY + 2.5 * table.rowHeight))
            scroller.reflectScrolledClipView(scroller.contentView)
            await pause(0.3)
            if picture(of: header) != before {
                fail("main", "dictionary", "scrolling a table changed its column header (rows drawn through it)")
            }
            scroller.contentView.scroll(to: .zero)
            scroller.reflectScrolledClipView(scroller.contentView)
        }
    }

    /// Settings are pages of the main window (#181, D-93): Settings… opens it on General, keeps a settings page shown,
    /// asks for a pane, and a closed window opens on General again; the page is in the main window, scrolls with the
    /// mouse wheel, and no window of its own opens.
    private static func checkSettingsInMainWindow(_ main: DemoMode.SampleMain) async {
        let pages = main.settingsPages, controller = main.controller
        func shown(_ expected: SettingsWindowController.Pane, _ step: String) async {
            await pause(0.8)
            if main.model.section != MainSection(expected) {
                fail("main", "settings", "\(step): showed \(String(describing: main.model.section)), expected \(expected.rawValue)")
            }
            guard let page = pages.shownPage, let window = controller.window else {
                fail("main", "settings", "\(step): no settings page shown")
                return
            }
            if page.window !== window { fail("main", "settings", "\(step): the page is not in the main window") }
            // The page starts right under its header (#215, AC6).
            let top = window.frame.height - page.convert(page.bounds, to: nil).maxY
            if abs(top - SettingsPageHeader.height) > 0.5 {
                fail("main", "settings", "\(step): the page starts \(top) pt from the top, its header is \(SettingsPageHeader.height) pt high")
            }
            if UIProbe.count("settings.title") == 0 { fail("main", "settings", "\(step): the page's title did not appear") }
        }
        UIProbe.reset()
        pages.show(nil, activating: false)
        await shown(.general, "Settings… from History")
        UIProbe.reset()
        pages.show(.rewriting, activating: false)
        await shown(.rewriting, "a pane asked for")
        // The mouse wheel over the page scrolls it (D-90), in the main window too.
        if let page = pages.shownPage, page.scrolls, let window = controller.window {
            page.scrollToTop()
            let center = page.convert(NSPoint(x: page.bounds.midX, y: 40), to: nil)
            scrollWheel(window, at: center)
            await pause(0.3)
            if page.isAtTop { fail("main", "settings", "the mouse wheel over a settings page did not scroll it") }
            page.scrollToTop()
        }
        pages.show(nil, activating: false)
        await shown(.rewriting, "Settings… on a settings page")
        controller.close()
        await pause(0.3)
        UIProbe.reset()
        pages.show(nil, activating: false)
        await shown(.general, "Settings… after closing")
        let own = NSApp.windows.filter { $0.isVisible && $0 !== controller.window && $0.title == String(localized: "Settings") }
        if !own.isEmpty { fail("main", "settings", "a settings window of its own opened") }
        // Back to History for the rest of the check; the settings section is not kept for next time.
        main.model.section = .history
        await pause(0.5)
        if main.model.lastAppSection != .history { fail("main", "settings", "the last section is \(main.model.lastAppSection)") }
    }

    /// Settings as their own view of the main window (#197, D-101): the app's sidebar has its five sections (#240) and Settings
    /// at the bottom; Settings show their pages with the way back and the search on top; "‹ Murmeli", Esc and ⌘[ go
    /// back to the section before. The pages' headers are `checkPageHeaders`.
    private static func checkSettingsView(_ main: DemoMode.SampleMain) async {
        let controller = main.controller
        guard let window = controller.window else {
            fail("main", "settings view", "no window")
            return
        }
        func key(_ characters: String, _ code: UInt16, _ flags: NSEvent.ModifierFlags = []) {
            if let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0,
                                            windowNumber: window.windowNumber, context: nil, characters: characters,
                                            charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code) {
                window.sendEvent(event)
            }
        }
        // The app's sidebar: five sections (#240), Settings at the bottom, no search; from the settings, so its rows appear anew.
        main.model.section = .general
        await pause(0.5)
        UIProbe.reset()
        main.model.section = .history
        await pause(0.6)
        if UIProbe.count("main.section") != MainSection.app.count {
            fail("main", "settings view", "the app's sidebar has \(UIProbe.count("main.section")) sections, expected \(MainSection.app.count)")
        }
        if UIProbe.count("main.search") != 0 { fail("main", "settings view", "the app's sidebar has the settings search") }
        // The Beta tag on the Meetings row only (#267, D-134).
        let betaRows = UIProbe.seen["beta.sidebar"] ?? []
        if betaRows != [MainSection.meetings.title] {
            fail("main", "beta", "Beta tags on \(betaRows.sorted()), expected \(MainSection.meetings.title) only")
        }
        // Its name whole beside the tag, chosen (medium weight) and not, in this language: the label's natural width fits
        // the row less its 10 pt sides.
        if let row = UIProbe.frames["main.section.frame"]?[MainSection.meetings.rawValue] {
            for chosen in [false, true] {
                let label = NSHostingView(rootView: SidebarLabel(title: MainSection.meetings.title, symbol: MainSection.meetings.systemImage,
                                                                 chosen: chosen, beta: true).murmeliLook())
                if label.fittingSize.width > row.width - 20 + 0.5 {
                    fail("main", "beta", String(format: "the Meetings row needs %.0f pt beside its tag, it has %.0f (chosen %@)",
                                                label.fittingSize.width, row.width - 20, chosen ? "yes" : "no"))
                }
            }
        } else {
            fail("main", "beta", "no frame for the Meetings row")
        }
        guard let settingsRow = UIProbe.frames["main.settings.frame"]?["settings"] else {
            fail("main", "settings view", "no Settings at the bottom of the sidebar")
            return
        }
        if let last = UIProbe.frames["main.section.frame"]?[MainSection.statistics.rawValue], settingsRow.minY < last.maxY {
            fail("main", "settings view", "Settings is not below the sections")
        }
        // A click on Settings shows General with its own sidebar, the way back and the search.
        UIProbe.reset()
        click(window, at: NSPoint(x: settingsRow.midX, y: window.frame.height - settingsRow.midY))
        await pause(0.8)
        if main.model.section != .general { fail("main", "settings view", "Settings showed \(String(describing: main.model.section))") }
        if UIProbe.count("main.section") != MainSection.settings.count {
            fail("main", "settings view", "the settings sidebar has \(UIProbe.count("main.section")) pages, expected \(MainSection.settings.count)")
        }
        if UIProbe.count("main.back") == 0 { fail("main", "settings view", "no way back") }
        if UIProbe.count("main.search") == 0 { fail("main", "settings view", "no settings search") }
        if window.titleVisibility != .hidden || !window.titlebarAppearsTransparent || window.title != String(localized: "Settings") {
            fail("main", "settings view", "the settings show a title or a title bar of their own, or the window is named \"\(window.title)\"")
        }
        // One window: no other visible titled window of the check's app came up for the settings.
        let windows = NSApp.windows.filter { $0.isVisible && $0 !== window && $0.styleMask.contains(.titled) }
        if !windows.isEmpty { fail("main", "settings view", "a second window opened: \(windows.map(\.title))") }
        // A white page up to the window's top edge, no grey title bar band (light appearance; dark is the text
        // background's dark).
        await pause(0.4)
        if let frameView = window.contentView?.superview {
            window.appearance = NSAppearance(named: .aqua)
            await pause(0.4)
            let band = NSRect(x: frameView.bounds.maxX - 120, y: frameView.bounds.maxY - 30, width: 60, height: 20)
            if let image = frameView.bitmapImageRepForCachingDisplay(in: band) {
                frameView.cacheDisplay(in: band, to: image)
                let colors = [(10, 5), (30, 10), (50, 15)].compactMap { image.colorAt(x: $0.0, y: $0.1)?.usingColorSpace(.sRGB) }
                let darkest = colors.map { min($0.redComponent, $0.greenComponent, $0.blueComponent) }.min() ?? 0
                if darkest < 0.97 { fail("main", "settings view", String(format: "the band under the title bar is not white: %.2f", darkest)) }
            }
            window.appearance = nil
        }
        // The light ground after the click that opened the settings, the stronger one after an arrow key (#214, D-109).
        if grounds(MainSection.settings) != ["general light"] { fail("main", "settings view", "after a click: \(grounds(MainSection.settings))") }
        // The arrows stay in the settings' rows.
        key("\u{F700}", 126, [.numericPad, .function])
        await pause(0.3)
        if main.model.section?.pane == nil { fail("main", "settings view", "Up left the settings for \(String(describing: main.model.section))") }
        key("\u{F701}", 125, [.numericPad, .function])
        await pause(0.3)
        if grounds(MainSection.settings) != ["dictation strong"] { fail("main", "settings view", "after an arrow key: \(grounds(MainSection.settings))") }
        // Back: the button, Esc and ⌘[ each go to History, shown before.
        for way in ["button", "Esc", "⌘["] {
            // The button from Dictionary, so back is not just the default section.
            let before: MainSection = way == "button" ? .dictionary : .history
            main.model.section = before
            await pause(0.4)
            main.model.section = .languages
            await pause(0.6)
            switch way {
            case "button":
                if let back = UIProbe.frames["main.back.frame"]?["back"] {
                    click(window, at: NSPoint(x: back.midX, y: window.frame.height - back.midY))
                }
            case "Esc":
                window.makeFirstResponder(window.contentView)
                key("\u{1B}", 53)
            default:
                key("[", 33, .command)
            }
            await pause(0.6)
            if main.model.section != before {
                fail("main", "settings view", "back by \(way) showed \(String(describing: main.model.section)), expected \(before.rawValue)")
            }
        }
        // Esc in a typed search clears it first and stays.
        main.model.section = .general
        await pause(0.5)
        main.model.searchQuery = "sound"
        await pause(0.3)
        if let field = views(of: NSTextField.self, in: window.contentView).first(where: { $0.isEditable }) {
            window.makeFirstResponder(field)
            await pause(0.2)
            key("\u{1B}", 53)
            await pause(0.4)
            if !main.model.searchQuery.isEmpty || main.model.section?.pane == nil {
                fail("main", "settings view", "Esc in the search: query \"\(main.model.searchQuery)\", section \(String(describing: main.model.section))")
            }
        }
        main.model.section = .history
        await pause(0.5)
    }

    /// The sidebar rows with a ground, each "<section> <light or strong>" (#214, D-109).
    private static func grounds(_ sections: [MainSection]) -> [String] {
        sections.compactMap { section in
            UIProbe.values["main.section.ground.\(section.rawValue)"].flatMap { $0 == "none" ? nil : "\(section.rawValue) \($0)" }
        }
    }

    /// The Statistics page as the design system draws it (#203, D-102): the period in the header, four tiles in one row
    /// at the window's size and two by two at its smallest, each with its symbol and context line, the activity grid as
    /// wide as its card (#227, D-126), and nothing wider than the page.
    private static func checkStatisticsLayout(controller: HostingWindowController<MainWindowView>) async {
        guard let window = controller.window else { return }
        func check(_ size: String, tiles expected: String) {
            // The control stays while the window changes size, so it is looked for once.
            if size == "default", UIProbe.seen["stats.periodControl"]?.contains(StatsPeriod.week.rawValue) != true {
                fail("main", "statistics", "\(size): no period control in the header: \(UIProbe.seen["stats.periodControl"] ?? [])")
            }
            if UIProbe.seen["stats.tiles"]?.contains(expected) != true {
                fail("main", "statistics", "\(size): the tiles are laid out as \(UIProbe.seen["stats.tiles"] ?? []), expected \(expected)")
            }
            if UIProbe.count("stats.tile") != 4 { fail("main", "statistics", "\(size): \(UIProbe.count("stats.tile")) tiles, expected 4") }
            for id in ["words", "saved", "speed", "days"] {
                let context = UIProbe.values["stats.tile.context.\(id)"] ?? ""
                if context.isEmpty || ["inf", "nan"].contains(where: context.lowercased().contains) {
                    fail("main", "statistics", "\(size): the \(id) tile's context line is \"\(context)\"")
                }
            }
            guard let page = UIProbe.frames[StatisticsPane.identifier]?["content"] else {
                fail("main", "statistics", "\(size): no page frame")
                return
            }
            var parts = UIProbe.frames["stats.tile.frame"] ?? [:]
            if let bars = UIProbe.frames["stats.bars"]?["chart"] { parts["bars"] = bars }
            if let grid = UIProbe.frames["stats.heatmap"]?["grid"] { parts["heatmap"] = grid }
            if parts.count != 6 { fail("main", "statistics", "\(size): measured \(parts.keys.sorted()), expected the tiles, bars and heatmap") }
            // The page itself never wider than the window's content beside the sidebar.
            if page.maxX > window.contentLayoutRect.width + 0.5 {
                fail("main", "statistics", String(format: "%@: the page reaches %.0f, past the window's %.0f", size, page.maxX,
                                                  window.contentLayoutRect.width))
            }
            // Each tile with its accent symbol (#227, D-126).
            for id in ["words", "saved", "speed", "days"] where (UIProbe.values["stats.tile.symbol.\(id)"] ?? "").isEmpty {
                fail("main", "statistics", "\(size): the \(id) tile has no symbol")
            }
            // The activity grid fills its card's inner width, or stands centered in it at its largest squares (#227, D-126).
            if let grid = parts["heatmap"] {
                // The card's inner part: the page's margins and the card's padding (`StatisticsPane.card`, `DesignScale.l`).
                let inner = page.insetBy(dx: DesignScale.pageMargin + DesignScale.l, dy: 0)
                let filled = abs(grid.width - inner.width) <= 1
                let centered = grid.width < inner.width && abs(grid.midX - inner.midX) <= 1
                    && grid.width >= 53 * HeatmapView.largestCell
                if !(filled || centered) {
                    fail("main", "statistics", String(format: "%@: the activity grid is %.0f to %.0f in a card of %.0f to %.0f",
                                                      size, grid.minX, grid.maxX, inner.minX, inner.maxX))
                }
            }
            for (name, frame) in parts where frame.maxX > page.maxX + 0.5 || frame.minX < page.minX - 0.5 {
                fail("main", "statistics", String(format: "%@: the %@ reach %.0f to %.0f, past the page's %.0f to %.0f",
                                                  size, name, frame.minX, frame.maxX, page.minX, page.maxX))
            }
        }
        check("default", tiles: "row")
        let frame = window.frame
        UIProbe.reset()
        window.setContentSize(window.contentMinSize)
        await pause(0.8)
        check("smallest", tiles: "grid")
        await checkHeaderLine(Self.views(of: NSScrollView.self, in: window.contentView)
            .filter { ($0.documentView?.frame.height ?? 0) > $0.frame.height + 1 }.max { $0.frame.height < $1.frame.height }, "main", "statistics")
        window.setFrame(frame, display: true)
        await pause(0.5)
    }

    /// The words per day follow the pointer at once, as the heatmap (#184): with a year of statistics each move to
    /// another bar updates the line under them within one frame (P99); every point maps to its bar (#203).
    private static func checkBarsHover() async {
        let stats = PreviewRenderer.yearOfStats()
        let bars = stats.wordBars(in: .year)
        guard bars.count == 365 else {
            fail("main", "statistics", "the sample year has \(bars.count) bars")
            return
        }
        let window = StagedWindow(contentRect: NSRect(x: 0, y: 0, width: 560, height: 160), styleMask: [.borderless],
                                  backing: .buffered, defer: false)
        let hosting = NSHostingView(rootView: WordBarsView(bars: bars))
        window.isReleasedWhenClosed = false
        window.contentView = hosting
        DemoMode.keepAlive.append(window)
        hosting.layoutSubtreeIfNeeded()
        hosting.display()
        await pause(0.2)
        var times: [Double] = []
        var followed = 0
        let warmUp = 20, measured = 300
        for step in 0..<(warmUp + measured) {
            let bar = bars[(step * 37) % bars.count]
            let start = ProcessInfo.processInfo.systemUptime
            hosting.rootView = WordBarsView(bars: bars, previewHoveredBar: bar.date)
            hosting.layoutSubtreeIfNeeded()
            hosting.display()
            guard step >= warmUp else { continue }
            times.append((ProcessInfo.processInfo.systemUptime - start) * 1000)
            if UIProbe.values["stats.bars.hovered"] == WordBarsView.description(of: bar, weekly: false),
               UIProbe.values["stats.bars.marked"] == String((step * 37) % bars.count) { followed += 1 }
        }
        if followed < measured {
            fail("main", "statistics", "the line under the bars and the marked bar showed the day pointed at \(followed) of \(measured) times")
        }
        for (x, expected) in [(0.0, 0), (1.5, 0), (560.0 / 365 * 100 + 0.1, 100), (559.9, 364)] {
            if WordBarsView.index(at: x, width: 560, count: 365) != expected {
                fail("main", "statistics", "the point \(x) was not taken for bar \(expected)")
            }
        }
        let p99 = times.sorted()[min(times.count - 1, Int(Double(times.count) * 0.99))]
        if p99 > 16 { fail("main", "statistics", String(format: "pointing at another bar took %.1f ms (P99), expected at most 16", p99)) }
        window.close()
    }

    /// Without a dictation: only the empty text, with the period control and Reset disabled (#203).
    private static func checkStatisticsEmpty() async {
        let defaults = ThrowawayDefaults.make(prefix: "murmeli.check.stats.empty")
        let settings = AppSettings(defaults: defaults)
        let stats = StatsStore(defaults: defaults)
        let controller = HostingWindowController(title: String(localized: "Statistics"), size: NSSize(width: 640, height: 480),
                                                 minimumSize: NSSize(width: 480, height: 360)) {
            StatisticsPane(settings: settings, stats: stats)
        }
        DemoMode.keepAlive.append(controller)
        UIProbe.reset()
        controller.show(activating: false)
        await pause(0.8)
        if UIProbe.count("stats.empty.page") != 1 { fail("main", "statistics empty", "the empty text did not appear") }
        if UIProbe.count("stats.tile") != 0 || UIProbe.count("stats.journey") != 0 {
            fail("main", "statistics empty", "tiles or the day with Murmeli appeared without a dictation")
        }
        if UIProbe.seen["stats.reset"] != ["disabled"] { fail("main", "statistics empty", "Reset is \(UIProbe.seen["stats.reset"] ?? [])") }
        if UIProbe.seen["stats.periodControl"] != ["disabled"] {
            fail("main", "statistics empty", "the period control is \(UIProbe.seen["stats.periodControl"] ?? [])")
        }
        controller.close()
    }

    /// The heatmap follows the pointer at once: with a year of statistics, each move to another day updates the line
    /// under it, and the slowest 1 % of updates take at most 16 ms, one frame (#184).
    private static func checkHeatmapHover() async {
        let heatmap = StatsHeatmap(stats: PreviewRenderer.yearOfStats())
        let days = heatmap.columns.flatMap { $0 }.compactMap { $0 }
        guard days.count > 300 else {
            fail("main", "statistics", "the sample heatmap has only \(days.count) days")
            return
        }
        // As wide as the activity card of a wide window, so the timing covers the larger squares (#227).
        let window = StagedWindow(contentRect: NSRect(x: 0, y: 0, width: 960, height: 260), styleMask: [.borderless],
                              backing: .buffered, defer: false)
        let hosting = NSHostingView(rootView: HeatmapView(heatmap: heatmap, previewHoveredDay: nil, width: 709))
        window.isReleasedWhenClosed = false
        window.contentView = hosting
        DemoMode.keepAlive.append(window)
        hosting.layoutSubtreeIfNeeded()
        hosting.display()
        await pause(0.2)
        var times: [Double] = []
        var followed = 0
        // 20 moves to warm up, then 300 measured, so one hiccup of a busy Mac isn't the P99 on its own.
        let warmUp = 20, measured = 300
        for step in 0..<(warmUp + measured) {
            let day = days[(step * 37) % days.count]
            let start = ProcessInfo.processInfo.systemUptime
            hosting.rootView = HeatmapView(heatmap: heatmap, previewHoveredDay: day.date, width: 709)
            hosting.layoutSubtreeIfNeeded()
            hosting.display()
            guard step >= warmUp else { continue }
            times.append((ProcessInfo.processInfo.systemUptime - start) * 1000)
            if UIProbe.values["stats.hovered"] == HeatmapView.description(of: day) { followed += 1 }
        }
        if followed < measured {
            fail("main", "statistics", "the line under the heatmap showed the day pointed at \(followed) of \(measured) times")
        }
        // The pointer's square at the widths of the smallest window, the default and a wide one, and past the largest
        // squares (#227, D-126): every point inside a square maps to that square, every gap to the square before it.
        for width in [500.0, 547, 709, 1_400] {
            let size = HeatmapView.size(for: width, columns: heatmap.columns.count)
            let grid = CGFloat(heatmap.columns.count) * size.step - size.gap
            // Filling the width, within 1 pt, until the squares reach 16 pt; then 16 pt.
            if size.cell > HeatmapView.largestCell + 0.01 || (size.cell < HeatmapView.largestCell && abs(grid - width) > 1) {
                fail("main", "statistics", String(format: "at %.0f pt the grid is %.1f pt wide with %.1f pt squares", width, grid, size.cell))
            }
            for column in [0, 1, 26, heatmap.columns.count - 1] {
                for row in 0..<7 where heatmap.columns[column][row] != nil {
                    for part in [0.0, 0.5, 0.99] {
                        let offset = size.cell * part
                        let point = CGPoint(x: CGFloat(column) * size.step + offset, y: CGFloat(row) * size.step + offset)
                        if HeatmapView.cell(at: point, in: heatmap, step: size.step) != HeatmapView.Cell(column: column, row: row) {
                            fail("main", "statistics", "at \(width) pt the point \(point) was not taken for column \(column), row \(row)")
                        }
                    }
                    // In the gap after the square.
                    let gap = CGPoint(x: CGFloat(column) * size.step + size.cell + size.gap * 0.9, y: CGFloat(row) * size.step + 1)
                    if HeatmapView.cell(at: gap, in: heatmap, step: size.step) != HeatmapView.Cell(column: column, row: row) {
                        fail("main", "statistics", "at \(width) pt the gap \(gap) was not taken for column \(column), row \(row)")
                    }
                }
            }
        }
        // At the default window the squares are larger than the 7 pt before (#227).
        if HeatmapView.size(for: 547, columns: heatmap.columns.count).cell <= 7 {
            fail("main", "statistics", "the squares at the default size are not larger than 7 pt")
        }
        let p99 = times.sorted()[min(times.count - 1, Int(Double(times.count) * 0.99))]
        if p99 > 16 { fail("main", "statistics", String(format: "pointing at another day took %.1f ms (P99), expected at most 16", p99)) }
        // Resizing the window resizes the grid at once: every width step from the smallest card to past the largest squares
        // is laid out and drawn within one frame (P99, #227, D-126).
        var resizes: [Double] = []
        for step in 0..<200 {
            let width = 500 + CGFloat(step % 100) * 4.5
            let start = ProcessInfo.processInfo.systemUptime
            hosting.rootView = HeatmapView(heatmap: heatmap, previewHoveredDay: nil, width: width)
            hosting.layoutSubtreeIfNeeded()
            hosting.display()
            if step >= 20 { resizes.append((ProcessInfo.processInfo.systemUptime - start) * 1000) }
        }
        let resizeP99 = resizes.sorted()[min(resizes.count - 1, Int(Double(resizes.count) * 0.99))]
        if resizeP99 > 16 {
            fail("main", "statistics", String(format: "resizing the activity grid took %.1f ms (P99), expected at most 16", resizeP99))
        }
        window.close()
    }

    /// The scroll views inside a settings page that can scroll by themselves: more content than they show. macOS 14's
    /// grouped form is a scroll view as tall as its content, which never scrolls.
    private static func innerScrollViews(in page: PaneScrollView) -> [NSScrollView] {
        func all(_ view: NSView) -> [NSScrollView] {
            view.subviews.flatMap { sub in ((sub as? NSScrollView).map { [$0] } ?? []) + all(sub) }
        }
        return (page.documentView.map(all) ?? []).filter { scroll in
            (scroll.documentView?.frame.height ?? 0) > scroll.contentView.bounds.height + 1
        }
    }

    /// One mouse wheel step down at a point in the window, sent through the window as a real wheel event is. An
    /// event made this way has no window, so its location is read as is: it is set to the point in the window.
    private static func scrollWheel(_ window: NSWindow, at point: NSPoint) {
        guard let cg = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: -60, wheel2: 0, wheel3: 0)
        else { return }
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        cg.location = CGPoint(x: point.x, y: primaryHeight - point.y)
        cg.setIntegerValueField(.mouseEventWindowUnderMousePointer, value: Int64(window.windowNumber))
        cg.setIntegerValueField(.mouseEventWindowUnderMousePointerThatCanHandleThisEvent, value: Int64(window.windowNumber))
        if let event = NSEvent(cgEvent: cg) { window.sendEvent(event) }
    }

    static func click(_ window: NSWindow, at point: NSPoint) {
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            if let event = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                              windowNumber: window.windowNumber, context: nil, eventNumber: 0,
                                              clickCount: 1, pressure: type == .leftMouseDown ? 1 : 0) {
                window.sendEvent(event)
            }
        }
    }

    private static func popoverShown() -> Bool {
        NSApp.windows.contains { $0.isVisible && String(describing: type(of: $0)).contains("Popover") }
    }

    /// The settings of each pane that show the Beta tag, by their info button's topic or their own name (D-49, #267).
    private static func betaTopics(of pane: SettingsWindowController.Pane) -> Set<String> {
        switch pane {
        case .dictation: return [HelpTopic.wordsOnScreen.rawValue]
        case .rewriting: return [HelpTopic.rewriting.rawValue]
        case .general: return MeetingController.canNoticeCalls ? ["offerMeetings", "stopMeetings"] : ["stopMeetings"]
        default: return []
        }
    }

    private static func helpTopics(of pane: SettingsWindowController.Pane) -> Set<HelpTopic> {
        switch pane {
        case .general: return [.murmeliFolder, .fillers]
        case .languages: return [.languages, .translation, .readAloud, .speechModel]
        case .dictation: return [.shortcuts, .wordsOnScreen, .corrections]
        case .rewriting: return [.rewriting, .appStyles, .websites, .voiceNotes]
        case .about: return []
        }
    }

    /// The style pickers in Settings → Rewriting show their whole title in every row (#55): as shown, after changing a style
    /// and after adding and removing a rule; then the lists themselves.
    private static func checkRewritingStyles(settings: AppSettings, defaults: UserDefaults,
                                             makePane: @escaping (SettingsWindowController.Pane) -> AnyView) async {
        let controller = SettingsWindowController(makePane: makePane)
        DemoMode.keepAlive.append(controller)
        let wasOn = settings.rewriteByApp
        settings.rewriteByApp = true
        defer { settings.rewriteByApp = wasOn }
        UIProbe.reset()
        controller.show(.rewriting, activating: false)
        await pause(0.7)
        func measure(_ moment: String) {
            guard let page = controller.shownPage else { return fail("settings", "rewriting styles", "no page") }
            let popups = descendants(of: page).compactMap { $0 as? NSPopUpButton }.filter { !$0.isHidden }
            // A picker per rule and the voice notes' one.
            let expected = settings.appTemplates.count + settings.websiteTemplates.count + 1
            if popups.count != expected { fail("settings", "rewriting styles", "\(popups.count) style pickers \(moment), expected \(expected)") }
            for popup in popups {
                // The surface under the button draws the title (#213): its font, and the room it leaves beside its arrow.
                let title = popup.titleOfSelectedItem ?? "?"
                UICheck.labelFailures([title: LookPopUpFace.titleWidth(title)], columnWidth: LookPopUpFace.titleRoom(in: popup.bounds.width))
                    .forEach { fail("settings", "rewriting style \(moment)", $0) }
            }
        }
        // The steps below change the demo's samples, of which it has seven apps and two websites.
        guard settings.appTemplates.count >= 3, !settings.websiteTemplates.isEmpty else {
            fail("settings", "rewriting styles", "\(settings.appTemplates.count) sample apps, \(settings.websiteTemplates.count) websites")
            controller.window?.close()
            return
        }
        measure("as shown")
        settings.appTemplates[0].style = .short
        settings.appTemplates[2].style = .informal
        settings.websiteTemplates[0].style = .short
        await pause(0.4)
        measure("after changing a style")
        settings.appTemplates.append(AppTemplate(bundleID: "com.apple.TextEdit", appName: "TextEdit", style: .formal))
        settings.websiteTemplates = WebsiteTemplates.adding(WebsiteTemplate(host: "example.org", style: .informal),
                                                            to: settings.websiteTemplates)
        await pause(0.4)
        measure("after adding rules")
        settings.appTemplates.remove(at: 1)
        settings.websiteTemplates.removeAll { $0.host == "example.org" }
        await pause(0.4)
        measure("after removing rules")
        await checkRewritingLists(settings: settings, controller: controller)
        controller.window?.close()
    }

    /// The lists inside the settings (#215, D-112): as tall as their entries with the page scrolling, a new entry in view, a
    /// website added in place, removed with the Delete key, one line when empty, and off while rewriting is off.
    private static func checkRewritingLists(settings: AppSettings, controller: SettingsWindowController) async {
        guard let window = controller.window, let page = controller.shownPage else { return fail("settings", "lists", "no page") }
        guard let addApp = RewritingPaneHooks.addApp, let addWebsite = RewritingPaneHooks.addWebsite else {
            return fail("settings", "lists", "the pane's add steps are not there")
        }
        let apps = settings.appTemplates, websites = settings.websiteTemplates
        defer {
            settings.appTemplates = apps
            settings.websiteTemplates = websites
        }
        // In the page's own coordinates: the window's follow a scroll only now and then (#157).
        func inView(_ name: String) -> Bool {
            guard let frame = UIProbe.frames["list.row.page"]?[name] else { return false }
            let shown = page.contentView.bounds
            return frame.minY >= shown.minY - 1 && frame.maxY <= shown.maxY + 1
        }
        // With 30 apps no list scrolls by itself and the page holds every row (AC12).
        settings.appTemplates = (1...30).map { AppTemplate(bundleID: "com.example.app\($0)", appName: "App \($0)", style: .formal) }
        await pause(0.5)
        if !innerScrollViews(in: page).isEmpty { fail("settings", "lists", "\(innerScrollViews(in: page).count) lists scroll inside the page") }
        if !page.scrolls || (page.documentView?.frame.height ?? 0) + 1 < controller.shownPageHeight {
            fail("settings", "lists", "the page does not hold 30 rows")
        }
        // Add app offers neither password apps nor Murmeli (AC18): it filters by the same rule as a rule's check.
        let offered = await InstalledApps.load()
        if let refused = offered.first(where: { !AppTemplates.mayRewrite(bundleID: $0.bundleID, ownBundleID: Bundle.main.bundleIdentifier) }) {
            fail("settings", "lists", "Add app offers \(refused.bundleID)")
        }
        if offered.isEmpty { fail("settings", "lists", "Add app offers no app") }
        // An app added through the pane, here one that sorts last, comes into view (AC14).
        page.scrollToTop()
        addApp("com.example.zzz", "Zzz Example")
        await pause(1.2)
        if !settings.appTemplates.contains(where: { $0.bundleID == "com.example.zzz" }) || !inView("Zzz Example") {
            fail("settings", "lists", "the added app is not in view (\(String(describing: UIProbe.frames["list.row"]?["Zzz Example"])))")
        }
        settings.appTemplates = apps
        await pause(0.4)
        // A website in place: refused while invalid or already there, saved when valid, dropped with Esc (AC14, AC15).
        func field() -> NSTextView? {
            guard let editor = window.firstResponder as? NSTextView, let view = editor.delegate as? NSView,
                  view.isDescendant(of: page) else { return nil }
            return editor
        }
        func enter(_ text: String, _ selector: Selector = #selector(NSResponder.insertNewline(_:))) async {
            guard let editor = field() else {
                return fail("settings", "lists", "no focused address field to type \"\(text)\" into (\(String(describing: window.firstResponder)))")
            }
            editor.selectAll(nil)
            editor.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
            await pause(0.2)
            editor.doCommand(by: selector)
            await pause(0.5)
        }
        UIProbe.reset()
        addWebsite()
        await pause(1)
        if field() == nil { fail("settings", "lists", "Add website didn't put a focused address row in the list") }
        if let view = field()?.delegate as? NSView, view.visibleRect.height < view.bounds.height - 1 {
            fail("settings", "lists", "the new website's field is not in view")
        }
        if window.attachedSheet != nil { fail("settings", "lists", "adding a website opened a sheet") }
        for text in ["not an address", websites.first?.host ?? ""] {
            UIProbe.reset()
            await enter(text)
            if settings.websiteTemplates != websites || UIProbe.count("rewriting.websiteError") != 1 || field()?.string != text {
                fail("settings", "lists", "\"\(text)\" was saved, not refused or not kept")
            }
        }
        await enter("https://example.net/page")
        if !settings.websiteTemplates.contains(where: { $0.host == "example.net" }) || !inView("example.net") {
            fail("settings", "lists", "the new website was not saved or is not in view")
        }
        addWebsite()
        await pause(1)
        await enter("half typed", #selector(NSResponder.cancelOperation(_:)))
        if field() != nil || settings.websiteTemplates.count != websites.count + 1 { fail("settings", "lists", "Esc didn't drop the new website row") }
        // The Delete key removes the row that was clicked (AC16).
        if !inView("example.net") { fail("settings", "lists", "example.net has no row in view to click") }
        if let point = rowPoint("example.net", in: page) {
            let withNew = settings.websiteTemplates
            // As a click in the window in front: a window that isn't key gives no row the focus.
            await clickInFront(window, at: point)
            pressDelete(window)
            await pause(0.4)
            if settings.websiteTemplates != websites { fail("settings", "lists", "the Delete key did not remove the clicked website") }
            // Undo in the message and ⌘Z bring it back in its place (#216, D-114).
            if UndoHooks.latest?.shown?.hasUndo != true { fail("settings", "lists", "no message with Undo after a website was removed") }
            UndoHooks.latest?.undoShown()
            await pause(0.4)
            if settings.websiteTemplates != withNew { fail("settings", "lists", "Undo did not bring the website back in its place") }
            await clickInFront(window, at: point)
            pressDelete(window)
            await pause(0.4)
            window.undoManager?.undo()
            await pause(0.4)
            if settings.websiteTemplates != withNew { fail("settings", "lists", "⌘Z did not bring the website back") }
            settings.websiteTemplates = websites
            await pause(0.3)
        }
        // Empty: one line that says what an entry does (AC12).
        UIProbe.reset()
        settings.websiteTemplates = []
        await pause(0.5)
        if UIProbe.count("list.empty") != 1 { fail("settings", "lists", "no line in the empty websites box") }
        settings.websiteTemplates = websites
        // Off with rewriting, the style can be read but not changed, and a click and the Delete key remove nothing (AC17).
        settings.rewriteByApp = false
        await pause(0.5)
        if descendants(of: page).compactMap({ $0 as? NSPopUpButton }).contains(where: \.isEnabled) {
            fail("settings", "lists", "a style can be changed while rewriting is off")
        }
        if let host = websites.first?.host, let point = rowPoint(host, in: page) {
            await clickInFront(window, at: point)
            pressDelete(window)
            await pause(0.4)
            if settings.websiteTemplates != websites { fail("settings", "lists", "the Delete key removed a website while rewriting is off") }
        }
        settings.rewriteByApp = true
        await pause(0.3)
    }

    /// A point on a list row's name in the window, from where the row is on its page: 40 pt in, past the icon.
    private static func rowPoint(_ name: String, in page: PaneScrollView) -> NSPoint? {
        guard let frame = UIProbe.frames["list.row.page"]?[name], let document = page.documentView else { return nil }
        return document.convert(NSPoint(x: frame.minX + 60, y: frame.midY), to: nil)
    }

    /// The Delete key, sent to the window's first responder.
    static func pressDelete(_ window: NSWindow) {
        if let key = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                                      context: nil, characters: "\u{7F}", charactersIgnoringModifiers: "\u{7F}", isARepeat: false, keyCode: 51) {
            window.sendEvent(key)
        }
    }

    private static func descendants(of view: NSView) -> [NSView] {
        view.subviews + view.subviews.flatMap(descendants(of:))
    }

    /// The longest a switch may hold the main thread (#59): a page built the first time took about 60 ms on the
    /// owner's Mac (2026-12-11); the limit leaves room for a busy Mac and still fails a stall.
    private static let switchBlockLimitMs = 400.0

    /// Switching pages (#157, D-70): the window keeps its frame, each page starts at its top, also after a quick
    /// second click and after scrolling a page down and coming back to it.
    private static func checkSwitching(settings: AppSettings, defaults: UserDefaults,
                                       makePane: @escaping (SettingsWindowController.Pane) -> AnyView) async {
        let controller = SettingsWindowController(makePane: makePane)
        DemoMode.keepAlive.append(controller)
        controller.show(.general, activating: false)
        await pause(0.7)
        guard let window = controller.window else {
            fail("settings", "switching", "no window")
            return
        }
        let frame = window.frame
        // Scrolled down in Rewriting, a long page, then away and back: it starts at its top again.
        controller.show(.rewriting, activating: false)
        await pause(0.4)
        if let page = controller.shownPage, page.scrolls {
            page.contentView.scroll(to: NSPoint(x: 0, y: 200))
            page.reflectScrolledClipView(page.contentView)
        }
        let steps: [(SettingsWindowController.Pane, Double)] = [
            (.dictation, 0.4), (.languages, 0.4), (.about, 0.4), (.languages, 0.4), (.rewriting, 0.4),
            (.dictation, 0.4), (.general, 0.4),
        ]
        for (pane, wait) in steps {
            // Showing a page holds the main thread while SwiftUI builds it the first time (#59); a stall fails.
            let started = CACurrentMediaTime()
            controller.show(pane, activating: false)
            let blockedMs = (CACurrentMediaTime() - started) * 1000
            if blockedMs > Self.switchBlockLimitMs {
                fail("settings", "switch to \(pane.rawValue)", String(format: "showing the page held the main thread %.0f ms, expected at most %.0f", blockedMs, Self.switchBlockLimitMs))
            }
            await pause(wait)
            UICheck.switchFailures(before: frame, after: window.frame, atTop: controller.shownPage?.isAtTop ?? false)
                .forEach { fail("settings", "switch to \(pane.rawValue)", $0) }
            // The page's scroll area holds the whole page, also after it changed (see the growing check below).
            if let page = controller.shownPage, let document = page.documentView,
               document.frame.height + 1 < controller.shownPageHeight {
                fail("settings", "switch to \(pane.rawValue)", String(format: "page cut off: %.0f pt of %.0f shown", document.frame.height, controller.shownPageHeight))
            }
            if controller.selectedPane != pane {
                fail("settings", "switch to \(pane.rawValue)", "sidebar shows \(controller.selectedPane?.rawValue ?? "none") selected")
            }
        }
        // A page that grows while shown: Languages with three more languages keeps all of it in its scroll area.
        controller.show(.languages, activating: false)
        await pause(0.4)
        let before = settings.spokenLanguages
        settings.spokenLanguages = before + ["fr", "it", "es"].filter { !before.contains($0) }
        await pause(0.6)
        if let page = controller.shownPage, let document = page.documentView {
            let needed = controller.shownPageHeight
            if document.frame.height + 1 < needed {
                fail("settings", "growing page", String(format: "Languages cut off after adding languages: %.0f pt of %.0f", document.frame.height, needed))
            }
        } else {
            fail("settings", "growing page", "no page shown")
        }
        // German's spelling, named by country (#235): each choice shown whole when chosen, also at the window's smallest size.
        let wide = controller.window?.frame
        if let window = controller.window { window.setContentSize(window.contentMinSize) }
        for code in ["de", SpeechLanguages.swissGerman] {
            settings.spokenLanguages = [code, "en"]
            await pause(0.5)
            let spellings = [String(localized: "Germany, Austria: ß, 30.000"), String(localized: "Switzerland: ss, 30'000")]
            guard let page = controller.shownPage,
                  let popup = descendants(of: page).compactMap({ $0 as? NSPopUpButton })
                    .first(where: { spellings.contains($0.titleOfSelectedItem ?? "") }) else {
                fail("settings", "spelling", "no spelling choice for \(code)")
                continue
            }
            let title = popup.titleOfSelectedItem ?? ""
            if popup.itemTitles != spellings { fail("settings", "spelling", "the choices are \(popup.itemTitles)") }
            UICheck.labelFailures([title: LookPopUpFace.titleWidth(title)], columnWidth: LookPopUpFace.titleRoom(in: popup.bounds.width))
                .forEach { fail("settings", "spelling", $0) }
            // The pop-up keeps its width, so the row must still fit the page.
            let frame = popup.convert(popup.bounds, to: page)
            if frame.maxX > page.bounds.maxX - DesignScale.m || frame.minX < page.bounds.minX {
                fail("settings", "spelling", "the spelling choice leaves the page: \(frame) in \(page.bounds)")
            }
        }
        if let wide { controller.window?.setFrame(wide, display: false) }
        await pause(0.3)
        // A clicked language goes with the Delete key, the last one stays: an empty list means every language (#215, AC16).
        // The frames are read once: the second step's list is the one the first left, which records no frame again.
        UIProbe.reset()
        for (languages, remove, left) in [(["en", "fr"], "fr", ["en"]), (["en"], "en", ["en"])] {
            settings.spokenLanguages = languages
            controller.shownPage?.scrollToTop()
            await pause(0.6)
            guard let window = controller.window, let page = controller.shownPage,
                  let point = rowPoint(LanguagesPane.name(of: remove), in: page) else {
                fail("settings", "languages", "\(remove) has no row to click")
                continue
            }
            await clickInFront(window, at: point)
            pressDelete(window)
            await pause(0.4)
            if settings.spokenLanguages != left {
                fail("settings", "languages", "Delete on \(remove) in \(languages) left \(settings.spokenLanguages), expected \(left)")
            }
            // Undo brings the language back in its place (#216, D-114).
            if languages != left {
                UndoHooks.latest?.undoShown()
                await pause(0.4)
                if settings.spokenLanguages != languages { fail("settings", "languages", "Undo did not bring \(remove) back in its place") }
            }
        }
        settings.spokenLanguages = before
        await pause(0.3)
        controller.window?.close()
    }

    // MARK: - Permissions (D-19)

    private static func checkPermissions(settings: AppSettings, defaults: UserDefaults) async {
        for granted in [false, true] {
            UIProbe.reset()
            let permissions = Permissions(preview: granted ? .authorized : .notDetermined, accessibility: granted)
            let controller = SettingsWindowController { _ in
                AnyView(GeneralPane(settings: settings, permissions: permissions))
            }
            DemoMode.keepAlive.append(contentsOf: [permissions, controller] as [AnyObject])
            controller.show(.general, activating: false)
            await pause(0.7)
            let shown = UIProbe.count("permissions.allowed"), requested = UIProbe.count("permissions.allow")
            if UIProbe.count("look.main") != (granted ? 0 : 1) {
                fail("settings", "permissions", "\(UIProbe.count("look.main")) main buttons, expected \(granted ? 0 : 1)")
            }
            if granted ? (shown != 2 || requested != 0) : (shown != 0 || requested != 2) {
                fail("settings", "permissions", "\(granted ? "allowed" : "not allowed"): "
                     + "expected \(granted ? 2 : 0) × \"Allowed\" and \(granted ? 0 : 2) × \"Allow…\", "
                     + "found \(shown) and \(requested)")
            }
            controller.window?.close()
        }

        // An open settings window comes back to the front after the grant; a closed one stays closed.
        let permissions = Permissions(preview: .authorized, accessibility: false)
        let controller = SettingsWindowController { _ in
            AnyView(GeneralPane(settings: settings, permissions: permissions))
        }
        permissions.onAccessibilityGranted = { controller.accessibilityWasGranted() }
        DemoMode.keepAlive.append(contentsOf: [permissions, controller] as [AnyObject])
        controller.show(.general, activating: false)
        await pause(0.5)
        // Behind another window of the app first, as when System Settings was in front: the grant must
        // bring it back in front of that window.
        let other = StagedWindow(contentRect: NSRect(x: 0, y: 0, width: 120, height: 80), styleMask: [.borderless],
                             backing: .buffered, defer: false)
        other.isReleasedWhenClosed = false
        other.orderFrontRegardless()
        controller.window?.order(.below, relativeTo: other.windowNumber)
        DemoMode.keepAlive.append(other)
        await pause(0.2)
        if NSApp.orderedWindows.first(where: { $0.isVisible }) === controller.window {
            fail("settings", "accessibility grant", "could not put the window behind another one before the grant")
        }
        let asked = WindowStage.activationsAsked
        permissions.simulateAccessibilityGrant()
        await pause(0.5)
        // The app asks to come to the front, as after a real grant; on the stage that is only counted (#190).
        if WindowStage.activationsAsked != asked + 1 {
            fail("settings", "accessibility grant", "asked to activate \(WindowStage.activationsAsked - asked) times, expected once")
        }
        if let window = controller.window {
            if !window.isVisible { fail("settings", "accessibility grant", "window not visible after the grant") }
            if !window.isOnActiveSpace { fail("settings", "accessibility grant", "window not on the current desktop") }
            if NSApp.orderedWindows.first(where: { $0.isVisible }) !== window {
                fail("settings", "accessibility grant", "window not in front of the app's windows")
            }
            window.close()
        }
        other.close()
        await pause(0.3)
        let closedPermissions = Permissions(preview: .authorized, accessibility: false)
        closedPermissions.onAccessibilityGranted = { controller.accessibilityWasGranted() }
        DemoMode.keepAlive.append(closedPermissions)
        closedPermissions.simulateAccessibilityGrant()
        await pause(0.4)
        if controller.window?.isVisible == true {
            fail("settings", "accessibility grant", "a closed window opened again")
            controller.window?.close()
        }
    }

    // MARK: - Setup assistant (#125, D-51)

    private static func checkSetup(defaults: UserDefaults,
                                   makePane: @escaping (SettingsWindowController.Pane) -> AnyView) async {
        let settings = AppSettings(defaults: ThrowawayDefaults.make(prefix: "murmeli.check.setup"))
        DemoMode.keepAlive.append(settings)
        // Each window gets its own assistant: a closed window with a shared one would still draw each step.
        var assistant = SetupAssistant()

        func makeWindow(_ permissions: Permissions, _ engine: TranscriptionEngine)
            -> HostingWindowController<SetupAssistantView> {
            assistant = SetupAssistant()
            let assistant = assistant
            let controller = HostingWindowController(title: "Setup", size: SetupAssistantView.size,
                                                     minimumSize: SetupAssistantView.size,
                                                     resizable: false, followsActiveSpace: true, clearTitleBar: true) {
                SetupAssistantView(assistant: assistant, settings: settings, permissions: permissions, engine: engine)
            }
            DemoMode.keepAlive.append(contentsOf: [permissions, engine, assistant, controller] as [AnyObject])
            return controller
        }

        // Every step of the full flow, with the permissions missing and then allowed.
        for granted in [false, true] {
            let permissions = Permissions(preview: granted ? .authorized : .notDetermined, accessibility: granted)
            let engine = TranscriptionEngine()
            engine.showStateForPreview(granted ? .ready : .downloading(0.4))
            let controller = makeWindow(permissions, engine)
            assistant.start(.full)
            // The buttons are measured when the window opens and stay where they are (the window is not resizable).
            var buttonsFrame: CGRect?
            var mainButtons: Set<String> = []
            for step in SetupSteps.full.steps {
                UIProbe.reset()
                // The first step is drawn when the window opens; the others when the assistant moves on.
                if step == SetupSteps.full.steps.first { controller.show(activating: false) } else { assistant.show(step) }
                await pause(0.5)
                let part = "\(step.rawValue) (\(granted ? "allowed" : "not allowed"))"
                if UIProbe.seen["setup.step"] != [step.rawValue] {
                    fail("setup", part, "shows steps \((UIProbe.seen["setup.step"] ?? []).sorted())")
                }
                let isLast = step == SetupSteps.full.steps.last, isFirst = step == SetupSteps.full.steps.first
                if UIProbe.seen[isLast ? "setup.finish" : "setup.continue"] != [step.rawValue]
                    || UIProbe.count(isLast ? "setup.continue" : "setup.finish") != 0 {
                    fail("setup", part, "no \(isLast ? "Finish" : "Continue") button")
                }
                if (UIProbe.seen["setup.back"] == [step.rawValue]) == isFirst {
                    fail("setup", part, isFirst ? "Back on the first step" : "no Back button")
                }
                // The step's text stays above the buttons in every language.
                buttonsFrame = UIProbe.frames["setup.buttons"]?[""] ?? buttonsFrame
                if let content = UIProbe.frames["setup.content"]?[step.rawValue], let buttons = buttonsFrame {
                    // Too much text pushes the whole layout past the fixed window, so the buttons leave it.
                    // Frames count from the window's top edge, title bar included.
                    let height = controller.window?.frame.height ?? SetupAssistantView.size.height
                    if content.maxY > buttons.minY - 14 || content.minY < 0 || buttons.maxY > height {
                        fail("setup", part, String(format: "does not fit: text %.0f–%.0f pt, buttons %.0f–%.0f pt, "
                                                   + "window %.0f pt", content.minY, content.maxY, buttons.minY,
                                                   buttons.maxY, height))
                    }
                } else {
                    fail("setup", part, "step or buttons not measured")
                }
                // The page's ground up to the window's top under a clear title bar, and the step clear of the window's
                // buttons (#239, D-127).
                if let window = controller.window {
                    if !window.styleMask.contains(.fullSizeContentView) || !window.titlebarAppearsTransparent || window.toolbar != nil {
                        fail("setup", part, "the window has an opaque title bar or a toolbar")
                    }
                    let titleBar = window.frame.height - window.contentLayoutRect.height
                    if let content = UIProbe.frames["setup.content"]?[step.rawValue], content.minY < titleBar + DesignScale.xl {
                        fail("setup", part, String(format: "the step starts at %.0f pt, under the title bar's %.0f pt", content.minY, titleBar))
                    }
                }
                if UIProbe.count("setup.ground") != 1 { fail("setup", part, "the page's ground is missing") }
                // Continue stays the same button from step to step, so a step of its own main button would add one.
                mainButtons.formUnion(UIProbe.seen["look.main"] ?? [])
                if mainButtons.count != 1 { fail("setup", part, "\(mainButtons.count) main buttons, expected one") }
                switch step {
                case .microphone, .accessibility:
                    let shown = UIProbe.count("permissions.allowed"), requested = UIProbe.count("permissions.allow")
                    if granted ? (shown != 1 || requested != 0) : (shown != 0 || requested != 1) {
                        fail("setup", part, "expected \(granted ? "\"Allowed\"" : "\"Allow…\""), "
                             + "found \(shown) × \"Allowed\" and \(requested) × \"Allow…\"")
                    }
                case .howToDictate:
                    if UIProbe.count("setup.pill") != 1 { fail("setup", part, "no picture of the pill") }
                    if (UIProbe.count("setup.microphoneMissing") == 1) == granted {
                        fail("setup", part, "the note on the microphone is \(granted ? "shown" : "missing")")
                    }
                    if (UIProbe.count("setup.accessibilityMissing") == 1) == granted {
                        fail("setup", part, "the note on Accessibility is \(granted ? "shown" : "missing")")
                    }
                    if (UIProbe.count("setup.modelNotReady") == 1) == granted {
                        fail("setup", part, "the note on the speech model is \(granted ? "shown" : "missing")")
                    }
                    if UIProbe.count("setup.pushOff") + UIProbe.count("setup.toggleOff") != 0 {
                        fail("setup", part, "a set shortcut reads as off")
                    }
                case .folder:
                    // A check never touches Documents: no folder model, so only the explanation.
                    if UIProbe.count("setup.step") != 1 { fail("setup", part, "the folder step is missing") }
                case .done:
                    if UIProbe.count("setup.learnMore") != 1 { fail("setup", part, "no \"Learn more\" link") }
                case .model:
                    break
                }
                // The window never grows past its size, so it fits a 14-inch screen (600 pt high and more).
                if let window = controller.window, window.frame.height > 600 || window.frame.width > 800 {
                    fail("setup", part, String(format: "window %.0f × %.0f pt", window.frame.width, window.frame.height))
                }
            }
            controller.close()
        }

        // The model step in every state of the speech model.
        let modelPermissions = Permissions(preview: .authorized, accessibility: true)
        let modelEngine = TranscriptionEngine()
        let modelWindow = makeWindow(modelPermissions, modelEngine)
        assistant.show(.model)
        modelWindow.show(activating: false)
        await pause(0.4)
        let states: [(TranscriptionEngine.State, String)] = [
            (.downloading(0.3), "downloading"), (.compiling, "compiling"), (.loading, "loading"),
            (.ready, "ready"), (.failed("check"), "failed"), (.idle, "loading"),
        ]
        for (state, expected) in states {
            UIProbe.reset()
            modelEngine.showStateForPreview(state)
            await pause(0.3)
            if UIProbe.seen["model.status"] != [expected] {
                fail("setup", "model (\(state))", "status shows \((UIProbe.seen["model.status"] ?? []).sorted()), "
                     + "expected \(expected)")
            }
        }
        modelWindow.close()

        // Shortcuts turned off are named as off on "How to dictate".
        settings.pushToTalk = nil
        settings.toggle = nil
        let offWindow = makeWindow(modelPermissions, modelEngine)
        assistant.show(.howToDictate)
        UIProbe.reset()
        offWindow.show(activating: false)
        await pause(0.5)
        if UIProbe.count("setup.pushOff") != 1 || UIProbe.count("setup.toggleOff") != 1 {
            fail("setup", "howToDictate (shortcuts off)", "the turned-off shortcuts are not named")
        }
        offWindow.close()
        settings.pushToTalk = .defaultPushToTalk
        settings.toggle = .defaultToggle

        // Settings → About opens the tutorial: only "How to dictate" and "You're all set".
        let aboutController = SettingsWindowController(makePane: makePane)
        DemoMode.keepAlive.append(aboutController)
        UIProbe.reset()
        aboutController.show(.about, activating: false)
        await pause(0.6)
        if UIProbe.count("about.tutorial") != 1 { fail("settings", "about", "no \"Show tutorial\" button") }
        aboutController.window?.close()
        let tutorialWindow = makeWindow(modelPermissions, modelEngine)
        assistant.onFinish = { tutorialWindow.close() }
        assistant.start(.tutorial)
        var seen: [String] = []
        UIProbe.reset()
        tutorialWindow.show(activating: false)
        for _ in SetupSteps.tutorial.steps {
            await pause(0.4)
            seen += (UIProbe.seen["setup.step"] ?? []).sorted()
            UIProbe.reset()
            assistant.next()
        }
        if seen != ["howToDictate", "done"] { fail("setup", "tutorial", "shows steps \(seen)") }
        await pause(0.3)
        if tutorialWindow.isOpen {
            fail("setup", "tutorial", "Finish did not close the window")
            tutorialWindow.close()
        }
        assistant.onFinish = {}

        // Allowing Accessibility or the microphone in System Settings brings an open assistant back in
        // front (D-19, D-51); a closed one stays closed.
        for grant in ["accessibility", "microphone"] {
            let permissions = grant == "accessibility" ? Permissions(preview: .authorized, accessibility: false)
                                                       : Permissions(preview: .notDetermined, accessibility: true)
            let controller = makeWindow(permissions, modelEngine)
            permissions.onAccessibilityGranted = { controller.bringBackIfOpen() }
            permissions.onMicrophoneGranted = { controller.bringBackIfOpen() }
            assistant.show(grant == "accessibility" ? .accessibility : .microphone)
            controller.show(activating: false)
            await pause(0.4)
            let other = StagedWindow(contentRect: NSRect(x: 0, y: 0, width: 120, height: 80), styleMask: [.borderless],
                                 backing: .buffered, defer: false)
            other.isReleasedWhenClosed = false
            other.orderFrontRegardless()
            controller.window?.order(.below, relativeTo: other.windowNumber)
            DemoMode.keepAlive.append(other)
            await pause(0.2)
            if NSApp.orderedWindows.first(where: { $0.isVisible }) === controller.window {
                fail("setup", "\(grant) grant", "could not put the window behind another one before the grant")
            }
            let asked = WindowStage.activationsAsked
            if grant == "accessibility" { permissions.simulateAccessibilityGrant() }
            else { permissions.simulateMicrophoneGrant() }
            await pause(0.5)
            if WindowStage.activationsAsked != asked + 1 {
                fail("setup", "\(grant) grant", "asked to activate \(WindowStage.activationsAsked - asked) times, expected once")
            }
            if let window = controller.window {
                if !window.isVisible { fail("setup", "\(grant) grant", "window not visible after the grant") }
                if !window.isOnActiveSpace { fail("setup", "\(grant) grant", "window not on the current desktop") }
                if NSApp.orderedWindows.first(where: { $0.isVisible }) !== window {
                    fail("setup", "\(grant) grant", "window not in front of the app's windows")
                }
            } else {
                fail("setup", "\(grant) grant", "no window")
            }
            controller.close()
            other.close()
            await pause(0.3)
            let later = grant == "accessibility" ? Permissions(preview: .authorized, accessibility: false)
                                                 : Permissions(preview: .notDetermined, accessibility: true)
            later.onAccessibilityGranted = { controller.bringBackIfOpen() }
            later.onMicrophoneGranted = { controller.bringBackIfOpen() }
            DemoMode.keepAlive.append(later)
            if grant == "accessibility" { later.simulateAccessibilityGrant() } else { later.simulateMicrophoneGrant() }
            await pause(0.4)
            if controller.isOpen {
                fail("setup", "\(grant) grant", "a closed window opened again")
                controller.close()
            }
        }
    }

    // MARK: - History window

    /// Every row's app icon (#162): the app's own when it is installed, the placeholder otherwise, 24 pt, level with
    /// the first line, and every row's text starting at the same place.
    private static func checkHistoryIcons(_ history: DictationHistory) {
        let seen = UIProbe.seen[HistoryView.iconIdentifier] ?? []
        let icons = UIProbe.frames[HistoryView.iconIdentifier] ?? [:]
        let texts = UIProbe.frames[HistoryView.textIdentifier] ?? [:]
        var textStarts: Set<Int> = []
        for entry in history.entries {
            let id = entry.id.uuidString
            let expected = AppIcons.installedIcon(for: entry.appBundleID) == nil ? "placeholder" : "icon"
            if !seen.contains("\(expected):\(id)") {
                fail("history", "icons", "\(entry.appName ?? "no app"): expected \(expected), shown \(seen.filter { $0.hasSuffix(id) })")
            }
            guard let icon = icons[id], let text = texts[id] else {
                fail("history", "icons", "\(entry.appName ?? "no app"): no icon or text frame")
                continue
            }
            if abs(icon.width - 24) > 0.5 || abs(icon.height - 24) > 0.5 {
                fail("history", "icons", "icon is \(icon.size), expected 24 × 24")
            }
            // Level with the first line: the icon's middle within the first line (about 17 pt tall).
            if icon.midY < text.minY || icon.midY > text.minY + 17 {
                fail("history", "icons", "icon middle \(icon.midY) is not on the first line starting at \(text.minY)")
            }
            textStarts.insert(Int(text.minX.rounded()))
        }
        if textStarts.count > 1 { fail("history", "icons", "row texts start at \(textStarts.sorted())") }
        let mail = history.entries.first { $0.appBundleID == "com.apple.mail" }
        if let mail, !seen.contains("icon:\(mail.id.uuidString)") {
            fail("history", "icons", "Mail's entry has no icon")
        }
    }

    /// The sidebar's search (#181, D-97): every setting is found by its row's title, a click on it opens its page with
    /// the row in view; nothing found says so, and a cleared field shows the sections again.
    private static func checkSettingsSearch(main: DemoMode.SampleMain, controller: HostingWindowController<MainWindowView>) async {
        guard let window = controller.window else { return }
        for item in SettingsItem.allCases where item.isAvailable {
            // From an empty field in the settings' sidebar, where the search is (#197), so every result appears afresh.
            if main.model.section?.pane == nil { main.model.section = .general }
            main.model.searchQuery = ""
            await pause(0.1)
            UIProbe.reset()
            main.model.searchQuery = item.title
            await pause(0.25)
            guard UIProbe.seen["main.search.result"]?.contains(item.rawValue) == true,
                  let frame = UIProbe.frames["main.search.result.frame"]?[item.rawValue] else {
                fail("main", "search", "\"\(item.title)\" did not find \(item.rawValue): \(UIProbe.seen["main.search.result"]?.sorted() ?? [])")
                continue
            }
            click(window, at: NSPoint(x: frame.midX, y: window.frame.height - frame.midY))
            await pause(0.5)
            if main.model.section != MainSection(item.pane) {
                fail("main", "search", "\(item.rawValue) opened \(String(describing: main.model.section)), expected \(item.pane.rawValue)")
                continue
            }
            guard let page = main.settingsPages.shownPage,
                  let anchor = SettingsReveal.anchor(item, in: page.documentView) else {
                fail("main", "search", "\(item.rawValue) is not on its page")
                continue
            }
            let shown = anchor.convert(anchor.bounds, to: page.contentView)
            if !page.contentView.bounds.intersects(shown) {
                fail("main", "search", "\(item.rawValue) is not in view: \(shown) outside \(page.contentView.bounds)")
            }
        }
        // The keyboard: Down moves the highlight to the second result, Return opens it.
        main.model.section = .general
        main.model.searchQuery = SettingsItem.playSounds.title
        await pause(0.3)
        let found = SettingsItem.matching(main.model.searchQuery)
        func key(_ characters: String, _ code: UInt16) {
            if let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                            windowNumber: window.windowNumber, context: nil, characters: characters,
                                            charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code) {
                window.sendEvent(event)
            }
        }
        if let field = Self.views(of: NSTextField.self, in: window.contentView).first(where: { $0.isEditable }) {
            window.makeFirstResponder(field)
            await pause(0.2)
            let expected = found.count > 1 ? found[1] : found.first
            if found.count > 1 {
                key("\u{F701}", 125)
                await pause(0.2)
                if main.model.searchHighlight != 1 { fail("main", "search", "Down left the highlight on \(main.model.searchHighlight)") }
                let ground = UIProbe.values["main.search.ground.\(found[1].rawValue)"]
                if ground != "strong" { fail("main", "search", "the result chosen with Down has the \(ground ?? "no") ground") }
            }
            key("\r", 36)
            await pause(0.5)
            if let expected, main.model.section != MainSection(expected.pane) {
                fail("main", "search", "Return opened \(String(describing: main.model.section)), expected \(expected.pane.rawValue)")
            }
        } else {
            fail("main", "search", "no search field")
        }
        UIProbe.reset()
        main.model.searchQuery = "zzzqx"
        await pause(0.25)
        if UIProbe.count("main.search.none") == 0 { fail("main", "search", "no match did not say so") }
        main.model.searchQuery = ""
        await pause(0.25)
        if UIProbe.count("main.section") != MainSection.settings.count {
            fail("main", "search", "a cleared search shows \(UIProbe.count("main.section")) pages, expected \(MainSection.settings.count)")
        }
        main.model.section = .history
        await pause(0.4)
    }

    /// A row's text is as wide as its widest line gets in the room the row leaves it (perhaps less the scroll bar) and shows every
    /// line up to six: a text measured too narrow is cut after a word or two (#181).
    private static func checkHistoryTextWidths(_ history: DictationHistory, windowWidth: CGFloat, size: String) {
        let texts = UIProbe.frames[HistoryView.textIdentifier] ?? [:]
        // SwiftUI breaks lines so that no word is alone on the last one.
        let lines = NSMutableParagraphStyle()
        lines.lineBreakStrategy = .standard
        func width(of text: String, in room: CGFloat) -> CGFloat {
            (text as NSString).boundingRect(with: NSSize(width: room, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin, .usesFontLeading],
                                            attributes: [.font: NSFont.look(.body), .paragraphStyle: lines]).width
        }
        for entry in history.entries {
            guard let text = texts[entry.id.uuidString] else {
                fail("history", "text width \(size)", "no text frame for \(entry.appName ?? "no app")")
                continue
            }
            let needed = (entry.text as NSString).boundingRect(
                with: NSSize(width: text.width, height: .greatestFiniteMagnitude),
                options: [.usesLineFragmentOrigin, .usesFontLeading],
                attributes: [.font: NSFont.look(.body)]).height
            let lineHeight = NSFont.look(.body).boundingRectForFont.height
            let wanted = min(needed, 6 * lineHeight)
            let room = windowWidth - HistoryView.besideText, expected = min(width(of: entry.text, in: room), width(of: entry.text, in: room - 16)) - 2
            if text.width < expected {
                fail("history", "text width \(size)", "\(entry.appName ?? "no app"): text \(Int(text.width)) pt wide in a \(Int(windowWidth)) pt window, expected at least \(Int(expected))")
            }
            if text.height + 2 < wanted * 0.9 {
                fail("history", "text height \(size)", "\(entry.appName ?? "no app"): text \(Int(text.height)) pt tall, needs \(Int(wanted))")
            }
        }
    }

    private static func checkHistory(settings: AppSettings) async {
        let sample = DemoMode.sampleHistory()
        let cases: [(name: String, history: DictationHistory, retention: HistoryRetention, query: String,
                     identifier: String, rows: Int?)] = [
            ("entries", sample, .week, "", HistoryView.rowIdentifier, sample.entries.count),
            ("search", sample, .week, "Brot", HistoryView.rowIdentifier, sample.matching("Brot").count),
            ("no match", sample, .week, "zzzz", HistoryView.noMatchIdentifier, nil),
            ("empty", DictationHistory(entries: []), .week, "", HistoryView.emptyIdentifier, nil),
            ("off", DictationHistory(entries: []), .off, "", HistoryView.offIdentifier, nil),
            // A long history kept until deleted (#135): only the rows in view are built, so no row count.
            ("long", DemoMode.longHistory(count: 2_000), .forever, "", HistoryView.rowIdentifier, nil),
            ("long search", DemoMode.longHistory(count: 400), .forever, "Brot", HistoryView.rowIdentifier, nil),
        ]
        let original = settings.historyRetention
        for item in cases {
            settings.historyRetention = item.retention
            let store = HistoryStore(retention: .week, directory: nil)
            store.showForPreview(item.history)
            var exported: [DictationHistory.Entry]?
            let controller = HostingWindowController(
                title: String(localized: "History"), size: NSSize(width: 520, height: 560),
                minimumSize: NSSize(width: 460, height: 360)
            ) {
                HistoryView(history: store, settings: settings, copy: { _ in },
                            initialQuery: item.query, export: { exported = $0 })
            }
            DemoMode.keepAlive.append(contentsOf: [store, controller] as [AnyObject])
            UIProbe.reset()
            RowMenuHooks.header["history"] = nil
            RowMenuHooks.anchor["history"] = nil
            controller.show(activating: false)
            await pause(0.8)
            if let rows = item.rows {
                let shown = UIProbe.count(HistoryView.rowIdentifier)
                if shown != rows { fail("history", item.name, "expected \(rows) rows, found \(shown)") }
            } else if UIProbe.count(item.identifier) == 0 {
                fail("history", item.name, "expected \"\(item.identifier)\", shown: \(UIProbe.seen.keys.sorted())")
            }
            if item.name == "entries" {
                checkHistoryIcons(item.history)
                // Every row's text takes the row's width and wraps, also at the window's smallest width (#181, AC11).
                if let window = controller.window {
                    checkHistoryTextWidths(item.history, windowWidth: window.frame.width, size: "default")
                    window.setContentSize(window.contentMinSize)
                    await pause(0.6)
                    checkHistoryTextWidths(item.history, windowWidth: window.frame.width, size: "smallest")
                }
            }
            // Keep dictations sits in the History page's header (#182, D-90; #214, D-109), showing the stored choice; the
            // off state no longer sends you to Settings.
            if UIProbe.seen[HistoryView.retentionIdentifier] != [item.retention.rawValue] {
                fail("history", item.name, "keep dictations \(UIProbe.seen[HistoryView.retentionIdentifier]?.sorted() ?? []), expected \(item.retention.rawValue)")
            }
            // The rows' copy buttons are symbols; a button with words would be one that sends you to Settings.
            if UIProbe.count("look.normal") + UIProbe.count("look.main") + UIProbe.count("look.link") != 0 {
                fail("history", item.name, "a button still sends you to Settings")
            }
            // "Export history…" (#113): on with dictations, off without; it hands over every dictation, also
            // while a search is typed.
            let state = item.history.entries.isEmpty ? "disabled" : "enabled"
            if UIProbe.seen[HistoryView.exportIdentifier] != [state] {
                fail("history", item.name, "export button \(UIProbe.seen[HistoryView.exportIdentifier]?.sorted() ?? []), expected \(state)")
            }
            // #248: the header's … is Murmeli's menu: Export history…, a divider, Clear history…, both off without dictations.
            let off = item.history.entries.isEmpty ? " (off)" : ""
            let more = RowMenuHooks.header["history"].map { RowMenu($0).make() }
            if titles(more) != [String(localized: "Export history…") + off, String(localized: "Clear history…") + off] {
                fail("history", item.name, "the … menu offers \(titles(more))")
            }
            checkDestructive(more, "history")
            if item.name == "search", let window = controller.window {
                let opened = await clickMenuButton("history", in: window, titled: false, "history")
                if titles(opened) != titles(more) { fail("history", item.name, "a click on … opened \(titles(opened))") }
                opened?.close()
            }
            if item.name == "search" {
                HistoryViewHooks.export?()
                await pause(0.1)
                if exported?.count != item.history.entries.count {
                    fail("history", "export", "handed over \(exported?.count ?? 0) dictations, expected all \(item.history.entries.count)")
                }
            }
            if item.name == "long" {
                await checkHeaderLine(Self.views(of: NSScrollView.self, in: controller.window?.contentView)
                    .max { ($0.documentView?.frame.height ?? 0) < ($1.documentView?.frame.height ?? 0) }, "history", "line")
            }
            if item.name == "long search" {
                // Clearing the search shows the whole long history again, and deleting a row updates it (#135).
                if let window = controller.window, typeSearch("", in: window) {
                    UIProbe.reset()
                    await pause(0.5)
                    if UIProbe.count(HistoryView.rowIdentifier) == 0 { fail("history", item.name, "no rows after clearing the search") }
                } else {
                    fail("history", item.name, "no search field in the header")
                }
                if let first = store.history.entries.first {
                    store.remove(first.id)
                    await pause(0.5)
                    if store.history.entries.contains(where: { $0.id == first.id }) || store.history.entries.count != item.history.entries.count - 1 {
                        fail("history", item.name, "deleting a row left \(store.history.entries.count) dictations")
                    }
                }
            }
            controller.window?.close()
        }
        settings.historyRetention = original
        await checkHistoryUndo(settings: settings)
        // The row menus' Delete and Remove apart from any list, also one that is off (#236).
        checkRowMenuDestructive()
        await checkLookMenu()
        await checkExportFile()
    }

    /// The export file (#113, D-55): written whole and readable only by you; a folder that can't be written is an
    /// error and the history stays as it was.
    private static func checkExportFile() async {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("murmeli-check-export-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path)
            try? FileManager.default.removeItem(at: folder)
        }
        let entries = DemoMode.sampleHistory().entries
        let url = folder.appendingPathComponent("export.md")
        // An older file that others could read is replaced, and the new one is not.
        FileManager.default.createFile(atPath: url.path, contents: Data("old".utf8), attributes: [.posixPermissions: 0o644])
        do {
            try await HistoryExporter.write(entries, to: url)
            let text = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
            if text.contains("old") || text.components(separatedBy: "\n> ").count - 1 < entries.count {
                fail("history", "export file", "the file holds fewer dictations than the \(entries.count) kept")
            }
            let mode = (try? FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int) ?? 0
            if mode != 0o600 { fail("history", "export file", String(format: "permissions %o, expected 600", mode)) }
        } catch {
            fail("history", "export file", "not written: \(error.localizedDescription)")
        }
        let locked = folder.appendingPathComponent("locked")
        try? FileManager.default.createDirectory(at: locked, withIntermediateDirectories: true)
        try? FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: locked.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: locked.path) }
        do {
            try await HistoryExporter.write(entries, to: locked.appendingPathComponent("export.md"))
            fail("history", "export file", "a read-only folder did not fail")
        } catch {}
    }

    // MARK: - Main window (#118, D-54)

    /// The main window: its sections, the notes states, the section kept, the window
    /// inside the screen, and the settings window without Statistics.
    private static func checkMainWindow(settings: AppSettings) async {
        let defaults = ThrowawayDefaults.make(prefix: "murmeli.check.main")
        let (note, notesFolder) = (settings.note, settings.notesFolder)
        defer { (settings.note, settings.notesFolder) = (note, notesFolder) }
        let history = HistoryStore(retention: .week, directory: nil)
        let sampleHistory = DemoMode.sampleHistory()
        history.showForPreview(sampleHistory)
        var opened: [URL] = []
        var revealed: [URL] = []
        let main = DemoMode.sampleMainWindow(settings: settings, defaults: defaults, history: history, section: nil,
                                             open: { opened.append($0) }, reveal: { revealed.append($0) })
        DemoMode.keepAlive.append(history)
        let controller = main.controller
        if main.model.section != .history { fail("main", "first open", "opened at \(String(describing: main.model.section)), expected History") }

        func searchFields() -> Int { UIProbe.frames["page.search"]?.count ?? 0 }
        // The window's buttons stay where they are from section to section (#184); `checkPageHeaders` has the rest.
        var layout: NSRect?
        func show(_ section: MainSection) async {
            UIProbe.reset()
            main.model.section = section
            controller.show(activating: false)
            await pause(0.8)
            guard let window = controller.window else { return }
            let now = window.contentLayoutRect
            if let layout, layout != now { fail("main", section.rawValue, "the window moved: content \(now), before \(layout)") }
            if layout == nil { layout = now }
        }

        await show(.history)
        if UIProbe.count("stats.periodControl") != 0 { fail("main", "history", "the statistics' period control is in History's header") }
        let rows = UIProbe.count(HistoryView.rowIdentifier)
        if rows != sampleHistory.entries.count { fail("main", "history", "\(rows) rows, expected \(sampleHistory.entries.count)") }
        // The sidebar (#181, D-96; #214, D-109): only the shown section has a ground, light on a window just opened and
        // after a click, stronger after an arrow key; a click on a row shows it, and the arrow keys then move through the
        // sections, as in a sidebar list.
        if grounds(MainSection.app) != ["history light"] { fail("main", "sidebar", "on opening: \(grounds(MainSection.app)), expected history light") }
        func arrow(_ down: Bool, in window: NSWindow) {
            let key = down ? "\u{F701}" : "\u{F700}"
            if let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.numericPad, .function],
                                            timestamp: 0, windowNumber: window.windowNumber, context: nil,
                                            characters: key, charactersIgnoringModifiers: key, isARepeat: false,
                                            keyCode: down ? 125 : 126) {
                window.sendEvent(event)
            }
        }
        // The sidebar has the keyboard on a freshly shown window, as the list had: Down goes to Notes, Up back.
        if let window = controller.window {
            arrow(true, in: window)
            await pause(0.3)
            if main.model.section != .notes { fail("main", "sidebar", "Down on the opened window showed \(String(describing: main.model.section)), expected notes") }
            arrow(false, in: window)
            await pause(0.3)
            if main.model.section != .history { fail("main", "sidebar", "Up showed \(String(describing: main.model.section)), expected history") }
            if grounds(MainSection.app) != ["history strong"] { fail("main", "sidebar", "after an arrow key: \(grounds(MainSection.app)), expected history strong") }
        }
        if let window = controller.window, let notes = UIProbe.frames["main.section.frame"]?[MainSection.notes.rawValue] {
            click(window, at: NSPoint(x: notes.midX, y: window.frame.height - notes.midY))
            await pause(0.3)
            if main.model.section != .notes { fail("main", "sidebar", "a click on Notes showed \(String(describing: main.model.section))") }
            if grounds(MainSection.app) != ["notes light"] { fail("main", "sidebar", "after the click: \(grounds(MainSection.app)), expected notes light") }
            for (down, expected) in [(true, MainSection.meetings), (false, MainSection.notes)] {
                arrow(down, in: window)
                await pause(0.3)
                if main.model.section != expected {
                    fail("main", "sidebar", "an arrow key showed \(String(describing: main.model.section)), expected \(expected.rawValue)")
                }
            }
            main.model.section = .history
            await pause(0.4)
        } else {
            fail("main", "sidebar", "no frame for the Notes row")
        }
        await checkSettingsSearch(main: main, controller: controller)
        // The rows' text in the main window, at its size and at its smallest, where the report showed it cut (#181).
        if let window = controller.window {
            let frame = window.frame
            let detail = { window.frame.width - DesignScale.sidebarWidth }
            checkHistoryTextWidths(sampleHistory, windowWidth: detail(), size: "main window")
            window.setContentSize(window.contentMinSize)
            await pause(0.6)
            checkHistoryTextWidths(sampleHistory, windowWidth: detail(), size: "main window smallest")
            window.setFrame(frame, display: true)
            await pause(0.4)
        }
        if searchFields() != 1 { fail("main", "history", "\(searchFields()) search fields, expected 1") }
        // The settings pages are the panes, in their order (#181), shown in their own sidebar (#197, D-101).
        if MainSection.settings.map(\.pane) != SettingsWindowController.Pane.allCases.map(Optional.some) {
            fail("main", "sidebar", "settings pages \(MainSection.settings.map(\.rawValue)), expected the panes")
        }
        await checkSettingsInMainWindow(main)
        await checkSettingsView(main)
        await checkPageHeaders(main, settings: settings)
        await checkSettingsColumn(main)
        await checkNotesWidth(main, settings: settings)
        await checkNoteFiles(main)
        if let window = controller.window, let visible = WindowStage.visibleFrame(for: window) {
            if window.frame.height > visible.height + 0.5 || window.frame.width > visible.width + 0.5 {
                fail("main", "window", "the window is larger than the screen")
            }
            if !window.collectionBehavior.contains(.moveToActiveSpace) { fail("main", "window", "does not come to the current desktop") }
        } else {
            fail("main", "window", "no window")
        }

        await show(.notes)
        let names = DemoMode.sampleNoteNames
        if UIProbe.count(NotesView.rowIdentifier) != names.count {
            fail("main", "notes", "\(UIProbe.count(NotesView.rowIdentifier)) rows, expected \(names.count)")
        }
        guard case .notes(let listed) = main.notes.state else {
            fail("main", "notes", "no list: \(main.notes.state)")
            controller.close()
            return
        }
        if listed.map(\.fileName) != names { fail("main", "notes", "not newest first: \(listed.map(\.fileName))") }
        // Notes have a search of their own (#199): one field, not the history's left over.
        if searchFields() != 1 { fail("main", "notes", "\(searchFields()) search fields, expected the notes' own") }
        main.notes.open(listed[0])
        main.notes.reveal(listed[0])
        let expected = main.folder.appendingPathComponent(names[0])
        if opened != [expected] { fail("main", "notes", "opening the newest note opened \(opened.map(\.lastPathComponent))") }
        if revealed != [expected] { fail("main", "notes", "Show in Finder showed \(revealed.map(\.lastPathComponent))") }

        // The notes table (#135): Return opens the selected notes, a double-click the clicked one.
        if let window = controller.window, let table = Self.views(of: NSTableView.self, in: window.contentView).first {
            opened = []
            await checkRowGrounds(table, in: window, "notes") { row in
                (table.view(atColumn: 0, row: row, makeIfNecessary: true) as? NSTableCellView)?.textField
            }
            opened = []
            table.selectRowIndexes(IndexSet([0, 1]), byExtendingSelection: false)
            window.makeFirstResponder(table)
            if let key = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                          windowNumber: window.windowNumber, context: nil, characters: "\r",
                                          charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36) {
                table.keyDown(with: key)
            }
            let firstTwo = names.prefix(2).map { main.folder.appendingPathComponent($0) }
            if opened != firstTwo { fail("main", "notes", "Return opened \(opened.map(\.lastPathComponent)), expected the two selected") }
            opened = []
            table.selectRowIndexes(IndexSet(integer: 2), byExtendingSelection: false)
            let rect = table.rect(ofRow: 2)
            let point = table.convert(NSPoint(x: rect.midX, y: rect.midY), to: nil)
            // The table tracks a click by reading the mouse-up from the event queue, so it is queued first.
            func event(_ type: NSEvent.EventType, clicks: Int) -> NSEvent? {
                NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                   windowNumber: window.windowNumber, context: nil, eventNumber: 0,
                                   clickCount: clicks, pressure: type == .leftMouseDown ? 1 : 0)
            }
            for clicks in [1, 2] {
                if let down = event(.leftMouseDown, clicks: clicks), let up = event(.leftMouseUp, clicks: clicks) {
                    NSApp.postEvent(up, atStart: true)
                    window.sendEvent(down)
                }
            }
            await pause(0.3)
            if opened != [main.folder.appendingPathComponent(names[2])] {
                fail("main", "notes", "a double-click opened \(opened.map(\.lastPathComponent)), expected the clicked note")
            }
        } else {
            fail("main", "notes", "no notes table")
        }

        // A note saved while the window is open appears without opening it again.
        _ = try? await main.noteStore.save("Neue Notiz", title: "Neu gespeichert", date: Date())
        await pause(0.6)
        let after: [VoiceNote.Listed]
        if case .notes(let list) = main.notes.state { after = list } else { after = [] }
        if after.count != names.count + 1 || after.first?.title != "Neu gespeichert" {
            fail("main", "notes", "a saved note did not appear on top: \(main.notes.state)")
        }
        // ... selected and shown (#199, AC8).
        _ = await waitUntil(timeout: 2) { main.notes.detail.content == .note }
        if main.notes.detail.shownURL?.lastPathComponent != after.first?.fileName {
            fail("main", "notes", "the dictated note was not shown: \(main.notes.detail.shownURL?.lastPathComponent ?? "nothing")")
        }
        // Each row: the first line as its title, the start of the text below (AC4).
        let sampleTitle = VoiceNote.parse(fileName: names[1])?.title ?? ""
        if main.notes.heads[names[1]]?.title != sampleTitle || main.notes.heads[names[1]]?.preview.isEmpty != false {
            fail("main", "notes", "row shows \(String(describing: main.notes.heads[names[1]])), expected \(sampleTitle) and a preview")
        }
        // Search by title and text; none found; cleared (AC5).
        main.notes.search("zeilen zu \(sampleTitle)")
        _ = await waitUntil(timeout: 2) { main.notes.matches != nil }
        if main.notes.matches != [names[1]] { fail("main", "notes", "searching the text found \(main.notes.matches ?? [])") }
        main.notes.search("zzzz-nothing")
        _ = await waitUntil(timeout: 2) { main.notes.matches?.isEmpty == true }
        if main.notes.matches != [] { fail("main", "notes", "a search without a match found \(main.notes.matches ?? [])") }
        main.notes.search("")
        if main.notes.matches != nil { fail("main", "notes", "clearing the search didn't show all notes") }
        // Delete in the table moves the note away and shows the next one (AC6).
        if let window = controller.window, let table = Self.views(of: NSTableView.self, in: window.contentView).first,
           table.numberOfRows > 2 {
            table.selectRowIndexes(IndexSet(integer: 1), byExtendingSelection: false)
            await pause(0.4)
            let doomed = after[1].fileName
            window.makeFirstResponder(table)
            if let key = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                          windowNumber: window.windowNumber, context: nil, characters: "\u{8}",
                                          charactersIgnoringModifiers: "\u{8}", isARepeat: false, keyCode: 51) {
                table.keyDown(with: key)
            }
            await pause(0.8)
            let left: [VoiceNote.Listed]
            if case .notes(let list) = main.notes.state { left = list } else { left = [] }
            if FileManager.default.fileExists(atPath: main.folder.appendingPathComponent(doomed).path)
                || left.contains(where: { $0.fileName == doomed })
                || main.notes.detail.shownURL?.lastPathComponent != after[2].fileName {
                fail("main", "notes", "Delete left \(doomed) or didn't show the next note: \(main.notes.detail.shownURL?.lastPathComponent ?? "nothing")")
            }
        }

        await checkNotesUndo(main)

        // Many notes are listed off the main thread, without holding it.
        let many = FileManager.default.temporaryDirectory.appendingPathComponent("murmeli-check-many-\(UUID().uuidString)")
        DemoMode.writeSampleNotes(to: many, names: (0..<400).map { String(format: "2026-11-%02d 10.%02d Notiz %d.md", $0 % 28 + 1, $0 % 60, $0) })
        func listedCount() -> Int? {
            if case .notes(let list) = main.notes.state { return list.count }
            return nil
        }
        let started = Date()
        settings.notesFolder = many.path
        while listedCount() != 400, Date().timeIntervalSince(started) < 3 { await pause(0.1) }
        let took = Date().timeIntervalSince(started)
        if listedCount() != 400 {
            fail("main", "notes", "400 notes were not listed: \(main.notes.state)")
        } else if took > 2 {
            fail("main", "notes", String(format: "400 notes took %.1f s", took))
        }
        // Lets the table lay out the 400 rows before the next state, so a warning from that layout is caught (#135).
        await pause(0.5)
        await checkHeaderLine(Self.views(of: NSTableView.self, in: controller.window?.contentView).first?.enclosingScrollView, "main", "notes")

        // The states: a chosen folder that is gone (not created) with and without the shortcut, an empty folder with
        // and without it. Notes and New note never depend on the shortcut (#185, D-92); a gone folder disables New note.
        let gone = FileManager.default.temporaryDirectory.appendingPathComponent("murmeli-check-gone-\(UUID().uuidString)")
        let empty = FileManager.default.temporaryDirectory.appendingPathComponent("murmeli-check-empty-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: empty, withIntermediateDirectories: true)
        // A change of the shortcut alone leaves the view as it is, so only a new folder is looked for on screen.
        let states: [(name: String, apply: () -> Void, expected: NotesList.State, identifier: String?, canWrite: Bool)] = [
            ("missing", { settings.note = .defaultNote; settings.notesFolder = gone.path }, .missing,
             NotesView.missingIdentifier, false),
            ("missing without shortcut", { settings.note = nil }, .missing, nil, false),
            ("empty without shortcut", { settings.notesFolder = empty.path }, .empty, NotesView.emptyIdentifier, true),
            ("empty", { settings.note = .defaultNote }, .empty, nil, true),
        ]
        for state in states {
            UIProbe.reset()
            state.apply()
            await pause(0.6)
            if main.notes.state != state.expected {
                fail("main", "notes \(state.name)", "the notes showed \(main.notes.state), expected \(state.expected)")
            }
            if let identifier = state.identifier, UIProbe.count(identifier) == 0 {
                fail("main", "notes \(state.name)", "expected \"\(identifier)\", shown: \(UIProbe.seen.keys.sorted())")
            }
            if NotesView.canWrite(main.notes.state) != state.canWrite {
                fail("main", "notes \(state.name)", "New note enabled: \(NotesView.canWrite(main.notes.state)), expected \(state.canWrite)")
            }
            if UIProbe.count("notes.off") != 0 { fail("main", "notes \(state.name)", "\"Voice notes are off\" is still shown") }
        }
        if FileManager.default.fileExists(atPath: gone.path) { fail("main", "notes missing", "the gone folder was created") }
        await checkMeetingsPage(main, settings: settings)

        // The Dictionary in the main window (#198, D-105; #214, D-109): one table, the search, Add word, the segments, the
        // info button and the menu in the header, the sample word added from corrections with its badge.
        await show(.dictionary)
        if UIProbe.count("main.dictionary") != 1 { fail("main", "dictionary", "the dictionary did not appear") }
        if UIProbe.seen["dictionary.snippets"] != ["2"] {
            fail("main", "dictionary", "snippets showed \(UIProbe.seen["dictionary.snippets"]?.sorted() ?? []), expected 2")
        }
        if UIProbe.count("dictionary.added") != 1 {
            fail("main", "dictionary", "\(UIProbe.count("dictionary.added")) words marked as added, expected 1")
        }
        if UIProbe.count("dictionary.corrections") != 0 { fail("main", "dictionary", "the corrections switch is still here") }
        if Set(UIProbe.seen["help.button"] ?? []) != [HelpTopic.wordsAndNames.rawValue] {
            fail("main", "dictionary", "info buttons \(UIProbe.seen["help.button"]?.sorted() ?? []), expected wordsAndNames")
        }
        for probe in ["dictionary.import", "dictionary.export", "dictionary.pack"] where UIProbe.count(probe) != 1 {
            fail("main", "dictionary", "\(probe) appeared \(UIProbe.count(probe)) times, expected once")
        }
        let dictionaryTables = Self.views(of: DictionaryTableView.self, in: controller.window?.contentView)
        if dictionaryTables.count != 1 { fail("main", "dictionary", "\(dictionaryTables.count) dictionary tables, expected one") }
        if searchFields() != 1 { fail("main", "dictionary", "no search field in the header") }
        if UIProbe.seen["dictionary.kind"] != ["words"] { fail("main", "dictionary", "no Words, Replacements and Snippets control") }
        for (probe, state) in [("dictionary.add", "enabled"), ("dictionary.import", "enabled"), ("dictionary.export", "enabled")]
        where UIProbe.seen[probe] != [state] {
            fail("main", "dictionary", "\(probe) is \(UIProbe.seen[probe]?.sorted() ?? []), expected \(state)")
        }
        // The search filters as you type, says when nothing matches, and shows all again when cleared (AC11).
        if let window = controller.window, let table = dictionaryTables.first {
            let all = table.numberOfRows
            for (text, expected) in [("brönn", 1), ("zzzz", 0), ("", all)] {
                let typed = typeSearch(text, in: window)
                if !typed { fail("main", "dictionary search", "no search field to type into") }
                UIProbe.clearSeen()
                await pause(0.4)
                if table.numberOfRows != expected { fail("main", "dictionary search", "\"\(text)\" shows \(table.numberOfRows) rows, expected \(expected)") }
                if expected == 0, UIProbe.count("dictionary.noResults") != 1 { fail("main", "dictionary search", "no \"no results\" for \"\(text)\"") }
            }
        }
        // The segment stays when you go to another section and back (AC2).
        main.model.dictionaryKind = .replacements
        await show(.history)
        await show(.dictionary)
        if UIProbe.seen["dictionary.kind"] != ["replacements"] { fail("main", "dictionary", "the chosen list was not kept across sections") }
        main.model.dictionaryKind = .words
        if MainWindowModel(defaults: defaults).section != .dictionary { fail("main", "last section", "Dictionary was not kept") }
        // Enough words that the table scrolls, as in the report (#184).
        for index in 1...30 { try? main.dictionaryStore.add(.term("Testword\(index)")) }
        await pause(0.6)
        if let window = controller.window { await checkTableHeaders(in: window) }
        // Going to Notes while a new word is being typed ends the typing, and the notes list still follows a click (#214).
        if let window = controller.window,
           let coordinator = Self.views(of: DictionaryTableView.self, in: window.contentView).first?.delegate as? DictionaryTable.Coordinator {
            settings.notesFolder = many.path
            coordinator.addRow()
            await pause(0.4)
            if coordinator.editingRow != 0 { fail("main", "dictionary", "no new row to type in") }
            await show(.notes)
            await pause(0.5)
            if let table = Self.views(of: NotesTableView.self, in: window.contentView).first {
                await checkRowGrounds(table, in: window, "notes after typing") { row in
                    (table.view(atColumn: 0, row: row, makeIfNecessary: true) as? NSTableCellView)?.textField
                }
            } else {
                fail("main", "notes", "no list after leaving the Dictionary")
            }
        } else {
            fail("main", "dictionary", "no table to type in")
        }
        await show(.dictionary)
        // A word added from your corrections carries its mark and goes with Delete like any other: the x beside it is gone
        // (#216, D-115).
        if let window = controller.window, let table = Self.views(of: DictionaryTableView.self, in: window.contentView).first,
           let coordinator = table.delegate as? DictionaryTable.Coordinator {
            let marked = (0..<table.numberOfRows).filter {
                (table.view(atColumn: 0, row: $0, makeIfNecessary: true) as? DictionaryCell)?.isAdded == true
            }
            if marked.count == 1, let row = marked.first {
                table.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
                coordinator.deleteSelected()
                await pause(0.4)
            }
            if marked.count != 1 || main.dictionaryStore.dictionary.terms.contains("Brönnimann") {
                fail("main", "dictionary", "\(marked.count) marked words, the marked word is \(main.dictionaryStore.dictionary.terms.contains("Brönnimann") ? "still there" : "gone")")
            }
        } else {
            fail("main", "dictionary", "no table for the marked word")
        }
        // A changed word is saved when you leave the page while typing, as it is on a click elsewhere.
        if let window = controller.window,
           let table = Self.views(of: DictionaryTableView.self, in: window.contentView).first,
           let coordinator = table.delegate as? DictionaryTable.Coordinator {
            table.selectRowIndexes(IndexSet(integer: 2), byExtendingSelection: false)
            coordinator.editSelected()
            await pause(0.4)
            (window.firstResponder as? NSTextView)?.insertText("Zwischenwort", replacementRange: NSRange(location: 0, length: 0))
            let wanted = (window.firstResponder as? NSTextView)?.string ?? "no field"
            await show(.notes)
            await pause(0.4)
            if !main.dictionaryStore.dictionary.terms.contains(wanted) { fail("main", "dictionary", "\"\(wanted)\" was lost on leaving the page") }
        }

        await show(.statistics)
        if UIProbe.count("main.statistics") != 1 { fail("main", "statistics", "the statistics did not appear") }
        // The sample statistics start a year ago, so the section says since when (#67).
        if UIProbe.count("stats.journey") != 1 {
            fail("main", "statistics", "the day with Murmeli appeared \(UIProbe.count("stats.journey")) times, expected once")
        }
        if searchFields() != 0 { fail("main", "statistics", "the history's search field stayed in the header") }
        await checkStatisticsLayout(controller: controller)
        await checkHeatmapHover()
        await checkBarsHover()
        await checkStatisticsEmpty()
        // The period control is Statistics' alone (#203).
        for section in [MainSection.notes, .dictionary, .history, .general] {
            await show(section)
            if UIProbe.count("stats.periodControl") != 0 { fail("main", section.rawValue, "the statistics' period control stayed in the header") }
        }
        await show(.statistics)
        // No section selected (a click on empty sidebar space) keeps the one shown.
        main.model.section = nil
        await pause(0.2)
        if main.model.section != .statistics { fail("main", "sidebar", "an empty selection left no section") }
        controller.close()
        for folder in [main.folder, many, empty] { try? FileManager.default.removeItem(at: folder) }

        // The section used last opens next time; Settings no longer have a Statistics pane.
        if MainWindowModel(defaults: defaults).section != .statistics { fail("main", "last section", "Statistics was not kept") }
        if SettingsWindowController.Pane(rawValue: "statistics") != nil { fail("settings", "statistics", "Settings still have a Statistics pane") }
        if SettingsWindowController.Pane(rawValue: "dictionary") != nil { fail("settings", "dictionary", "Settings still have a Dictionary pane") }
        if SettingsWindowController.Pane(rawValue: "history") != nil { fail("settings", "history", "Settings still have a History pane") }
        await checkFirstPage()
    }

    /// Settings opens on General whenever its window opens from closed, also after About was shown; an open window
    /// keeps its page; "About Murmeli" still opens About (#182, D-90).
    private static func checkFirstPage() async {
        let settingsWindow = SettingsWindowController(makePane: { _ in AnyView(EmptyView()) })
        DemoMode.keepAlive.append(settingsWindow)
        if settingsWindow.sidebarPanes != [.general, .dictation, .languages, .rewriting, .about] {
            fail("settings", "sidebar", "lists \(settingsWindow.sidebarPanes.map(\.rawValue)), expected General to About without History")
        }
        settingsWindow.show(.about, activating: false)
        await pause(0.3)
        if settingsWindow.selectedPane != .about { fail("settings", "first page", "About Murmeli opened \(settingsWindow.selectedPane?.rawValue ?? "none")") }
        settingsWindow.window?.close()
        await pause(0.2)
        settingsWindow.show(nil, activating: false)
        await pause(0.3)
        if settingsWindow.selectedPane != .general {
            fail("settings", "first page", "opened again on \(settingsWindow.selectedPane?.rawValue ?? "none"), expected General")
        }
        settingsWindow.show(.rewriting, activating: false)
        await pause(0.2)
        settingsWindow.show(nil, activating: false)
        await pause(0.2)
        if settingsWindow.selectedPane != .rewriting {
            fail("settings", "first page", "Settings… on the open window switched to \(settingsWindow.selectedPane?.rawValue ?? "none")")
        }
        settingsWindow.window?.close()
    }

    // MARK: - The Dictionary's table (#198, D-105)

    /// The Dictionary as one table (#198): it fills the section at the smallest and a large window size, 40 pt rows with
    /// hairlines and no border or alternating rows, 2,000 words; Add word opens a row at the top and the next one after Return, a duplicate is refused at the
    /// row and kept, Esc drops it, Return edits in place, Delete removes two rows and ⌘Z puts them back where they were,
    /// a new snippet's text opens at its row, the empty state, and a read-only file turns editing off.
    private static func checkDictionaryTable(settings: AppSettings) async {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("murmeli-check-\(UUID().uuidString)").appendingPathComponent("Dictionary.txt")
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? ((1...2_000).map { "Begriff \($0)" }.joined(separator: "\n") + "\nmac book -> MacBook\n").write(to: url, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let store = DictionaryStore(fileURL: url)
        let stats = StatsStore(defaults: ThrowawayDefaults.make(prefix: "murmeli.check.usage"))
        stats.showDemoUsage(for: store.dictionary)
        // As in the app: entries gone from the file lose their counts.
        store.onLoaded = { stats.pruneDictionaryUsage(keeping: $0) }
        final class Kind: ObservableObject { @Published var value = DictionaryKind.words }
        let kind = Kind()
        struct Host: View {
            let settings: AppSettings
            let store: DictionaryStore
            let stats: StatsStore
            @ObservedObject var kind: Kind
            var body: some View {
                DictionaryPane(settings: settings, dictionaryStore: store,
                               corrections: .throwaway(dictionaryStore: store), stats: stats, kind: $kind.value)
            }
        }
        let controller = HostingWindowController(
            title: String(localized: "Dictionary"), size: NSSize(width: 900, height: 700),
            minimumSize: NSSize(width: 540, height: 360)
        ) {
            Host(settings: settings, store: store, stats: stats, kind: kind)
        }
        DemoMode.keepAlive.append(contentsOf: [store, stats, controller, kind] as [AnyObject])
        UIProbe.reset()
        controller.show(activating: false)
        await pause(0.8)
        defer { controller.window?.close() }
        guard let window = controller.window, let table = Self.views(of: DictionaryTableView.self, in: window.contentView).first,
              let coordinator = table.delegate as? DictionaryTable.Coordinator else {
            fail("dictionary", "table", "no dictionary table shown")
            return
        }
        // The look (AC3) and the size (AC1, AC15).
        if table.rowHeight != DictionaryTable.rowHeight { fail("dictionary", "table", "rows \(table.rowHeight) pt high, expected 40") }
        if !table.gridStyleMask.isEmpty { fail("dictionary", "table", "macOS draws its grid, also below the last row") }
        if table.usesAlternatingRowBackgroundColors { fail("dictionary", "table", "alternating row backgrounds") }
        if table.enclosingScrollView?.borderType != NSBorderType.noBorder { fail("dictionary", "table", "the table has a border") }
        // The word, its count and when last, and the … button's (#216, D-115).
        if table.numberOfColumns != 4 || table.tableColumns.last?.identifier.rawValue != DictionaryTable.Coordinator.moreColumn {
            fail("dictionary", "table", "\(table.numberOfColumns) columns, expected 4 with the … button's last")
        }
        if table.numberOfRows != 2_000 { fail("dictionary", "table", "\(table.numberOfRows) rows, expected 2000") }
        for size in [NSSize(width: 900, height: 700), NSSize(width: 540, height: 360)] {
            window.setContentSize(size)
            await pause(0.4)
            let scroll = table.enclosingScrollView?.frame.height ?? 0
            let content = window.contentLayoutRect.height
            // Only the page's header (120 pt) and the count below (about 41 pt) take height from the table.
            if scroll < content - 165 {
                fail("dictionary", "table", "the table is \(Int(scroll)) pt high in \(Int(content)) pt of window (\(Int(size.width))×\(Int(size.height)))")
            }
        }
        window.setContentSize(NSSize(width: 900, height: 700))
        await pause(0.3)
        let last = table.numberOfRows - 1
        table.selectRowIndexes(IndexSet(integer: last), byExtendingSelection: false)
        table.scrollRowToVisible(last)
        await pause(0.3)
        if !table.visibleRect.intersects(table.rect(ofRow: last)) { fail("dictionary", "table", "the last of 2,000 rows did not scroll into view") }
        // The light selection, its text in its own color (#213): macOS's full accent fill would take dark text with it.
        await checkRowGrounds(table, in: window, "dictionary") { row in
            (table.view(atColumn: 0, row: row, makeIfNecessary: true) as? DictionaryCell)?.field
        }

        func type(_ text: String, end selector: Selector = #selector(NSResponder.insertNewline(_:))) async {
            guard coordinator.editingRow >= 0, let editor = window.firstResponder as? NSTextView else {
                fail("dictionary", "edit", "no field is being edited to type \"\(text)\" into")
                return
            }
            editor.string = text
            editor.doCommand(by: selector)
            await pause(0.4)
        }
        // The design system's field in a row (#231, D-125): shown exactly while a field is typed in.
        func cell(_ row: Int, _ column: Int) -> DictionaryCell? {
            table.view(atColumn: column, row: row, makeIfNecessary: false) as? DictionaryCell
        }
        func grounds() -> [String] {
            var shown: [String] = []
            for row in 0..<min(table.numberOfRows, 40) {
                for column in 0..<2 where cell(row, column).map({ !$0.ground.isHidden }) ?? false { shown.append("\(row),\(column)") }
            }
            return shown
        }
        // The new row's placeholders in full at the main window's default size, in every language (#231, AC11).
        func promptsCut(in columns: Range<Int>) async -> [String] {
            let before = window.contentLayoutRect.size
            window.setContentSize(NSSize(width: MainWindowView.size.width - DesignScale.sidebarWidth - 1, height: before.height))
            await pause(0.4)
            var cut: [String] = []
            for column in columns {
                guard let field = cell(0, column)?.field, let prompt = field.placeholderAttributedString else { continue }
                if prompt.size().width + 4 > field.bounds.width { cut.append("\(prompt.string) (\(Int(field.bounds.width)) pt)") }
            }
            window.setContentSize(before)
            await pause(0.4)
            return cut
        }
        let restingText = cell(0, 0).map { $0.field.convert($0.field.bounds, to: table) }
        if !grounds().isEmpty { fail("dictionary", "field", "a field's ground shows with nothing typed in: \(grounds())") }
        // Add word opens a row at the top with its field focused, in view also from far down; Return saves it and opens the
        // next one, Return in an empty one ends it (#214, AC19).
        coordinator.addRow()
        await pause(0.4)
        if coordinator.editingRow != 0 || !table.visibleRect.intersects(table.rect(ofRow: 0)) {
            fail("dictionary", "add", "the new row is not edited at the top (row \(coordinator.editingRow))")
        }
        // #231 AC1: its ground and ring around the text, macOS's ring off, the placeholder in the secondary color, the ring
        // inside the table and the text where a row's text is.
        if grounds() != ["0,0"] { fail("dictionary", "field", "grounds \(grounds()) in the new row, expected its field's") }
        let wordCut = await promptsCut(in: 0..<1)
        if !wordCut.isEmpty { fail("dictionary", "field", "placeholder cut: \(wordCut)") }
        if let new = cell(0, 0) {
            if new.field.focusRingType != .none { fail("dictionary", "field", "the new row's field draws macOS's ring") }
            let prompt = new.field.placeholderAttributedString
            if prompt?.string != String(localized: "New word") || prompt?.attribute(.foregroundColor, at: 0, effectiveRange: nil) == nil {
                fail("dictionary", "field", "the placeholder is \(prompt?.string ?? "none"), not \"New word\" in the secondary color")
            }
            let ring = new.ground.convert(new.ground.bounds, to: table)
            if ring.minX < table.bounds.minX - 0.5 || ring.height > table.rowHeight {
                fail("dictionary", "field", "the field's ring runs past the table's edge or its row: \(ring.integral)")
            }
            if let restingText, abs(new.field.convert(new.field.bounds, to: table).minX - restingText.minX) > 0.5 {
                fail("dictionary", "field", "the new row's text is not where a row's text is")
            }
        }
        await type("Neuwort")
        await pause(0.3)
        if !store.dictionary.terms.contains("Neuwort") { fail("dictionary", "add", "the new word was not saved") }
        if coordinator.editingRow != 0 || coordinator.draft == nil || table.numberOfRows != 2_002 {
            fail("dictionary", "add", "Return did not open the next new row: editing \(coordinator.editingRow), \(table.numberOfRows) rows")
        }
        await type("Nochwort")
        await pause(0.3)
        await type("")
        if !grounds().isEmpty { fail("dictionary", "field", "a ground stays after Return in an empty new row: \(grounds())") }
        if !store.dictionary.terms.contains("Nochwort") { fail("dictionary", "add", "the second new word was not saved") }
        if table.numberOfRows != 2_002 || coordinator.draft != nil { fail("dictionary", "add", "\(table.numberOfRows) rows after adding two, expected 2002") }
        // A duplicate is refused at the row and what was typed stays (AC8); Esc drops the new row.
        UIProbe.reset()
        coordinator.addRow()
        await pause(0.4)
        await type("begriff 1")
        await pause(0.3)
        if UIProbe.count("dictionary.error") != 1 { fail("dictionary", "add", "a duplicate was not refused at the row") }
        if store.dictionary.terms.count != 2_002 { fail("dictionary", "add", "a duplicate changed the file") }
        if coordinator.editingRow < 0 || (window.firstResponder as? NSTextView)?.string != "begriff 1" {
            fail("dictionary", "add", "the refused word was not kept for correcting")
        }
        await type("begriff 1", end: #selector(NSResponder.cancelOperation(_:)))
        if table.numberOfRows != 2_002 || coordinator.editingRow >= 0 { fail("dictionary", "add", "Esc did not drop the new row") }
        if !grounds().isEmpty { fail("dictionary", "field", "a ground stays after Esc: \(grounds())") }
        // A click into a row below an empty new one chooses that row, though all rows move up when the new one goes.
        func word(_ row: Int) -> String {
            guard row >= 0 else { return "no row" }
            return (table.view(atColumn: 0, row: row, makeIfNecessary: true) as? DictionaryCell)?.field.stringValue ?? ""
        }
        coordinator.addRow()
        await pause(0.4)
        let clicked = word(3)
        if let label = (table.view(atColumn: 0, row: 3, makeIfNecessary: true) as? DictionaryCell)?.field {
            await clickInFront(window, at: label.convert(NSPoint(x: label.bounds.minX + 10, y: label.bounds.midY), to: nil))
        }
        await pause(0.3)
        if table.numberOfRows != 2_002 || word(table.selectedRow) != clicked {
            fail("dictionary", "add", "a click on \"\(clicked)\" below the new row chose \"\(word(table.selectedRow))\"")
        }
        // The same with a word typed: it is saved, and the clicked entry is chosen.
        coordinator.addRow()
        await pause(0.4)
        (window.firstResponder as? NSTextView)?.insertText("Klickwort", replacementRange: NSRange(location: 0, length: 0))
        let other = word(3)
        if let label = (table.view(atColumn: 0, row: 3, makeIfNecessary: true) as? DictionaryCell)?.field {
            await clickInFront(window, at: label.convert(NSPoint(x: label.bounds.minX + 10, y: label.bounds.midY), to: nil))
        }
        await pause(0.5)
        if !store.dictionary.terms.contains("Klickwort") || coordinator.draft != nil || word(table.selectedRow) != other {
            fail("dictionary", "add", "a click on \"\(other)\" while a new word is typed chose \"\(word(table.selectedRow))\", new row \(coordinator.draft != nil)")
        }
        // And with a changed word.
        table.selectRowIndexes(IndexSet(integer: 5), byExtendingSelection: false)
        coordinator.editSelected()
        await pause(0.4)
        (window.firstResponder as? NSTextView)?.string = "Klickwort zwei"
        let next = word(2)
        if let label = (table.view(atColumn: 0, row: 2, makeIfNecessary: true) as? DictionaryCell)?.field {
            await clickInFront(window, at: label.convert(NSPoint(x: label.bounds.minX + 10, y: label.bounds.midY), to: nil))
        }
        await pause(0.5)
        if !store.dictionary.terms.contains("Klickwort zwei") || word(table.selectedRow) != next {
            fail("dictionary", "edit", "a click on \"\(next)\" while a word is changed chose \"\(word(table.selectedRow))\"")
        }
        try? store.replace(.term("Klickwort zwei"), with: .term("Begriff 6"))
        try? store.remove(.term("Klickwort"))
        await pause(0.5)
        // A refused edit keeps its row and its text when Add word is pressed.
        table.selectRowIndexes(IndexSet(integer: 1), byExtendingSelection: false)
        coordinator.editSelected()
        await pause(0.3)
        (window.firstResponder as? NSTextView)?.string = "begriff 7"
        coordinator.addRow()
        await pause(0.5)
        if coordinator.draft != nil || coordinator.editingRow != 1 || (window.firstResponder as? NSTextView)?.string != "begriff 7" {
            fail("dictionary", "add", "Add word during a refused edit: editing row \(coordinator.editingRow), new row \(coordinator.draft != nil)")
        }
        await type("begriff 7", end: #selector(NSResponder.cancelOperation(_:)))
        if word(1) != "Begriff 2" { fail("dictionary", "edit", "Esc left \"\(word(1))\" in the row of \"Begriff 2\"") }
        // After Esc a click still tells the app which row it chose.
        var told = 0
        let watch = NotificationCenter.default.addObserver(forName: NSTableView.selectionDidChangeNotification, object: table, queue: nil) { _ in told += 1 }
        if let label = (table.view(atColumn: 0, row: 4, makeIfNecessary: true) as? DictionaryCell)?.field {
            await clickInFront(window, at: label.convert(NSPoint(x: label.bounds.minX + 10, y: label.bounds.midY), to: nil))
        }
        NotificationCenter.default.removeObserver(watch)
        if told == 0 || table.selectedRow != 4 { fail("dictionary", "edit", "after Esc a click on row 4 chose \(table.selectedRow), told \(told) times") }
        // Return edits the selected row in place (AC7), in the design system's field, its text where it was (#231, AC3).
        table.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
        let before0 = cell(0, 0).map { $0.field.convert($0.field.bounds, to: table) }
        coordinator.editSelected()
        await pause(0.3)
        if grounds() != ["0,0"] { fail("dictionary", "field", "grounds \(grounds()) while a word is edited in place") }
        if let before0, let now = cell(0, 0).map({ $0.field.convert($0.field.bounds, to: table) }), now != before0 {
            fail("dictionary", "field", "editing in place moved the text from \(before0.integral) to \(now.integral)")
        }
        await type("Begriff Eins")
        if !grounds().isEmpty { fail("dictionary", "field", "a ground stays after an edit in place: \(grounds())") }
        if !store.dictionary.terms.contains("Begriff Eins") || store.dictionary.terms.contains("Begriff 1") {
            fail("dictionary", "edit", "editing in place did not change the word")
        }
        // Delete removes the selected rows; ⌘Z brings them back in their place, ⇧⌘Z removes them again (AC9).
        let before = store.dictionary.terms, usage = stats.dictionaryUsage
        table.selectRowIndexes(IndexSet([1, 2]), byExtendingSelection: false)
        coordinator.deleteSelected()
        await pause(0.4)
        if store.dictionary.terms.count != before.count - 2 || store.dictionary.terms.contains(before[1]) {
            fail("dictionary", "delete", "Delete did not remove the two selected rows")
        }
        table.undoManager?.undo()
        await pause(0.4)
        if store.dictionary.terms != before { fail("dictionary", "delete", "undo did not put the rows back in their place") }
        // With their counts and dates (#216, AC3).
        if stats.dictionaryUsage != usage || usage.isEmpty { fail("dictionary", "delete", "the words came back without their counts") }
        table.undoManager?.redo()
        await pause(0.4)
        if store.dictionary.terms.count != before.count - 2 { fail("dictionary", "delete", "redo did not remove them again") }
        await checkDictionaryMenu(table, store: store)
        // Cleared steps, as leaving the page or closing the window clears them, bring nothing back with ⌘Z (the notes
        // check leaves its page).
        UndoHooks.latest?.clear()
        let cleared = store.dictionary.terms
        table.undoManager?.undo()
        await pause(0.4)
        if store.dictionary.terms != cleared { fail("dictionary", "delete", "⌘Z brought back a delete whose steps were cleared") }
        // A new replacement: Return in its first field goes on to "Write instead" and saves nothing yet, so no rule that
        // removes a word is saved by accident; Return there saves it.
        kind.value = .replacements
        await pause(0.5)
        let rules = store.dictionary.replacements.count
        coordinator.addRow()
        await pause(0.4)
        let ruleCut = await promptsCut(in: 0..<2)
        if !ruleCut.isEmpty { fail("dictionary", "field", "placeholder cut: \(ruleCut)") }
        await type("hallo welt")
        await pause(0.3)
        if store.dictionary.replacements.count != rules || coordinator.editingRow < 0 || coordinator.editingColumn != 1 {
            fail("dictionary", "replacement", "Return in the first field saved the rule or didn't go on to Write instead")
        }
        // #231 AC2: the field's look goes with it to Write instead.
        if grounds() != ["\(coordinator.editingRow),1"] { fail("dictionary", "field", "grounds \(grounds()) in Write instead") }
        await type("Hallo Welt")
        if store.dictionary.replacements.last != DictionaryReplacement(pattern: "hallo welt", replacement: "Hallo Welt") {
            fail("dictionary", "replacement", "the new replacement was not saved with both sides")
        }
        // Tab goes on to Write instead with the field's look, Esc drops the row and its look (#231, AC2, AC4).
        coordinator.addRow()
        await pause(0.4)
        await type("tab wort", end: #selector(NSResponder.insertTab(_:)))
        if coordinator.editingColumn != 1 || grounds() != ["\(coordinator.editingRow),1"] {
            fail("dictionary", "field", "after Tab: column \(coordinator.editingColumn), grounds \(grounds())")
        }
        await type("", end: #selector(NSResponder.cancelOperation(_:)))
        if !grounds().isEmpty || coordinator.draft != nil { fail("dictionary", "field", "Esc after Tab left \(grounds()) or the new row") }
        // A new row left by switching the list goes, and none opens in the list switched to.
        coordinator.addRow()
        await pause(0.4)
        kind.value = .words
        await pause(0.5)
        if coordinator.editingRow >= 0 || coordinator.draft != nil || table.numberOfRows != store.dictionary.terms.count {
            fail("dictionary", "switch", "switching the list left or opened a new row")
        }
        // A new snippet: the phrase in place, then its text in a popover at the row (decision on #198).
        UIProbe.reset()
        kind.value = .snippets
        await pause(0.5)
        if table.numberOfColumns != 3 { fail("dictionary", "snippets", "\(table.numberOfColumns) columns, expected 3 with the … button's") }
        coordinator.addRow()
        await pause(0.4)
        await type("meine Adresse")
        await pause(0.4)
        if UIProbe.count("dictionary.snippetText") != 1 { fail("dictionary", "snippets", "the snippet's text did not open at the row") }
        kind.value = .words
        await pause(0.4)
        // A read-only file: a line says so and nothing can be added (AC14).
        let path = url.path
        try? FileManager.default.setAttributes([.posixPermissions: 0o444], ofItemAtPath: path)
        // An ordinary reload, as on coming back to the window: a change of permissions leaves the file's date.
        store.reload()
        UIProbe.reset()
        await pause(0.4)
        if UIProbe.count("dictionary.readOnly") != 1 { fail("dictionary", "read-only", "no line says the file is read-only") }
        _ = checkDictionaryMore(packOn: false, editable: false, "read-only")
        coordinator.addRow()
        await pause(0.3)
        if coordinator.editingRow >= 0 { fail("dictionary", "read-only", "a row could be added to a read-only file") }
        try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: path)
        store.reload()
        await pause(0.3)
        if !store.isEditable { fail("dictionary", "read-only", "the file made writable again still reads as read-only") }
        // The "…" menu shown afresh, so its probe tells the packs' state again.
        UIProbe.reset()
        kind.value = .replacements
        await pause(0.3)
        kind.value = .words
        await pause(0.4)
        await checkPacks(store: store, file: url)
        await checkDictionaryEmpty(settings: settings)
        await checkDictionaryUnreachable(settings: settings)
        await checkDictionaryUnreadable(settings: settings)
    }

    /// A dictionary file that can't be read (#280): the words loaded last and the marks of words from corrections stay, the
    /// page says so instead of "No words yet", nothing can be added, and the file is used again once it can be read.
    private static func checkDictionaryUnreadable(settings: AppSettings) async {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("murmeli-check-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: base) }
        let url = base.appendingPathComponent("Dictionary.txt")
        try? "Kubernetes\nZüri\n".write(to: url, atomically: true, encoding: .utf8)
        let store = DictionaryStore(fileURL: url)
        let words = store.dictionary
        let foreign = "Kubernetes\nZüri\n".data(using: .utf16) ?? Data()
        try? foreign.write(to: url, options: .atomic)
        store.reload()
        if words.terms.count != 2 || store.dictionary != words { fail("dictionary", "unreadable", "the words loaded last are gone: \(store.dictionary.terms)") }
        if !store.isUnreadable || store.isEditable { fail("dictionary", "unreadable", "a UTF-16 file reads as usable") }
        // Started while the file can't be read: no words, and nothing says that they are gone for good.
        let fresh = DictionaryStore(fileURL: url)
        if fresh.hasReadFileInUse { fail("dictionary", "unreadable", "a file that was never read counts as read") }
        let stats = StatsStore(defaults: ThrowawayDefaults.make(prefix: "murmeli.check.unreadable"))
        let controller = HostingWindowController(title: "Dictionary", size: NSSize(width: 720, height: 520),
                                                 minimumSize: NSSize(width: 540, height: 360)) {
            DictionaryPane(settings: settings, dictionaryStore: fresh, corrections: .throwaway(dictionaryStore: fresh), stats: stats)
        }
        DemoMode.keepAlive.append(contentsOf: [store, fresh, stats, controller] as [AnyObject])
        let emptyBefore = UIProbe.count("dictionary.empty")
        controller.show(activating: false)
        await pause(0.6)
        defer { controller.window?.close() }
        if UIProbe.count("dictionary.unreadable") != 1 { fail("dictionary", "unreadable", "no line says the file can't be read") }
        if UIProbe.count("dictionary.empty") != emptyBefore { fail("dictionary", "unreadable", "the page says there are no words yet") }
        if (try? Data(contentsOf: url)) != foreign { fail("dictionary", "unreadable", "the file was changed") }
        // Readable again, with the same date: used at the next look.
        let date = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
        try? "Kubernetes\nZüri\nRaclette\n".write(to: url, atomically: true, encoding: .utf8)
        if let date { try? FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: url.path) }
        store.reload()
        if store.isUnreadable || !store.isEditable || store.dictionary.terms.count != 3 || !store.hasReadFileInUse {
            fail("dictionary", "unreadable", "a file that can be read again is not used")
        }
    }

    /// A chosen folder that can't be reached (#236, AC9): Import…, Export…, the packs, Open dictionary file and Show in Finder are off.
    private static func checkDictionaryUnreachable(settings: AppSettings) async {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("murmeli-check-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: base) }
        let url = base.appendingPathComponent("Dictionary.txt")
        try? "Kubernetes\n".write(to: url, atomically: true, encoding: .utf8)
        let store = DictionaryStore(fileURL: url, folder: base.appendingPathComponent("Disconnected drive/Murmeli", isDirectory: true))
        let stats = StatsStore(defaults: ThrowawayDefaults.make(prefix: "murmeli.check.unreachable"))
        let controller = HostingWindowController(title: "Dictionary", size: NSSize(width: 720, height: 520),
                                                 minimumSize: NSSize(width: 540, height: 360)) {
            DictionaryPane(settings: settings, dictionaryStore: store, corrections: .throwaway(dictionaryStore: store), stats: stats)
        }
        DemoMode.keepAlive.append(contentsOf: [store, stats, controller] as [AnyObject])
        RowMenuHooks.header["dictionary"] = nil
        controller.show(activating: false)
        await pause(0.6)
        defer { controller.window?.close() }
        if store.isReachable { return fail("dictionary", "unreachable", "a folder that is gone reads as reachable") }
        guard let groups = RowMenuHooks.header["dictionary"] else { return fail("dictionary", "unreachable", "no … menu") }
        let on = RowMenu(groups).content().entries.compactMap(\.item).filter { !$0.isOff }.map(\.title)
        if !on.isEmpty { fail("dictionary", "unreachable", "\(on) can be clicked while the folder can't be reached") }
    }

    /// An empty dictionary shows the design system's empty state with its Add button (AC12).
    private static func checkDictionaryEmpty(settings: AppSettings) async {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("murmeli-check-\(UUID().uuidString)").appendingPathComponent("Dictionary.txt")
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? "# Nothing yet\n".write(to: url, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let store = DictionaryStore(fileURL: url)
        let stats = StatsStore(defaults: ThrowawayDefaults.make(prefix: "murmeli.check.empty"))
        let controller = HostingWindowController(title: "Dictionary", size: NSSize(width: 720, height: 520),
                                                 minimumSize: NSSize(width: 540, height: 360)) {
            DictionaryPane(settings: settings, dictionaryStore: store, corrections: .throwaway(dictionaryStore: store),
                           stats: stats)
        }
        DemoMode.keepAlive.append(contentsOf: [store, stats, controller] as [AnyObject])
        UIProbe.reset()
        controller.show(activating: false)
        await pause(0.6)
        controller.window?.close()
        if UIProbe.seen["dictionary.empty"] != ["words"] { fail("dictionary", "empty", "no empty state for an empty word list") }
        if UIProbe.seen["dictionary.count"] != ["0"] { fail("dictionary", "empty", "the count is not 0") }
        // One main button, the one in the middle; the header's is a normal one then (#214, AC22).
        if UIProbe.count("look.main") != 1 { fail("dictionary", "empty", "\(UIProbe.count("look.main")) main buttons, expected one") }
    }

    /// Vocabulary packs (#110, D-68): the pane lists each bundled pack, its sheet shows every word, and adding and
    /// removing change only the pack's line, so the word list stays the same.
    private static func checkPacks(store: DictionaryStore, file: URL) async {
        let pack = VocabularyPack.developer
        if UIProbe.seen["dictionary.pack"] != ["\(pack.id) off"] {
            fail("dictionary", "packs", "pack row \(UIProbe.seen["dictionary.pack"]?.sorted() ?? []), expected \(pack.id) off")
        }
        _ = checkDictionaryMore(packOn: false, editable: true, "pack off")
        var cancelled = false
        let sheet = HostingWindowController(title: "", size: NSSize(width: 440, height: 380),
                                            minimumSize: NSSize(width: 440, height: 300)) {
            PackSheet(pack: pack, title: DictionaryPane.title(of: pack), boostedAfter: PackSheet.warningCount + 1,
                      add: {}, cancel: { cancelled = true })
        }
        DemoMode.keepAlive.append(sheet)
        UIProbe.reset()
        sheet.show(activating: false)
        await pause(0.5)
        if UIProbe.seen["pack.words"] != ["\(pack.words.count)"] { fail("dictionary", "packs", "the sheet did not list the pack's words") }
        if UIProbe.count("pack.warning") != 1 { fail("dictionary", "packs", "no warning above \(PackSheet.warningCount) words") }
        // Escape is Cancel's key, so this presses the sheet's Cancel button.
        if let window = sheet.window,
           let escape = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                         windowNumber: window.windowNumber, context: nil, characters: "\u{1b}",
                                         charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53) {
            _ = window.performKeyEquivalent(with: escape)
        }
        if !cancelled { fail("dictionary", "packs", "Escape did not cancel the sheet") }
        sheet.window?.close()

        let words = store.dictionary.terms
        UIProbe.reset()
        do {
            try store.addPack(pack.id)
            await pause(0.4)
            if UIProbe.seen["dictionary.pack"]?.contains("\(pack.id) on") != true {
                fail("dictionary", "packs", "the row did not show the pack as on")
            }
            if store.dictionary.terms != words || !store.dictionary.boostTerms.contains(pack.words[0]) {
                fail("dictionary", "packs", "adding the pack changed the word list or boosted none of its words")
            }
            // The checked pack in the … menu removes it (#236).
            let items = checkDictionaryMore(packOn: true, editable: true, "pack on")
            if !press(DictionaryPane.menuTitle(of: pack), in: items) { fail("dictionary", "packs", "the checked pack did nothing") }
            await pause(0.4)
            if store.dictionary.packs.contains(pack.id) {
                fail("dictionary", "packs", "the checked pack in the … menu did not remove it")
                try store.removePack(pack.id)
            }
            let text = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
            if text.contains(VocabularyPack.line(for: pack.id)) || store.dictionary.terms != words
                || store.dictionary.boostTerms.contains(pack.words[0]) {
                fail("dictionary", "packs", "removing the pack left its line, its boosted words or changed the word list")
            }
        } catch {
            fail("dictionary", "packs", "adding or removing failed: \(error)")
        }
        // The pack that is off asks first, with its sheet (#236).
        await pause(0.4)
        let items = checkDictionaryMore(packOn: false, editable: true, "pack removed")
        if !press(DictionaryPane.menuTitle(of: pack), in: items) { fail("dictionary", "packs", "the pack did nothing") }
        await pause(0.4)
        if UIProbe.values["dictionary.packToAdd"] != pack.id || store.dictionary.packs.contains(pack.id) {
            fail("dictionary", "packs", "the pack in the … menu did not ask with its sheet first")
        }
    }

    /// Settings synced between two Macs through one folder (#121, D-80), as two Murmelis in this process: each with
    /// its own settings, dictionary store and syncer, the folder shared.
    private static func checkSettingsSync() async {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("murmeli-check-sync-\(UUID().uuidString)")
        let shared = root.appendingPathComponent("Shared", isDirectory: true)
        try? FileManager.default.createDirectory(at: shared, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        struct Mac {
            let settings: AppSettings
            let store: DictionaryStore
            let sync: SettingsSyncer
            let defaults: UserDefaults
        }
        func mac(_ name: String, folder: URL?) -> Mac {
            let own = root.appendingPathComponent(name, isDirectory: true)
            try? FileManager.default.createDirectory(at: own, withIntermediateDirectories: true)
            let defaults = ThrowawayDefaults.make(prefix: "murmeli.check.sync.\(name)")
            let settings = AppSettings(defaults: defaults)
            let store = DictionaryStore(fileURL: own.appendingPathComponent("Dictionary.txt"), folder: folder)
            let sync = SettingsSyncer(settings: settings, dictionaryStore: store, defaults: defaults)
            sync.start()
            DemoMode.keepAlive.append(contentsOf: [settings, store, sync] as [AnyObject])
            return Mac(settings: settings, store: store, sync: sync, defaults: defaults)
        }
        func settle(_ macs: Mac...) async {
            await pause(0.15)
            for mac in macs { await mac.sync.readNow() }
            for mac in macs { await mac.sync.readNow() }
        }
        func files() -> [String] {
            ((try? FileManager.default.contentsOfDirectory(atPath: shared.path)) ?? []).filter { $0.hasPrefix("Murmeli Settings") }
        }

        // No chosen folder: sync can't be on; off after the update (AC1, AC2).
        let alone = mac("Alone", folder: nil)
        if alone.settings.syncSettings || alone.sync.isOn { fail("sync", "off", "sync is on without being turned on or without a folder") }
        alone.settings.syncSettings = true
        await settle(alone)
        if alone.sync.isOn { fail("sync", "off", "sync runs without a chosen folder") }
        alone.sync.stop()

        // The first Mac turns it on with an empty folder: its settings are saved there (AC3), values and an ID only (AC14).
        let a = mac("A", folder: shared)
        a.settings.playSounds = false
        a.settings.typingWordsPerMinute = 48
        a.settings.appTemplates = [AppTemplate(bundleID: "com.apple.mail", appName: "Mail", style: .formal)]
        a.settings.syncSettings = true
        await settle(a)
        guard let fileA = files().first,
              let text = try? String(contentsOf: shared.appendingPathComponent(fileA), encoding: .utf8) else {
            return fail("sync", "first Mac", "no settings file in the folder: \(files())")
        }
        if !text.contains("\"playSounds\"") || !text.contains("com.apple.mail") { fail("sync", "first Mac", "the file lacks the settings") }
        if text.contains(Host.current().localizedName ?? "\u{0}") || text.contains(NSUserName()) {
            fail("sync", "privacy", "the file names this Mac or its user")
        }
        if text.contains("shortcut") || text.contains("microphone") || text.contains("notesFolder") || text.contains("historyRetention") {
            fail("sync", "local", "a setting that stays on this Mac is in the file")
        }

        // The second Mac turns it on: it takes the folder's settings (AC3).
        let b = mac("B", folder: shared)
        b.settings.playSounds = true
        b.settings.typingWordsPerMinute = 90
        a.settings.historyRetention = .week
        b.settings.historyRetention = .forever
        b.settings.websiteTemplates = [WebsiteTemplate(host: "own.example", style: .short)]
        if b.settings.playSounds == a.settings.playSounds { fail("sync", "second Mac", "the check's start is wrong") }
        b.settings.syncSettings = true
        await settle(a, b)
        if b.settings.playSounds != false || b.settings.typingWordsPerMinute != 48 || b.settings.appTemplates.map(\.bundleID) != ["com.apple.mail"] {
            fail("sync", "second Mac", "it kept its own settings: sounds \(b.settings.playSounds), speed \(b.settings.typingWordsPerMinute)")
        }
        // How long dictations are kept stays on each Mac: a shorter time from another Mac would delete the history (#280).
        if b.settings.historyRetention != .forever { fail("sync", "history", "the joining Mac took over a shorter time") }
        a.settings.historyRetention = .off
        await settle(a, b)
        if b.settings.historyRetention != .forever { fail("sync", "history", "a change on one Mac reached the other's history") }
        if files().count != 2 { fail("sync", "second Mac", "the folder holds \(files())") }
        // A rule only the joining Mac had is kept, and reaches the first Mac.
        if b.settings.websiteTemplates.map(\.host) != ["own.example"] || a.settings.websiteTemplates.map(\.host) != ["own.example"] {
            fail("sync", "second Mac", "a rule of the joining Mac was lost: \(b.settings.websiteTemplates.map(\.host)), \(a.settings.websiteTemplates.map(\.host))")
        }

        // A change shows on the other Mac without a restart (AC4).
        a.settings.livePreview = !a.settings.livePreview
        await settle(a, b)
        if b.settings.livePreview != a.settings.livePreview { fail("sync", "change", "a change did not reach the other Mac") }

        // Apart: different settings both survive, the same one keeps the newer change, rules added on both are on
        // both (AC7, AC8).
        a.settings.smartSpacing = !a.settings.smartSpacing
        a.settings.typingWordsPerMinute = 66
        a.settings.websiteTemplates.append(WebsiteTemplate(host: "example.com", style: .short))
        b.settings.capitalizeSentenceStart = !b.settings.capitalizeSentenceStart
        await pause(0.05)
        b.settings.typingWordsPerMinute = 55
        b.settings.websiteTemplates.append(WebsiteTemplate(host: "example.org", style: .formal))
        await settle(a, b)
        if a.settings.capitalizeSentenceStart != b.settings.capitalizeSentenceStart || a.settings.smartSpacing != b.settings.smartSpacing {
            fail("sync", "apart", "a change made on one Mac was lost")
        }
        if a.settings.typingWordsPerMinute != 55 || b.settings.typingWordsPerMinute != 55 {
            let stamps = files().sorted().map { name -> String in
                let file = (try? Data(contentsOf: shared.appendingPathComponent(name))).flatMap(SettingsSync.decode)
                return "\(name): \(file?.values["typingWordsPerMinute"].map { "\($0.value ?? "-") \($0.changed.timeIntervalSince1970)" } ?? "none")"
            }
            fail("sync", "apart", "the newer change did not win: \(a.settings.typingWordsPerMinute), \(b.settings.typingWordsPerMinute); \(stamps)")
        }
        let hosts = Set(a.settings.websiteTemplates.map(\.host))
        if hosts != ["own.example", "example.com", "example.org"] || Set(b.settings.websiteTemplates.map(\.host)) != hosts {
            let entries = files().sorted().map { name -> String in
                let file = (try? Data(contentsOf: shared.appendingPathComponent(name))).flatMap(SettingsSync.decode)
                return "\(name): " + (file?.entries["websiteRules"] ?? [:]).sorted { $0.key < $1.key }
                    .map { "\($0.key)=\($0.value.value == nil ? "removed" : "on")@\($0.value.changed.timeIntervalSince1970)" }
                    .joined(separator: ",")
            }
            fail("sync", "rules", "rules added on both Macs: \(hosts), \(b.settings.websiteTemplates.map(\.host)); \(entries)")
        }
        // Removed on one Mac: gone on both, and it doesn't come back.
        a.settings.websiteTemplates.removeAll { $0.host == "example.com" }
        await settle(a, b)
        await settle(b, a)
        let left: Set<String> = ["own.example", "example.org"]
        if Set(a.settings.websiteTemplates.map(\.host)) != left || Set(b.settings.websiteTemplates.map(\.host)) != left {
            fail("sync", "rules", "a removed rule came back: \(a.settings.websiteTemplates.map(\.host)), \(b.settings.websiteTemplates.map(\.host))")
        }

        // A newer Murmeli's setting and rule style: not used here, not lost, still in the folder (AC10). A damaged
        // file changes nothing (AC12).
        var newer = SyncFile(device: "NEWER1")
        let later = Date().addingTimeInterval(60)
        newer.set("futureSetting", "true", at: later)
        newer.set("noteStyle", "\"poetic\"", at: later)
        // Written by a test build from before #280.
        newer.set("historyRetention", "\"off\"", at: later)
        newer.setEntry("appRules", id: "com.example.future", "{\"appName\":\"Future\",\"bundleID\":\"com.example.future\",\"style\":\"poetic\"}", at: later)
        try? SettingsSync.encode(newer).write(to: shared.appendingPathComponent(SettingsSync.fileName(device: "NEWER1")))
        try? Data("{\"format\":1,\"dev".utf8).write(to: shared.appendingPathComponent(SettingsSync.fileName(device: "BROKEN1")))
        let styleBefore = a.settings.noteStyle
        let speedBefore = a.settings.typingWordsPerMinute
        await settle(a, b)
        if a.settings.noteStyle != styleBefore || a.settings.appTemplates.contains(where: { $0.bundleID == "com.example.future" })
            || a.settings.typingWordsPerMinute != speedBefore {
            fail("sync", "newer", "a value this version can't use was used, or a damaged file changed something")
        }
        a.settings.playSounds = !a.settings.playSounds
        await settle(a, b)
        let ownFile = (try? String(contentsOf: shared.appendingPathComponent(fileA), encoding: .utf8)) ?? ""
        if !ownFile.contains("futureSetting") || !ownFile.contains("poetic") || !ownFile.contains("com.example.future") {
            fail("sync", "newer", "this Mac's file dropped what a newer Murmeli wrote")
        }

        if b.settings.historyRetention != .forever { fail("sync", "history", "a value of an older test build was used") }

        // An installation copied to a new Mac takes its own ID and syncs with the first one (#280).
        let copied = ThrowawayDefaults.make(prefix: "murmeli.check.sync.Copy")
        for (key, value) in a.defaults.dictionaryRepresentation() where !key.hasPrefix("perMac.") { copied.set(value, forKey: key) }
        let copySettings = AppSettings(defaults: copied)
        let copySync = SettingsSyncer(settings: copySettings, dictionaryStore: a.store, defaults: copied)
        DemoMode.keepAlive.append(contentsOf: [copySettings, copySync] as [AnyObject])
        let speedOnA = a.settings.typingWordsPerMinute, fileOnA = try? Data(contentsOf: shared.appendingPathComponent(fileA))
        if copySettings.syncDevice == a.settings.syncDevice { fail("sync", "copied Mac", "both Macs write the same file") }
        if AppSettings(defaults: copied).syncDevice != copySettings.syncDevice { fail("sync", "copied Mac", "the ID changes at every start") }
        copySync.start()
        await copySync.readNow()
        await copySync.readNow()
        if (try? Data(contentsOf: shared.appendingPathComponent(fileA))) != fileOnA || copySettings.typingWordsPerMinute != speedOnA
            || copySettings.websiteTemplates.contains(where: { $0.host == "example.com" }) {
            fail("sync", "copied Mac", "its start changed the first Mac's file or a setting, or a removed rule came back")
        }
        copySettings.typingWordsPerMinute = 77
        await pause(0.15)
        await copySync.readNow()
        await settle(a)
        if a.settings.typingWordsPerMinute != 77 { fail("sync", "copied Mac", "a change on the copy did not reach the first Mac") }
        copySync.stop()
        await settle(a, b)

        // Turned off: settings stay, later changes elsewhere no longer apply (AC13).
        b.settings.syncSettings = false
        let soundsB = b.settings.playSounds
        let speedB = b.settings.typingWordsPerMinute
        a.settings.typingWordsPerMinute = 101
        await settle(a, b)
        if b.settings.playSounds != soundsB || b.settings.typingWordsPerMinute != speedB {
            fail("sync", "off", "a Mac with sync off took a change")
        }
        // On again: the folder's settings, and a rule removed before stays removed on both (AC8).
        b.settings.syncSettings = true
        await settle(a, b)
        await settle(a, b)
        if b.settings.typingWordsPerMinute != 101 || b.settings.websiteTemplates.contains(where: { $0.host == "example.com" })
            || a.settings.websiteTemplates.contains(where: { $0.host == "example.com" }) {
            fail("sync", "on again", "speed \(b.settings.typingWordsPerMinute), rules \(b.settings.websiteTemplates.map(\.host)), \(a.settings.websiteTemplates.map(\.host))")
        }

        // A Mac joining while another Mac's file is still a placeholder waits, and writes nothing (AC3, AC11).
        let placeholder = shared.appendingPathComponent(".\(SettingsSync.fileName(device: "LATE1")).icloud")
        try? Data().write(to: placeholder)
        let filesBefore = files().count
        let c = mac("C", folder: shared)
        c.settings.typingWordsPerMinute = 33
        c.settings.syncSettings = true
        await settle(c)
        if files().count != filesBefore || !c.sync.isWaiting || c.settings.typingWordsPerMinute != 33 {
            fail("sync", "joining", "a Mac joined while a file was still downloading: \(files()), waiting \(c.sync.isWaiting)")
        }
        try? FileManager.default.removeItem(at: placeholder)
        await settle(c)
        if files().count != filesBefore + 1 || c.settings.typingWordsPerMinute != 101 || c.sync.isWaiting {
            fail("sync", "joining", "after the download the Mac did not join: \(files()), speed \(c.settings.typingWordsPerMinute)")
        }
        c.sync.stop()

        // A link with a settings file's name is no other Mac (D-154): what it points to is never taken.
        var planted = SyncFile(device: "LINK1")
        if let key = a.settings.syncedValues().first(where: { $0.value == "101" })?.key { planted.set(key, "77", at: Date(timeIntervalSinceNow: 60)) }
        let elsewhere = root.appendingPathComponent("Elsewhere.json"), link = shared.appendingPathComponent(SettingsSync.fileName(device: "LINK1"))
        try? SettingsSync.encode(planted).write(to: elsewhere)
        try? FileManager.default.createSymbolicLink(at: link, withDestinationURL: elsewhere)
        await settle(a)
        if planted.values.isEmpty || a.settings.typingWordsPerMinute != 101 {
            fail("sync", "link", "settings through a link: speed \(a.settings.typingWordsPerMinute), \(planted.values.count) planted")
        }
        try? FileManager.default.removeItem(at: link)

        // A copy of the dictionary a sync tool kept: shown, merged on request, gone afterwards (AC15).
        let dictionary = shared.appendingPathComponent("Dictionary.txt")
        try? "Kubernetes\n".write(to: dictionary, atomically: true, encoding: .utf8)
        try? "Kubernetes\nRaclette\n".write(to: shared.appendingPathComponent("Dictionary 2.txt"), atomically: true, encoding: .utf8)
        a.store.reloadNow()
        if a.store.copies != ["Dictionary 2.txt"] { return fail("sync", "copy", "the copy was not found: \(a.store.copies)") }
        let added = (try? await a.store.mergeCopy("Dictionary 2.txt")) ?? -1
        let merged = (try? String(contentsOf: dictionary, encoding: .utf8)) ?? ""
        if added != 1 || !merged.contains("Raclette") || FileManager.default.fileExists(atPath: shared.appendingPathComponent("Dictionary 2.txt").path)
            || !a.store.copies.isEmpty {
            fail("sync", "copy", "merge added \(added), the copy is \(a.store.copies)")
        }
        a.sync.stop()
        b.sync.stop()
    }

    /// The Murmeli folder (#200, D-107) with stand-in folders and throwaway settings: an installation from before moves
    /// in (the dictionary copied, notes moved, a taken name kept, this Mac's sync file moved, the old dictionary still
    /// there), settings sync reads the folder's `Settings`, a folder whose dictionary is there already keeps it, a move
    /// that can't make its folders changes nothing, and a meeting holds the move.
    private static func checkMurmeliFolder() async {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("murmeli-check-folder-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: base) }
        func folder(_ name: String) -> URL {
            let url = base.appendingPathComponent(name, isDirectory: true)
            try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            return url
        }
        func write(_ text: String, _ url: URL) { try? Data(text.utf8).write(to: url) }
        func read(_ url: URL) -> String? { try? String(contentsOf: url, encoding: .utf8) }
        let suite = "murmeli-check-folder-\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suite) else { return fail("folder", "setup", "no defaults") }
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = AppSettings(defaults: defaults)
        let support = folder("Support"), shared = folder("Shared"), oldNotes = folder("Old notes")
        write("Raclette\n", support.appendingPathComponent("Dictionary.txt"))
        let store = DictionaryStore(fileURL: support.appendingPathComponent("Dictionary.txt"), folder: shared)
        settings.dictionaryFolder = shared.path
        settings.notesFolder = oldNotes.path
        settings.syncSettings = true
        let sync = SettingsSyncer(settings: settings, dictionaryStore: store, defaults: defaults)
        DemoMode.keepAlive.append(contentsOf: [store, sync] as [AnyObject])
        let model = sync.folders
        model.trash = { try FileManager.default.removeItem(at: $0) }
        write("Garage\n", oldNotes.appendingPathComponent("2026-12-07 14.40 Garage.md"))
        write("Plan\n", oldNotes.appendingPathComponent("2026-12-07 14.32 Plan.md"))
        // Not a note of Murmeli's: it stays (#285).
        write("Mine\n", oldNotes.appendingPathComponent("README.md"))
        let ownSync = shared.appendingPathComponent(SettingsSync.fileName(device: settings.syncDevice))
        write("{}", ownSync)
        let root = base.appendingPathComponent("Murmeli", isDirectory: true)
        // A note of the same name already there keeps its text; the moved one gets " 2".
        try? FileManager.default.createDirectory(at: root.appendingPathComponent("Notes"), withIntermediateDirectories: true)
        write("Theirs\n", root.appendingPathComponent("Notes/2026-12-07 14.40 Garage.md"))
        let sharedDictionary = read(shared.appendingPathComponent("Dictionary.txt"))
        // Nor is a link with a note's name (D-154).
        try? FileManager.default.createSymbolicLink(at: oldNotes.appendingPathComponent("2026-12-07 15.00 Call.md"),
                                                    withDestinationURL: oldNotes.appendingPathComponent("README.md"))
        if await model.notesToMove() != 2 { fail("folder", "move", "counted \(await model.notesToMove()) notes, expected 2") }

        // A meeting holds the move.
        model.isBusy = { true }
        if await model.use(root) || settings.murmeliFolder != nil { fail("folder", "meeting", "moved during a meeting") }
        model.isBusy = { false }

        guard await model.use(root) else { return fail("folder", "move", "failed: \(model.failure ?? "")") }
        let layout = MurmeliFolder.Layout(root: root)
        if settings.murmeliFolder != root.path || settings.notesFolder != layout.notes.path
            || store.fileURL != layout.dictionary.appendingPathComponent("Dictionary.txt") {
            fail("folder", "move", "in use: dictionary \(store.fileURL.path), notes \(settings.notesFolder ?? "none")")
        }
        if read(layout.dictionary.appendingPathComponent("Dictionary.txt")) != sharedDictionary
            || read(shared.appendingPathComponent("Dictionary.txt")) != sharedDictionary {
            fail("folder", "move", "the dictionary was not copied, or the old one is gone")
        }
        let notes = Set((try? FileManager.default.contentsOfDirectory(atPath: layout.notes.path)) ?? [])
        if notes != ["2026-12-07 14.40 Garage.md", "2026-12-07 14.40 Garage 2.md", "2026-12-07 14.32 Plan.md"]
            || read(layout.notes.appendingPathComponent("2026-12-07 14.40 Garage.md")) != "Theirs\n"
            || model.report != MurmeliFolderModel.Report(notesMoved: 2, notMoved: [], usedExistingDictionary: false) {
            fail("folder", "move", "notes \(notes.sorted()), report \(String(describing: model.report))")
        }
        if read(oldNotes.appendingPathComponent("README.md")) != "Mine\n" { fail("folder", "move", "a file that is no note was moved") }
        if FileManager.default.fileExists(atPath: ownSync.path)
            || !FileManager.default.fileExists(atPath: layout.settings.appendingPathComponent(ownSync.lastPathComponent).path) {
            fail("folder", "move", "this Mac's sync file was not moved")
        }
        if sync.folder != layout.settings || !sync.isOn { fail("folder", "sync", "syncs through \(sync.folder?.path ?? "nothing")") }

        // Change… to a folder whose dictionary is there already (another Mac's): it is used as it is.
        let other = base.appendingPathComponent("Other", isDirectory: true)
        try? FileManager.default.createDirectory(at: other.appendingPathComponent("Dictionary"), withIntermediateDirectories: true)
        write("Fondue\n", other.appendingPathComponent("Dictionary/Dictionary.txt"))
        if !(await model.use(other)) || read(other.appendingPathComponent("Dictionary/Dictionary.txt")) != "Fondue\n"
            || model.report?.usedExistingDictionary != true || model.report?.notesMoved != 3 {
            fail("folder", "change", "report \(String(describing: model.report)), failure \(model.failure ?? "")")
        }

        // A source that can't be reached, a folder too broad, and the setup step that moves nothing.
        let away = base.appendingPathComponent("Away", isDirectory: true)
        settings.notesFolder = away.path
        if await model.use(base.appendingPathComponent("Third")) || settings.murmeliFolder != other.path {
            fail("folder", "unreachable", "moved from a notes folder that is gone")
        }
        settings.notesFolder = MurmeliFolder.Layout(root: other).notes.path
        if await model.use(FileManager.default.homeDirectoryForCurrentUser) { fail("folder", "broad", "home became the Murmeli folder") }
        let fresh = base.appendingPathComponent("Fresh", isDirectory: true)
        if !(await model.use(fresh, moving: false)) || model.report != nil
            || ((try? FileManager.default.contentsOfDirectory(atPath: MurmeliFolder.Layout(root: other).notes.path))?.count ?? 0) != 3 {
            fail("folder", "setup", "the setup step moved notes: \(String(describing: model.report))")
        }

        // Folders that can't be made: nothing changes.
        let blocked = base.appendingPathComponent("blocked")
        write("not a folder", blocked)
        if await model.use(blocked) || settings.murmeliFolder != fresh.path || model.failure == nil {
            fail("folder", "failure", "a failed move changed the folder: \(settings.murmeliFolder ?? "none")")
        }
        model.failure = nil
        await checkDefaultFolder(model: model, settings: settings, sync: sync, store: store, base: base)
        sync.stop()
    }

    /// A note always editable like a notebook (#199, D-106), with answers given without a dialog: shown ready to type
    /// in, saved after a pause and on leaving to the same file with one line break at the end, renamed after its first
    /// line on leaving (date kept, never over another file), a new note getting a file only with text, a note changed
    /// elsewhere shown fresh or, when you typed too, your text saved as a new note next to it, a deleted note not made
    /// again, a failed save asking before leaving, Markdown styled with its signs kept, and a long note read off the
    /// main thread.
    private static func checkNoteDetail(settings: AppSettings) async {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("murmeli-check-detail-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let (note, notesFolder) = (settings.note, settings.notesFolder)
        defer { (settings.note, settings.notesFolder) = (note, notesFolder) }
        // Notes are written by hand also with the voice note shortcut off (#185).
        settings.note = nil
        settings.notesFolder = folder.path
        let store = NoteStore(settings: settings)
        let detail = NoteDetailModel(noteStore: store)
        detail.savePause = .milliseconds(200)
        DemoMode.keepAlive.append(contentsOf: [store, detail] as [AnyObject])
        func file(_ name: String, _ text: String) -> URL {
            let url = folder.appendingPathComponent(name)
            try? Data(text.utf8).write(to: url)
            return url
        }
        func read(_ url: URL) -> String? { try? String(contentsOf: url, encoding: .utf8) }
        func names() -> Set<String> { Set((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []) }
        func shown(_ url: URL) async -> Bool {
            detail.show([url])
            _ = await waitUntil { detail.content != .loading }
            return detail.content == .note
        }

        // Shown ready to type in, no edit mode (AC1).
        let plain = file("2026-12-07 14.40 Garage.md", "Garage\n\nCall the garage.\nAsk about the tires.\n")
        guard await shown(plain), detail.text == read(plain) else {
            return fail("notes", "shown", "the note was not shown in the editor: \(detail.content)")
        }
        // Several and none.
        let other = file("2026-12-07 14.32 Plan.md", "# Plan\n\n- **milk**\n")
        detail.show([plain, other])
        if detail.content != .several(2) { fail("notes", "several", "\(detail.content)") }
        detail.show([])
        if detail.content != .none { fail("notes", "none", "\(detail.content)") }

        // Typing saves after a pause to the same file, one line break at the end (AC2).
        _ = await shown(plain)
        detail.text = "Garage\n\nCall the garage.\nAsk about the brakes.\n\n\n"
        if detail.status == .saved { fail("notes", "autosave", "saved before the pause") }
        _ = await waitUntil(timeout: 3) { detail.status == .saved }
        if read(plain) != "Garage\n\nCall the garage.\nAsk about the brakes.\n" {
            fail("notes", "autosave", "file holds \(read(plain).debugDescription), status \(detail.status)")
        }
        if names() != [plain.lastPathComponent, other.lastPathComponent] { fail("notes", "autosave", "the folder holds \(names())") }
        // Leaving saves at once, without a question.
        detail.text = "Garage\n\nSaved on leaving.\n"
        detail.askToLeaveUnsaved = { fail("notes", "leave", "asked although the save worked"); return false }
        if !detail.mayLeave() || read(plain) != "Garage\n\nSaved on leaving.\n" { fail("notes", "leave", "leaving didn't save") }

        // The first line names the file when you leave the note: date kept, never over another file (owner's decision).
        _ = file("2026-12-07 14.40 Workshop.md", "Workshop\n")
        _ = await shown(plain)
        detail.text = "Workshop\n\nSaved on leaving.\n"
        var renamedTo: URL?
        detail.onFilesChanged = { renamedTo = $0 }
        _ = detail.mayLeave()
        if renamedTo?.lastPathComponent != "2026-12-07 14.40 Workshop 2.md" || FileManager.default.fileExists(atPath: plain.path)
            || read(folder.appendingPathComponent("2026-12-07 14.40 Workshop.md")) != "Workshop\n" {
            fail("notes", "rename", "renamed to \(renamedTo?.lastPathComponent ?? "nothing"); folder \(names().sorted())")
        }
        let renamed = folder.appendingPathComponent("2026-12-07 14.40 Workshop 2.md")
        // #285: only upper and lower case changed: that title, no " 2", since the taken name is the note's own file.
        let cased = file("2026-12-06 08.00 Call garage.md", "Call garage\n")
        _ = await shown(cased)
        detail.text = "call garage\n"
        _ = detail.mayLeave()
        let spelled = names().filter { $0.hasPrefix("2026-12-06 08.00") }
        if spelled != ["2026-12-06 08.00 call garage.md"] { fail("notes", "rename", "a change of case gave \(spelled.sorted())") }
        // Only viewed, not typed in: an older note whose first line differs from its file name keeps its name.
        let old = file("2026-12-01 09.00 Garage tires.md", "Call the garage tomorrow about the tires.\n")
        _ = await shown(old)
        _ = detail.mayLeave()
        if !FileManager.default.fileExists(atPath: old.path) { fail("notes", "rename", "viewing a note renamed it: \(names().sorted())") }
        // A note a meeting still writes is not renamed under it.
        detail.isBeingWritten = { $0.lastPathComponent == renamed.lastPathComponent }
        _ = await shown(renamed)
        detail.text = "Meeting\n\nStill being written.\n"
        _ = detail.mayLeave()
        if !FileManager.default.fileExists(atPath: renamed.path) { fail("notes", "rename", "a note a meeting writes was renamed") }
        detail.isBeingWritten = { _ in false }

        // A new note: a file only once it has text, named after its first line, never over another (AC3).
        let before = names()
        detail.newNote()
        if detail.content != .note || !detail.isNew { fail("notes", "new", "\(detail.content)") }
        detail.text = "   \n"
        _ = detail.mayLeave()
        if names() != before { fail("notes", "new", "an empty new note wrote a file") }
        var created: [URL] = []
        detail.onFilesChanged = { if let url = $0 { created.append(url) } }
        for _ in 0..<2 {
            detail.newNote()
            detail.text = "# Shopping list\n- milk"
            _ = await waitUntil(timeout: 3) { detail.status == .saved }
        }
        if created.count != 2 || Set(created).count != 2 || !created.allSatisfy({ $0.lastPathComponent.contains(" Shopping list") }) {
            fail("notes", "new", "saved as \(created.map(\.lastPathComponent)), expected two files named Shopping list")
        }
        if store.lastNote != created.last { fail("notes", "new", "the list was not told about the new note") }
        // Typing on in the new note writes the same file.
        detail.text += "\n- eggs"
        _ = detail.save()
        if let last = created.last, read(last)?.contains("eggs") != true || created.count != 2 {
            fail("notes", "new", "typing on made another file: \(names().sorted())")
        }

        // No save by the pause while the other app changes the note.
        detail.savePause = .seconds(60)
        // Changed elsewhere and not typed in: the new text shows (AC11).
        _ = await shown(other)
        try? await Task.sleep(for: .milliseconds(1100))
        _ = file(other.lastPathComponent, "# Plan\n\nchanged in another app\n")
        detail.refreshFromDisk()
        if detail.text != "# Plan\n\nchanged in another app\n" { fail("notes", "changed", "shown \(detail.text.debugDescription)") }
        // Changed elsewhere while you typed: theirs stays, yours is saved as a new note next to it (owner's decision).
        detail.text = "# Plan\n\nmine"
        try? await Task.sleep(for: .milliseconds(1100))
        _ = file(other.lastPathComponent, "# Plan\n\ntheirs\n")
        let beforeConflict = names()
        if !detail.save() || read(other) != "# Plan\n\ntheirs\n" || detail.status != .savedAsCopy {
            fail("notes", "conflict", "theirs \(read(other).debugDescription), status \(detail.status)")
        }
        let copies = names().subtracting(beforeConflict)
        if copies.count != 1 || copies.first.map({ read(folder.appendingPathComponent($0)) }) != "# Plan\n\nmine\n" {
            fail("notes", "conflict", "mine was saved as \(copies.sorted())")
        }
        // In the same second, on a disk that keeps whole seconds: the text tells, not the date.
        let wholeSecond = Date(timeIntervalSince1970: 1_800_000_000)
        try? FileManager.default.setAttributes([.modificationDate: wholeSecond], ofItemAtPath: other.path)
        if await shown(other), detail.loaded?.modified == wholeSecond {
            detail.text = "# Plan\n\nmine, same second"
            _ = file(other.lastPathComponent, "# Plan\n\ntheirs, same second\n")
            try? FileManager.default.setAttributes([.modificationDate: wholeSecond], ofItemAtPath: other.path)
            _ = detail.save()
            if read(other) != "# Plan\n\ntheirs, same second\n" || detail.status != .savedAsCopy {
                fail("notes", "conflict", "a change in the same second was overwritten")
            }
        } else {
            fail("notes", "conflict", "the note's date could not be set to a whole second")
        }

        // Deleted elsewhere while typed in: not written again, the text kept, said so (AC12).
        let doomed = file("2026-12-07 16.00 Doomed.md", "Doomed\n")
        _ = await shown(doomed)
        try? FileManager.default.removeItem(at: doomed)
        detail.text = "Doomed\n\nLost?"
        detail.askToLeaveUnsaved = { false }
        if detail.save() || FileManager.default.fileExists(atPath: doomed.path) || detail.status != .gone
            || detail.text != "Doomed\n\nLost?" {
            fail("notes", "gone", "a deleted note was written again or its text dropped: \(detail.status)")
        }
        // A save that fails asks before leaving; Stay keeps the note.
        if detail.mayLeave() { fail("notes", "gone", "left a note whose text couldn't be saved without asking") }
        detail.askToLeaveUnsaved = { true }
        if !detail.mayLeave() { fail("notes", "gone", "Leave anyway didn't leave") }
        // Not typed in: the note says it is gone.
        let gone = file("2026-12-07 16.10 Gone.md", "Gone\n")
        _ = await shown(gone)
        try? FileManager.default.removeItem(at: gone)
        detail.refreshFromDisk()
        if detail.content != .gone { fail("notes", "gone", "\(detail.content), expected gone") }

        // Not text: a message, no editor.
        let binary = folder.appendingPathComponent("2026-12-07 15.00 Binary.md")
        try? Data([0xFF, 0xFE, 0x00, 0xC3, 0x28]).write(to: binary)
        detail.show([binary])
        _ = await waitUntil { detail.content != .loading }
        if detail.content != .unreadable { fail("notes", "unreadable", "\(detail.content)") }

        // Dictate into this note (#199, AC13), with a stand-in dictation: the text at the cursor, spaced as typed,
        // saved like typing; pressed again it ends; while another dictation runs the button waits; a note left while
        // dictated into gets the text at its end.
        var pending: ((String) -> Void)?
        var presses = 0
        detail.dictate = { insert in presses += 1; pending = insert }
        let dictated = file("2026-12-07 17.00 Dictated.md", "Dictated\n\nCall Anna.\n")
        _ = await shown(dictated)
        let editor = NoteTextViewWithCopy(frame: NSRect(x: 0, y: 0, width: 300, height: 200))
        editor.string = detail.text
        detail.insertAtCursor = { NoteTextView.insert($0, into: editor) }
        editor.setSelectedRange(NSRange(location: ("Dictated\n\nCall Anna." as NSString).length, length: 0))
        detail.dictateHere()
        pending?("Ask about the tires.")
        if editor.string != "Dictated\n\nCall Anna. Ask about the tires.\n" {
            fail("notes", "dictate", "the editor holds \(editor.string.debugDescription)")
        }
        detail.dictation = .intoNote
        detail.canStopDictation = true
        detail.dictateHere()
        if presses != 2 { fail("notes", "dictate", "a second press didn't end the dictation: \(presses) presses") }
        detail.dictation = .busy
        detail.dictateHere()
        if presses != 2 { fail("notes", "dictate", "the button started a dictation while another one ran") }
        detail.dictation = .idle
        detail.canStopDictation = false
        detail.insertAtCursor = nil
        detail.text = editor.string
        _ = detail.save()
        if read(dictated) != "Dictated\n\nCall Anna. Ask about the tires.\n" { fail("notes", "dictate", "saved \(read(dictated).debugDescription)") }
        detail.dictateHere()
        _ = detail.mayLeave()
        detail.show([other])
        _ = await waitUntil { detail.content != .loading }
        pending?("And the brakes.")
        if read(dictated) != "Dictated\n\nCall Anna. Ask about the tires.\nAnd the brakes.\n" || detail.text.contains("brakes") {
            fail("notes", "dictate", "a note left while dictated into holds \(read(dictated).debugDescription)")
        }
        detail.dictate = nil

        // Markdown styled while typing, its signs kept and dimmed (owner's decision on #199).
        let storage = NSTextStorage(string: "# Plan\n- **milk** and `code`\n> quote")
        NoteStyler.style(storage, in: NSRange(location: 0, length: storage.length))
        let headingSize = (storage.attribute(.font, at: 2, effectiveRange: nil) as? NSFont)?.pointSize ?? 0
        let boldFont = storage.attribute(.font, at: (storage.string as NSString).range(of: "milk").location, effectiveRange: nil) as? NSFont
        let signColor = storage.attribute(.foregroundColor, at: (storage.string as NSString).range(of: "**").location, effectiveRange: nil) as? NSColor
        if storage.string != "# Plan\n- **milk** and `code`\n> quote" || headingSize <= NoteStyler.body.pointSize
            || boldFont?.fontDescriptor.symbolicTraits.contains(.bold) != true
            || signColor?.usingColorSpace(.sRGB) != NSColor.look(.textSecondary).usingColorSpace(.sRGB) {
            fail("notes", "styled", "heading \(headingSize) pt, bold \(String(describing: boldFont)), sign \(String(describing: signColor))")
        }
        // #272 (D-138): a turn's name is bold only on the Meetings page; a note on the Notes page that looks like one isn't.
        func nameBold(_ turnNames: Bool) -> Bool {
            let turn = NSTextStorage(string: "Plan\nCall (9:30): agenda")
            NoteStyler.style(turn, in: NSRange(location: 0, length: turn.length), turnNames: turnNames)
            let font = turn.attribute(.font, at: 6, effectiveRange: nil) as? NSFont
            return font?.fontDescriptor.symbolicTraits.contains(.bold) == true
        }
        if nameBold(false) || !nameBold(true) { fail("notes", "styled", "a turn's name: bold on Notes \(nameBold(false)), on Meetings \(nameBold(true))") }

        // Copied as plain text, a line separator is a line break again.
        let copyView = NoteTextViewWithCopy(frame: NSRect(x: 0, y: 0, width: 200, height: 100))
        copyView.string = "Main street 1\u{2028}8000 Zurich"
        copyView.selectAll(nil)
        let board = NSPasteboard(name: NSPasteboard.Name("murmeli-check-\(UUID().uuidString)"))
        board.clearContents()
        let wrote = copyView.writeSelection(to: board, types: copyView.writablePasteboardTypes)
        if board.string(forType: .string) != "Main street 1\n8000 Zurich" {
            fail("notes", "copy", "copied as \(board.string(forType: .string).debugDescription), written \(wrote), selected \(copyView.selectedRange())")
        }
        board.releaseGlobally()

        // Leaving Notes in the sidebar waits for the note to be saved, and a deselecting click stays.
        if MainWindowView.sectionChange(from: .notes, to: .history, mayLeave: { false }) != nil
            || MainWindowView.sectionChange(from: .notes, to: .history, mayLeave: { true }) != .history
            || MainWindowView.sectionChange(from: .notes, to: nil, mayLeave: { true }) != nil
            || MainWindowView.sectionChange(from: .history, to: .notes, mayLeave: { false }) != .notes {
            fail("notes", "leave", "the sidebar left Notes before the note was saved, or emptied the window")
        }

        // A long note is read off the main thread and styled in its editor (AC15).
        let long = file("2026-12-07 15.10 Long.md", (1...5000).map { "- line \($0) with **bold** text" }.joined(separator: "\n"))
        // The quickest of three: reading on the main thread would hold it each time, a hiccup of a busy Mac doesn't.
        var held = Double.infinity
        for _ in 0..<3 {
            detail.show([])
            await pause(0.1)
            let started = CACurrentMediaTime()
            detail.show([long])
            held = min(held, CACurrentMediaTime() - started)
            _ = await waitUntil(timeout: 20) { detail.content != .loading }
        }
        if held > 0.05 { fail("notes", "long", String(format: "showing held the main thread %.0f ms", held * 1000)) }
        if detail.text.count < 5000 * 10 { fail("notes", "long", "the long note was not loaded") }
        let typing = NoteTextViewWithCopy(frame: NSRect(x: 0, y: 0, width: 400, height: 400))
        typing.string = detail.text
        typing.textStorage.map { NoteStyler.style($0, in: NSRange(location: 0, length: $0.length)) }
        let host = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 400), styleMask: .borderless, backing: .buffered, defer: false)
        host.isReleasedWhenClosed = false
        host.contentView = typing
        typing.display()
        // Each keystroke styled, laid out and drawn (#214, AC23).
        var keystrokes: [Double] = []
        for _ in 0..<20 {
            let edit = CACurrentMediaTime()
            typing.textStorage?.replaceCharacters(in: NSRange(location: 20, length: 0), with: "x")
            typing.textStorage.map { NoteStyler.style($0, in: NSRange(location: 20, length: 1)) }
            typing.display()
            keystrokes.append(CACurrentMediaTime() - edit)
        }
        let p90 = keystrokes.sorted()[keystrokes.count * 9 / 10 - 1]
        if p90 > 0.05 { fail("notes", "long", String(format: "a keystroke held the main thread %.0f ms (P90)", p90 * 1000)) }

        // The folder gone: no new note is written and no folder is made (AC14).
        try? FileManager.default.removeItem(at: folder)
        detail.newNote()
        detail.text = "Nowhere"
        if detail.save() || FileManager.default.fileExists(atPath: folder.path) {
            fail("notes", "folder gone", "a new note was written or the folder made again")
        }
        if case .failed = detail.status {} else { fail("notes", "folder gone", "no reason shown: \(detail.status)") }
        detail.show([])
    }

    /// Transcribing files (#117, D-78), without the model: only audio and video files are taken; a damaged file says
    /// why in its own window; a file waits for the speech model, the next one waits for it, and closing a window or
    /// Cancel stops its file and closes nothing else.
    private static func checkFileTranscription() async {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("murmeli-demo-files-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let text = folder.appendingPathComponent("notes.txt"), broken = folder.appendingPathComponent("broken.wav")
        let first = folder.appendingPathComponent("first.wav"), second = folder.appendingPathComponent("second.wav")
        try? Data("not audio".utf8).write(to: text)
        try? Data("not audio".utf8).write(to: broken)
        for url in [first, second] { try? silentWAV(seconds: 2).write(to: url) }

        for (url, expected) in [(text, false), (folder, false), (first, true), (broken, true)]
        where FileTranscriptWindows.accepts(url) != expected {
            fail("files", url.lastPathComponent, "accepted is \(!expected), expected \(expected)")
        }
        let windows = FileTranscriptWindows(engine: TranscriptionEngine()) {
            .init(dictionary: .empty, languages: ["en"], removeDisfluencies: true, usage: LanguageUsage())
        }
        let refused = windows.transcribe([text], activating: false)
        if !refused.isEmpty { fail("files", "refused", "a text file opened a window") }

        guard let damaged = windows.transcribe([broken], activating: false).first else {
            return fail("files", "damaged", "no window for a damaged .wav")
        }
        _ = await waitUntil { damaged.isFinished }
        if case let .failed(message, _) = damaged.phase, message.contains("Murmeli") {} else {
            fail("files", "damaged", "phase \(damaged.phase), expected the can't-read message")
        }
        let titles = NSApp.windows.filter(\.isVisible).map(\.title)
        if !titles.contains("broken.wav") { fail("files", "damaged", "no window titled broken.wav in \(titles)") }

        let waiting = windows.transcribe([first, second], activating: false)
        guard waiting.count == 2 else { return fail("files", "two", "\(waiting.count) windows for two files") }
        _ = await waitUntil { waiting[0].phase == .waitingForModel }
        if waiting[0].phase != .waitingForModel { fail("files", "model", "phase \(waiting[0].phase), expected waiting for the model") }
        if waiting[1].phase != .queued { fail("files", "queue", "second file \(waiting[1].phase), expected waiting for the first") }
        // Cancel in the first window stops the first; the second then waits for the model in its turn.
        waiting[0].cancel()
        _ = await waitUntil { waiting[1].phase == .waitingForModel }
        if waiting[0].phase != .canceled { fail("files", "cancel", "first file \(waiting[0].phase) after Cancel") }
        if waiting[1].phase != .waitingForModel { fail("files", "queue", "second file \(waiting[1].phase) after the first was canceled") }
        // Closing the second's window stops it and leaves the others open.
        NSApp.windows.first { $0.isVisible && $0.title == "second.wav" }?.close()
        if waiting[1].phase != .canceled { fail("files", "close", "second file \(waiting[1].phase) after its window closed") }
        if !NSApp.windows.contains(where: { $0.isVisible && $0.title == "first.wav" }) {
            fail("files", "close", "closing one file's window closed another")
        }
        windows.closeAll()
        if NSApp.windows.contains(where: { $0.isVisible && $0.title.hasSuffix(".wav") }) {
            fail("files", "close", "a file window is still open")
        }
    }

    /// A 16 kHz mono WAV file of silence.
    private static func silentWAV(seconds: Double) -> Data {
        let samples = Int(16_000 * seconds)
        var data = Data()
        func append<T: FixedWidthInteger>(_ value: T) { withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) } }
        data.append(contentsOf: Array("RIFF".utf8)); append(UInt32(36 + samples * 2))
        data.append(contentsOf: Array("WAVEfmt ".utf8)); append(UInt32(16)); append(UInt16(1)); append(UInt16(1))
        append(UInt32(16_000)); append(UInt32(32_000)); append(UInt16(2)); append(UInt16(16))
        data.append(contentsOf: Array("data".utf8)); append(UInt32(samples * 2))
        data.append(Data(count: samples * 2))
        return data
    }

    /// The snippet sheet (#108): a text field for several lines (its Add button has no Return key, so Return starts a
    /// new line; a window in the background can't be sent keys reliably). An empty dictionary says "No snippets yet".
    private static func checkSnippetEditor() async {
        UIProbe.reset()
        let editor = HostingWindowController(title: "Editor", size: NSSize(width: 380, height: 300),
                                             minimumSize: NSSize(width: 380, height: 200)) {
            SnippetTextEditor(text: "", save: { _ in nil }, cancel: {})
        }
        DemoMode.keepAlive.append(editor)
        editor.show(activating: false)
        await pause(0.5)
        editor.window?.close()
        if UIProbe.count("dictionary.snippetText") != 1 { fail("dictionary", "snippet", "no text field for the snippet's text") }
        UIProbe.reset()
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("murmeli-check-\(UUID().uuidString)").appendingPathComponent("Dictionary.txt")
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? "Kubernetes\n".write(to: url, atomically: true, encoding: .utf8)
        let store = DictionaryStore(fileURL: url)
        let stats = StatsStore(defaults: ThrowawayDefaults.make(prefix: "murmeli.check.snippets"))
        let engine = TranscriptionEngine()
        let settings = AppSettings(defaults: ThrowawayDefaults.make(prefix: "murmeli.check.snippets.settings"))
        let controller = HostingWindowController(title: "Dictionary", size: NSSize(width: 560, height: 520), minimumSize: NSSize(width: 460, height: 360)) {
            DictionaryPane(settings: settings, dictionaryStore: store,
                           corrections: .throwaway(dictionaryStore: store), stats: stats)
        }
        DemoMode.keepAlive.append(contentsOf: [store, stats, engine, settings, controller] as [AnyObject])
        controller.show(activating: false)
        await pause(0.6)
        controller.window?.close()
        if UIProbe.seen["dictionary.snippets"] != ["empty"] {
            fail("dictionary", "snippets", "an empty list showed \(UIProbe.seen["dictionary.snippets"]?.sorted() ?? []), expected empty")
        }
    }

    private static func firstTable(in view: NSView) -> NSTableView? {
        if let table = view as? NSTableView { return table }
        for subview in view.subviews { if let table = firstTable(in: subview) { return table } }
        return nil
    }

    // MARK: - Deleted model files (#83)

    /// A speech model whose files were deleted while Murmeli runs: Settings → Languages says so instead of
    /// "Ready". A normal ready model never shows it (checked with the other panes' engine here too).
    private static func checkDeletedModel(settings: AppSettings, defaults: UserDefaults) async {
        let usage = LanguageUsageStore(defaults: defaults)
        for filesDeleted in [false, true] {
            let engine = TranscriptionEngine()
            engine.showStateForPreview(.ready, filesDeleted: filesDeleted)
            let controller = SettingsWindowController { _ in
                AnyView(LanguagesPane(settings: settings, engine: engine, languageUsage: usage))
            }
            DemoMode.keepAlive.append(contentsOf: [engine, controller] as [AnyObject])
            UIProbe.reset()
            controller.show(.languages, activating: false)
            await pause(0.7)
            let shown = UIProbe.count("languages.filesDeleted")
            if shown != (filesDeleted ? 1 : 0) {
                fail("settings", "languages", filesDeleted ? "deleted model files not shown" : "a ready model shown as deleted")
            }
            if engine.modelOnDisk == filesDeleted {
                fail("settings", "languages", "Show model files is \(filesDeleted ? "on" : "off") for files \(filesDeleted ? "deleted" : "on disk")")
            }
            controller.window?.close()
        }
    }

    // MARK: - Menu

    private static func checkMenu(settings: AppSettings, defaults: UserDefaults) async {
        let engine = TranscriptionEngine()
        engine.showStateForPreview(.ready)
        let stats = StatsStore(defaults: defaults)
        var sample = DictationStats()
        for index in 0..<12 {
            sample.record(text: Array(repeating: "Wort", count: 30).joined(separator: " "), speakingSeconds: 12,
                          at: Date().addingTimeInterval(-Double(index) * 600))
        }
        stats.showForPreview(sample)
        let history = HistoryStore(retention: .week, directory: nil)
        history.showForPreview(DictationHistory(entries: (0..<12).map {
            .init(date: Date().addingTimeInterval(-Double($0) * 300), text: "Diktat Nummer \($0 + 1)", appName: "Notes")
        }))
        let dictionaryStore = DictionaryStore(fileURL: FileManager.default.temporaryDirectory
            .appendingPathComponent("murmeli-check-\(UUID().uuidString)").appendingPathComponent("Dictionary.txt"))
        let hotkeys = HotkeyManager()
        let dictation = DictationController(
            settings: settings, engine: engine, dictionaryStore: dictionaryStore,
            permissions: Permissions(preview: .authorized, accessibility: true), hotkeys: hotkeys,
            overlay: OverlayController(), stats: stats, history: history,
            languageUsage: LanguageUsageStore(defaults: defaults))
        // One word added from corrections not seen yet: the menu says so (#77).
        let corrections = CorrectionStore.throwaway(dictionaryStore: dictionaryStore, added: [.term("Brönnimann")],
                                                    seen: false)
        let controller = StatusItemController(
            settings: settings, engine: engine, dictation: dictation, dictionaryStore: dictionaryStore,
            stats: stats, history: history, updater: Updater(preview: true), openSettings: {}, openHistory: {},
            corrections: corrections,
            notes: NoteStore(settings: settings, defaultFolder: FileManager.default.temporaryDirectory
                .appendingPathComponent("murmeli-check-notes-\(UUID().uuidString)", isDirectory: true)))
        DemoMode.keepAlive.append(contentsOf: [engine, stats, history, dictionaryStore, hotkeys, dictation,
                                               controller, corrections] as [AnyObject])
        // With a note shortcut set, the menu offers the notes (#85).
        let noteShortcut = settings.note
        settings.note = .defaultNote
        defer { settings.note = noteShortcut }

        let menu = NSMenu()
        UIProbe.reset()
        controller.menuNeedsUpdate(menu)
        if !(menu.items.first?.view is NSHostingView<StatsMenuView>) {
            fail("menu", "statistics", "the first item is not the statistics")
        }
        let titles = menu.items.map(\.title)
        // The tidier menu (#183): from Start dictation on, these entries in these groups, and no others.
        if let start = menu.items.firstIndex(where: { $0.title == String(localized: "Start dictation") }) {
            let shown = menu.items[start...].map { $0.isSeparatorItem ? "—" : $0.title }
            let expected = [
                String(localized: "Start dictation"), String(localized: "Copy last dictation"), String(localized: "History"),
                "—",
                String(localized: "Record meeting…"), String(localized: "Transcribe file…"),
                String(localized: "Open last note"),
                "—",
                String(localized: "Words added from your corrections: \(1)"), String(localized: "Open \(AppInfo.name)…"),
                String(localized: "Settings…"),
                "—",
                String(localized: "Quit \(AppInfo.name)"),
            ]
            if shown != expected { fail("menu", "items", "shows \(shown), expected \(expected)") }
        } else {
            fail("menu", "items", "no Start dictation")
        }
        // Meetings are marked beta with macOS's own badge, and nothing else is (#267, D-134).
        let badged = menu.items.filter { $0.badge != nil }.map(\.title)
        if badged != [String(localized: "Record meeting…")]
            || menu.items.first(where: { $0.title == String(localized: "Record meeting…") })?.badge?.stringValue != String(localized: "Beta") {
            fail("menu", "beta", "badges on \(badged), expected Beta on Record meeting… only")
        }
        // And on Stop meeting while one records.
        let wasRecording = controller.isMeetingRecording
        controller.isMeetingRecording = { true }
        let recordingMenu = NSMenu()
        controller.menuNeedsUpdate(recordingMenu)
        controller.isMeetingRecording = wasRecording
        let stopBadges = recordingMenu.items.filter { $0.badge != nil }.map(\.title)
        if stopBadges != [String(localized: "Stop meeting")]
            || recordingMenu.items.first(where: { $0.title == String(localized: "Stop meeting") })?.badge?.stringValue != String(localized: "Beta") {
            fail("menu", "beta", "badges on \(stopBadges) while recording, expected Beta on Stop meeting only")
        }
        for gone in [String(localized: "Show notes folder"), String(localized: "Open dictionary…"),
                     String(localized: "How Murmeli works"), String(localized: "Check for updates…")]
        where titles.contains(gone) {
            fail("menu", "items", "\"\(gone)\" is still in the menu; the main window has it")
        }
        let entries = menu.items.first { $0.title == String(localized: "History") }?.submenu?.items
            .filter { $0.action != nil && $0.representedObject is String }.count ?? 0
        UICheck.countFailures("history entries", count: entries, atMost: 8).forEach { fail("menu", "history", $0) }
        if entries == 0 { fail("menu", "history", "no history entries for 12 dictations") }
        // Nothing dictated since this controller started, as after a restart: the newest history entry is
        // still there to copy (#76).
        if menu.items.first(where: { $0.title == String(localized: "Copy last dictation") })?.isEnabled != true {
            fail("menu", "copy last", "\"Copy last dictation\" is off with 12 history entries")
        }

        // The statistics never wider than the menu, and each figure's label on one line (#43).
        if let view = menu.items.first?.view, menu.size.width + 0.5 < view.frame.width {
            fail("menu", "statistics", String(format: "statistics %.0f pt wide in a %.0f pt menu",
                                              view.frame.width, menu.size.width))
        }
        // The columns as laid out: equally wide, and each label's natural width fits its column.
        if let view = menu.items.first?.view {
            // Laid out in a see-through window that takes no keyboard, at the width the menu gives it.
            let window = NSWindow(contentRect: view.frame, styleMask: [.borderless], backing: .buffered, defer: false)
            window.alphaValue = 0
            window.ignoresMouseEvents = true
            window.contentView = view
            window.orderFrontRegardless()
            view.layoutSubtreeIfNeeded()
            await pause(0.4)
            window.orderOut(nil)
            DemoMode.keepAlive.append(window)
        }
        // One period above the figures, the last 30 days (#69).
        if UIProbe.count("stats.period") != 1 {
            fail("menu", "statistics", "the period line appeared \(UIProbe.count("stats.period")) times, expected once")
        }
        let columns = UIProbe.widths["stats.column"] ?? [:]
        if columns.count != StatsMenuView.labels.count {
            fail("menu", "statistics", "measured \(columns.count) of \(StatsMenuView.labels.count) columns")
        } else if let narrowest = columns.values.min(), let widest = columns.values.max() {
            if widest - narrowest > 1 {
                fail("menu", "statistics", String(format: "columns %.0f to %.0f pt wide, expected equal", narrowest, widest))
            }
            let font = NSFont.preferredFont(forTextStyle: .caption1)
            var widths: [String: CGFloat] = [:]
            for label in StatsMenuView.labels {
                let text = String(localized: label)
                widths[text] = (text as NSString).size(withAttributes: [.font: font]).width
            }
            UICheck.labelFailures(widths, columnWidth: narrowest).forEach { fail("menu", "statistics", $0) }
        }

        // History off and empty, and no dictations yet.
        let retention = settings.historyRetention
        defer { settings.historyRetention = retention }
        settings.historyRetention = .off
        let emptyHistory = HistoryStore(retention: .off, directory: nil)
        let emptyStats = StatsStore(defaults: ThrowawayDefaults.make(prefix: "murmeli.check.empty"))
        let emptyController = StatusItemController(
            settings: settings, engine: engine, dictation: dictation, dictionaryStore: dictionaryStore,
            stats: emptyStats, history: emptyHistory, updater: Updater(preview: true), openSettings: {},
            openHistory: {})
        DemoMode.keepAlive.append(contentsOf: [emptyHistory, emptyStats, emptyController] as [AnyObject])
        let emptyMenu = NSMenu()
        emptyController.menuNeedsUpdate(emptyMenu)
        let submenuTitles = emptyMenu.items.first { $0.title == String(localized: "History") }?.submenu?.items
            .map(\.title) ?? []
        if !submenuTitles.contains(String(localized: "The history is off")) {
            fail("menu", "history off", "expected \"\(String(localized: "The history is off"))\", found \(submenuTitles)")
        }
        UIProbe.reset()
        if let view = emptyMenu.items.first?.view {
            // Laid out in a window that is never shown, so the view appears without a menu taking the keyboard.
            let window = NSWindow(contentRect: view.frame, styleMask: [.borderless], backing: .buffered, defer: false)
            window.contentView = view
            view.layoutSubtreeIfNeeded()
            await pause(0.3)
            DemoMode.keepAlive.append(window)
        }
        if UIProbe.count("stats.empty") == 0 {
            fail("menu", "no dictations", "the empty-state sentence did not appear")
        }
        if UIProbe.count("stats.period") != 0 {
            fail("menu", "no dictations", "the period line appeared without statistics")
        }
        // Clearing the history leaves nothing to copy or paste again (#76).
        history.clear()
        let clearedMenu = NSMenu()
        controller.menuNeedsUpdate(clearedMenu)
        if clearedMenu.items.first(where: { $0.title == String(localized: "Copy last dictation") })?.isEnabled != false {
            fail("menu", "copy last", "\"Copy last dictation\" is on after the history was cleared")
        }
    }

    // MARK: - Screen words (#37)

    /// The screen walk on a window of this app, from a background thread as in a dictation: a visible name
    /// is read, the text of a password field never, and nothing at all while the password field has the
    /// focus. Reading a window needs Accessibility for this build, which the end-to-end setup (#45) gives.
    private static func checkScreenText() async {
        guard AXIsProcessTrusted() else {
            print("SKIP screen text \(language): Accessibility is not allowed for this build")
            fflush(stdout)
            return
        }
        let secret = "Hunter7Quokka"
        let window = StagedWindow(contentRect: NSRect(x: 200, y: 200, width: 360, height: 140),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.title = "Screen text check"
        window.isReleasedWhenClosed = false
        let label = NSTextField(labelWithString: "Invoice for the Quorvex project")
        let field = NSTextField(string: "Meeting with Siobhan")
        let password = NSSecureTextField(string: secret)
        let stack = NSStackView(views: [label, field, password])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.edgeInsets = NSEdgeInsets(top: 16, left: 16, bottom: 16, right: 16)
        window.contentView = stack
        window.orderFrontRegardless()
        defer { window.close() }
        await pause(0.3)

        func walk() async -> String? {
            let processID = ProcessInfo.processInfo.processIdentifier
            return await withCheckedContinuation { continuation in
                ScreenWords.queue.async {
                    let app = AXUIElementCreateApplication(processID)
                    var windows: CFTypeRef?
                    AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &windows)
                    let target = (windows as? [AXUIElement])?.first { element in
                        var title: CFTypeRef?
                        AXUIElementCopyAttributeValue(element, kAXTitleAttribute as CFString, &title)
                        return title as? String == "Screen text check"
                    }
                    continuation.resume(returning: target.map { AccessibilityReader.screenText(window: $0).text })
                }
            }
        }

        window.makeFirstResponder(field)
        guard let text = await walk() else {
            fail("screen text", "walk", "the check window was not found through Accessibility")
            return
        }
        if !text.contains("Quorvex") { fail("screen text", "walk", "the visible name was not read") }
        if text.contains(secret) { fail("screen text", "secure field", "the password field was read") }

        // Through the app's focused window as in a dictation: read with the normal field focused (so a nil
        // below means the secure focus stopped it, not a lookup that failed), nothing with the password field.
        let processID = ProcessInfo.processInfo.processIdentifier
        func readFocused() async -> String? {
            await withCheckedContinuation { continuation in
                ScreenWords.queue.async {
                    continuation.resume(returning: AccessibilityReader.screenText(processID: processID)?.text)
                }
            }
        }
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(field)
        await pause(0.2)
        guard await readFocused()?.contains("Quorvex") == true else {
            fail("screen text", "focused window", "the focused window was not read with a normal field focused")
            return
        }
        window.makeFirstResponder(password)
        await pause(0.2)
        if await readFocused() != nil {
            fail("screen text", "secure focus", "a window was read while a password field had the focus")
        }
        // The text of a password field is never exposed by AppKit anyway; skipping secure fields and what is
        // inside them is covered by the unit tests of `ScreenTextPolicy`.

        await checkOtherWindows(focused: window, field: field)
    }

    /// The other windows on screen (#104), through the window list and Accessibility as in a dictation, with
    /// this app's own windows allowed for the check only (a dictation never reads Murmeli): a second visible
    /// window is read, the focused window is left out, a minimized window and a password field are not read.
    private static func checkOtherWindows(focused: NSWindow, field: NSTextField) async {
        func makeWindow(_ title: String, x: CGFloat, text: String, secret: String? = nil) -> NSWindow {
            let window = StagedWindow(contentRect: NSRect(x: x, y: 200, width: 360, height: 140),
                                  styleMask: [.titled, .miniaturizable], backing: .buffered, defer: false)
            window.title = title
            window.isReleasedWhenClosed = false
            var views: [NSView] = [NSTextField(labelWithString: text)]
            if let secret { views.append(NSSecureTextField(string: secret)) }
            let stack = NSStackView(views: views)
            stack.orientation = .vertical
            stack.edgeInsets = NSEdgeInsets(top: 16, left: 16, bottom: 16, right: 16)
            window.contentView = stack
            window.orderFrontRegardless()
            return window
        }
        let secret = "Walrus9Pebble"
        let second = makeWindow("Screen text second window", x: 600, text: "Report for Brunnfeld", secret: secret)
        let hidden = makeWindow("Screen text minimized window", x: 1000, text: "Notes from Zollikerberg")
        defer {
            second.close()
            hidden.close()
        }
        hidden.miniaturize(nil)
        focused.makeKeyAndOrderFront(nil)
        focused.makeFirstResponder(field)
        await pause(1.0)
        let processID = ProcessInfo.processInfo.processIdentifier
        let text: String? = await withCheckedContinuation { continuation in
            ScreenWords.queue.async {
                let window = AccessibilityReader.focusedWindow(processID: processID)
                continuation.resume(returning: AccessibilityReader.otherWindowsText(
                    focusedWindow: window, mayRead: { $0 == processID })?.text)
            }
        }
        guard let text else {
            fail("screen text", "other windows", "no other window was read")
            return
        }
        if !text.contains("Brunnfeld") { fail("screen text", "other windows", "the second window was not read") }
        if text.contains("Quorvex") { fail("screen text", "other windows", "the focused window was read again") }
        if text.contains("Zollikerberg") { fail("screen text", "other windows", "a minimized window was read") }
        if text.contains(secret) { fail("screen text", "other windows", "a password field was read") }
    }

    // MARK: - Meetings

    /// A meeting recorded from two stand-in sources (#112, part 2, D-82), with a stand-in model that says which
    /// source a piece came from by its loudness, into a real notes folder: "Me" and "Others" in the file while the
    /// meeting runs, a pause left out, Stop finishing in seconds, no audio file, the two-hour limit, a screen lock,
    /// the app quitting, the app's start failing, no sound from the app, and the bar and reminder in each language.
    private static func checkMeetings(settings: AppSettings) async {
        final class Source: MeetingAudioSource {
            var buffer: [Float] = []
            var fails = false
            var heard = true
            private(set) var running = false
            var starts = 0
            func start() throws {
                if fails { throw AppAudioTapError.tapFailed(-1) }
                running = true
                starts += 1
            }
            func stop() { running = false }
            func drain() -> [Float] { defer { buffer = [] }; return buffer }
            var hasHeardSound: Bool { heard }
            var restarts = 0
            func refresh() { restarts += 1 }
            /// The level handler the session gives the microphone, and the level the app played last (#274).
            var levelHandler: ((Float) -> Void)?
            func onLevel(_ handler: ((Float) -> Void)?) { levelHandler = handler }
            var lastLevel: Float = 0
            var latestLevel: Float { lastLevel }
            /// Speech stand-in: a tone at `amplitude`, so the stand-in model can tell the two sources apart.
            func speak(seconds: Double, amplitude: Float) {
                buffer += (0..<Int(seconds * 16_000)).map { amplitude * sin(Float($0) * 0.2) }
            }
        }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("murmeli-check-meeting-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let names = MeetingController.sourceNames
        func make(app: Source?, reason: String? = nil, maximum: Double = MeetingTranscript.maximumSeconds,
                  hint: Double = 600, model: (([Float]) async throws -> String)? = nil,
                  writer: MeetingFileWriting? = nil,
                  separate: (([Float]) async throws -> [MeetingSpeakers.Turn])? = nil,
                  stops: Bool = false) -> (MeetingSession, Source) {
            let mic = Source()
            let session = MeetingSession(
                appName: app == nil ? nil : "Calls", appBundleID: app == nil ? nil : "com.example.calls",
                microphone: mic, app: app, microphoneOnlyReason: reason,
                transcribe: model ?? { samples in
                    try await Task.sleep(for: .milliseconds(50))
                    return (samples.map(abs).max() ?? 0) > 0.4 ? "My words." : "Their words."
                },
                writer: writer ?? MeetingNoteWriter(folder: folder, createFolder: true), names: names,
                heading: MeetingController.heading, fileTitle: MeetingController.fileTitle,
                maximumSeconds: maximum, silenceHintSeconds: hint, separate: separate, stopsAtCallEnd: stops)
            return (session, mic)
        }
        func file(_ session: MeetingSession) -> String {
            session.fileURL.flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
        }
        let me = names[.me] ?? "", others = names[.others] ?? ""

        // Both sources: each piece written as it is transcribed, while the meeting runs.
        let app = Source()
        let (session, mic) = make(app: app)
        do { try session.start() } catch { return fail("meeting", "start", "\(error)") }
        mic.speak(seconds: 31, amplitude: 0.6)
        app.speak(seconds: 31, amplitude: 0.2)
        _ = await waitUntil(timeout: 5) { file(session).contains(me) && file(session).contains(others) }
        if !(file(session).contains("\(me) (0:00): My words.") && file(session).contains("\(others) (0:00): Their words.")) {
            fail("meeting", "while running", "the file lacks Me or Others: \(file(session))")
        }
        if session.phase != .recording { fail("meeting", "while running", "phase \(session.phase)") }

        // #274: the wave moves at the microphone's pace with the louder source: the app's sound alone moves it.
        if mic.levelHandler == nil { fail("meeting", "wave", "the microphone's level isn't followed") }
        app.lastLevel = 0.8
        for _ in 0..<20 { mic.levelHandler?(0.05) }
        if session.meter.smoothed < 0.7 { fail("meeting", "wave", "the app's sound didn't move the wave: \(session.meter.smoothed)") }
        app.lastLevel = 0
        for _ in 0..<60 { mic.levelHandler?(0) }
        if session.meter.smoothed > 0.05 { fail("meeting", "wave", "the wave didn't settle in silence: \(session.meter.smoothed)") }

        // A pause stops both sources and the clock; Resume starts them again.
        session.pause()
        // #274: paused, the wave rests and nothing moves it.
        for _ in 0..<20 { mic.levelHandler?(0.9) }
        if session.meter.history.contains(where: { $0 > 0 }) { fail("meeting", "wave", "the wave moved while paused") }
        let before = session.elapsed
        if mic.running || app.running { fail("meeting", "pause", "a source still captures while paused") }
        await pause(1.2)
        if session.elapsed != before { fail("meeting", "pause", "clock moved from \(before) to \(session.elapsed) while paused") }
        session.resume()
        if !mic.running || !app.running || mic.starts != 2 { fail("meeting", "pause", "Resume didn't start the sources again") }
        await pause(5.5)
        if app.restarts == 0 { fail("meeting", "refresh", "the app's processes were never looked at again") }

        // Stop transcribes the rest and is done within seconds; only the text is on disk.
        mic.speak(seconds: 3, amplitude: 0.6)
        await pause(0.7)
        let stopped = Date()
        session.stop()
        if mic.running || app.running { fail("meeting", "stop", "a source still runs after Stop") }
        if mic.levelHandler != nil { fail("meeting", "wave", "the microphone's level is still followed after Stop") }
        let done = await waitUntil(timeout: 5) { if case .finished = session.phase { true } else { false } }
        if !done { fail("meeting", "stop", "not finished 5 s after Stop: \(session.phase)") }
        if Date().timeIntervalSince(stopped) > 3 { fail("meeting", "stop", "took \(Date().timeIntervalSince(stopped)) s") }
        // The piece after the pause and the rest at Stop are in the file too (Me, Others, then Me again after the first cut).
        if file(session).components(separatedBy: "My words.").count < 3 { fail("meeting", "rest", "the last pieces are missing: \(file(session).replacingOccurrences(of: "\n", with: " | "))") }
        let files = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        if files.count != 1 || !(files.first?.hasSuffix(".md") ?? false) {
            fail("meeting", "files", "the folder holds \(files), expected one .md file")
        }
        if let name = files.first, !name.contains(MeetingController.fileTitle(appName: "Calls")) {
            fail("meeting", "files", "file name \(name) lacks the meeting title")
        }

        // The two-hour limit (shortened here) stops and saves by itself.
        let (limited, limitedMic) = make(app: nil, maximum: 2)
        try? limited.start()
        limitedMic.speak(seconds: 3, amplitude: 0.6)
        _ = await waitUntil(timeout: 4) { if case .finished = limited.phase { true } else { false } }
        if !limited.notices.contains(.stopped(.limit)) { fail("meeting", "limit", "notices \(limited.notices), phase \(limited.phase)") }
        if !file(limited).contains("My words.") { fail("meeting", "limit", "nothing saved at the limit") }

        // Speaker separation (#112, part 3): a stand-in separator tells two loudness levels apart, every second.
        let louder: ([Float]) async throws -> String = { samples in
            let peak = samples.map(abs).max() ?? 0
            return peak > 0.4 ? "My words." : peak > 0.25 ? "Loud words." : "Their words."
        }
        let byLoudness: ([Float]) async throws -> [MeetingSpeakers.Turn] = { audio in
            let seconds = audio.count / 16_000
            let segments = (0..<seconds).compactMap { second -> (id: String, start: Double, end: Double)? in
                let peak = audio[(second * 16_000)..<((second + 1) * 16_000)].map(abs).max() ?? 0
                guard peak > 0.05 else { return nil }
                return (id: peak > 0.25 ? "B" : "A", start: Double(second), end: Double(second + 1))
            }
            return MeetingSpeakers.turns(segments)
        }
        let twoApp = Source()
        let (two, twoMic) = make(app: twoApp, model: louder, separate: byLoudness)
        try? two.start()
        twoMic.speak(seconds: 2, amplitude: 0.6)
        twoApp.speak(seconds: 3, amplitude: 0.2)
        twoApp.speak(seconds: 3, amplitude: 0.3)
        await pause(0.7)
        two.stop()
        _ = await waitUntil(timeout: 5) { if case .finished = two.phase { true } else { false } }
        let speaker1 = "\(two.speakerName(1)) (0:00): Their words.", speaker2 = "\(two.speakerName(2)) (0:03): Loud words."
        if !file(two).contains(speaker1) || !file(two).contains(speaker2) || file(two).contains("\(others) (")
            || !file(two).contains("\(me) (0:00): My words.") {
            fail("meeting", "speakers", "expected Speaker 1 and 2 instead of Others: \(file(two).replacingOccurrences(of: "\n", with: " | "))")
        }
        if two.speakers != [1, 2] { fail("meeting", "speakers", "speakers \(two.speakers)") }
        two.rename([1: " Anna ", 2: "  "])
        _ = await waitUntil(timeout: 3) { file(two).contains("Anna (0:00)") }
        if !file(two).contains("Anna (0:00): Their words.") || !file(two).contains(speaker2) {
            fail("meeting", "names", "rename not written: \(file(two).replacingOccurrences(of: "\n", with: " | "))")
        }
        // A note edited meanwhile is never overwritten by names.
        if let url = two.fileURL {
            let edited = file(two) + "\nMy own line.\n"
            try? edited.write(to: url, atomically: true, encoding: .utf8)
            two.rename([1: "Bea"])
            await pause(0.5)
            if file(two) != edited || !two.notices.contains(.namesNotSaved) {
                fail("meeting", "names", "an edited note was overwritten or not reported: \(two.notices)")
            }
        }

        // A separator that fails keeps Others and says so; one speaker keeps Others; no app means no separation.
        struct SeparatorDown: Error {}
        let downApp = Source()
        let (down, downMic) = make(app: downApp, separate: { _ in throw SeparatorDown() })
        try? down.start()
        downMic.speak(seconds: 2, amplitude: 0.6)
        downApp.speak(seconds: 3, amplitude: 0.2)
        await pause(0.7)
        down.stop()
        _ = await waitUntil(timeout: 5) { if case .finished = down.phase { true } else { false } }
        if !down.notices.contains(.speakersFailed) || !file(down).contains("\(others) (0:00): Their words.") {
            fail("meeting", "speakers failed", "notices \(down.notices), file \(file(down))")
        }
        let oneApp = Source()
        let (one, oneMic) = make(app: oneApp, separate: byLoudness)
        try? one.start()
        oneMic.speak(seconds: 2, amplitude: 0.6)
        oneApp.speak(seconds: 4, amplitude: 0.2)
        await pause(0.7)
        one.stop()
        _ = await waitUntil(timeout: 5) { if case .finished = one.phase { true } else { false } }
        if !file(one).contains(others) || !one.speakers.isEmpty { fail("meeting", "one speaker", "file \(file(one))") }

        // A screen lock stops and saves.
        let (locked, lockedMic) = make(app: nil)
        try? locked.start()
        lockedMic.speak(seconds: 2, amplitude: 0.6)
        await pause(0.7)
        NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.sessionDidResignActiveNotification, object: nil)
        _ = await waitUntil(timeout: 4) { if case .finished = locked.phase { true } else { false } }
        if !locked.notices.contains(.stopped(.screenLocked)) || !file(locked).contains("My words.") {
            fail("meeting", "lock", "notices \(locked.notices), file \(file(locked))")
        }

        // The app quitting stops its sound; the microphone goes on.
        let quitting = Source()
        let (afterQuit, afterQuitMic) = make(app: quitting)
        try? afterQuit.start()
        afterQuit.appQuit(bundleID: "com.example.calls")
        if quitting.running || !afterQuitMic.running || afterQuit.phase != .recording {
            fail("meeting", "app quit", "app running \(quitting.running), mic running \(afterQuitMic.running), \(afterQuit.phase)")
        }
        if !afterQuit.notices.contains(.appQuit("Calls")) { fail("meeting", "app quit", "notices \(afterQuit.notices)") }
        afterQuit.appQuit(bundleID: "com.example.other")
        if afterQuit.notices.count != 1 { fail("meeting", "app quit", "another app quitting changed the notices") }
        afterQuit.stop()
        await afterQuit.finished()

        // The automatic stop (#264, D-135), with stand-in call reads and a stand-in clock.
        var clock = Date()
        func ending(app: Bool, stops: Bool = true) -> (MeetingSession, Source) {
            let (session, mic) = make(app: app ? Source() : nil, stops: stops)
            session.clock = { clock }
            try? session.start()
            return (session, mic)
        }
        func advance(_ session: MeetingSession, _ seconds: Double, input: Bool?, output: Bool?) {
            var passed = 0.0
            while passed < seconds, session.isActive {
                clock += 0.5
                passed += 0.5
                session.callActivity(input: input, output: output)
                session.checkEnd()
            }
        }
        func asks(_ session: MeetingSession) -> MeetingEnd.Ask? {
            session.notices.lazy.compactMap { if case .askStop(let kind) = $0 { kind } else { nil } }.first
        }
        let grace = MeetingEnd.grace + 2
        // A meeting that should have stopped by itself is stopped here if it didn't, so a failure fails and never hangs.
        func endIfRunning(_ session: MeetingSession) async {
            if session.isActive { session.stop() }
            await session.finished()
        }
        // AC1: the call ends, so it stops, is saved and says so.
        let (ended, endedMic) = ending(app: true)
        endedMic.speak(seconds: 2, amplitude: 0.6)
        advance(ended, 4, input: true, output: true)
        advance(ended, grace, input: false, output: false)
        await endIfRunning(ended)
        if !ended.notices.contains(.stopped(.callEnded)) || !file(ended).contains("My words.") {
            fail("meeting", "call ended", "notices \(ended.notices), file \(file(ended))")
        }
        // AC3: a drop of a few seconds doesn't stop it.
        let (drop, _) = ending(app: true)
        advance(drop, 4, input: true, output: true)
        advance(drop, 8, input: false, output: false)
        advance(drop, 30, input: true, output: true)
        if !drop.isActive { fail("meeting", "device change", "a drop of 8 s stopped the meeting") }
        drop.stop()
        await drop.finished()
        // AC4: an app that never had the microphone, and a failed read: never by itself.
        let (never, _) = ending(app: true)
        advance(never, 700, input: false, output: false)
        let (unread, _) = ending(app: true)
        advance(unread, 4, input: true, output: true)
        // Shorter than the five quiet minutes, after which any meeting asks.
        advance(unread, 200, input: nil, output: nil)
        if !never.isActive || asks(never) != nil || !unread.isActive || asks(unread) != nil {
            fail("meeting", "not armed", "never \(never.phase) \(never.notices), unread \(unread.phase) \(unread.notices)")
        }
        never.stop()
        unread.stop()
        await never.finished()
        await unread.finished()
        // AC5: the microphone let go, the sound still open: asked; Keep recording keeps it until the microphone comes back.
        let (kept, _) = ending(app: true)
        advance(kept, 4, input: true, output: true)
        advance(kept, grace, input: false, output: true)
        if asks(kept) != .muted { fail("meeting", "question", "not asked when the microphone was let go: \(kept.notices)") }
        kept.keepRecording()
        advance(kept, 200, input: false, output: true)
        if asks(kept) != nil || !kept.isActive { fail("meeting", "keep recording", "\(kept.phase), \(kept.notices)") }
        advance(kept, 4, input: true, output: true)
        advance(kept, grace, input: false, output: true)
        if asks(kept) != .muted { fail("meeting", "keep recording", "not asked again after the microphone came back") }
        kept.stop()
        await kept.finished()
        if asks(kept) != nil { fail("meeting", "question", "the question stays after Stop") }
        // Nobody answers: it stops after two minutes and says why.
        let (unanswered, _) = ending(app: true)
        advance(unanswered, 4, input: true, output: true)
        advance(unanswered, grace + MeetingEnd.answerTime + 2, input: false, output: true)
        await endIfRunning(unanswered)
        if !unanswered.notices.contains(.stopped(.unanswered)) { fail("meeting", "unanswered", "notices \(unanswered.notices)") }
        // AC8: paused, the call ends: it stops too.
        let (pausedEnd, _) = ending(app: true)
        advance(pausedEnd, 4, input: true, output: true)
        pausedEnd.pause()
        advance(pausedEnd, grace, input: false, output: false)
        await endIfRunning(pausedEnd)
        if !pausedEnd.notices.contains(.stopped(.callEnded)) { fail("meeting", "paused", "notices \(pausedEnd.notices)") }
        // AC2: the app quitting stops the meeting.
        let (quitStop, _) = ending(app: true)
        quitStop.appQuit(bundleID: "com.example.calls")
        await endIfRunning(quitStop)
        if !quitStop.notices.contains(.appQuitStopped("Calls")) { fail("meeting", "app quit", "notices \(quitStop.notices)") }
        // The switch off: nothing ends by itself.
        let (off, _) = ending(app: true, stops: false)
        advance(off, 4, input: true, output: true)
        advance(off, 700, input: false, output: false)
        if !off.isActive || asks(off) != nil || off.watchedApp != nil {
            fail("meeting", "switch off", "\(off.phase), \(off.notices)")
        }
        off.stop()
        await off.finished()
        // Decision B: a meeting without an app asks after five minutes without speech; kept for the panel check below.
        let (question, _) = ending(app: false)
        advance(question, MeetingEnd.silence + 2, input: nil, output: nil)
        if asks(question) != .silence || question.watchedApp != nil {
            fail("meeting", "quiet", "not asked after five quiet minutes: \(question.notices)")
        }

        // The app's sound failing to start leaves the microphone, and says so.
        let failing = Source()
        failing.fails = true
        let (micOnly, micOnlyMic) = make(app: failing)
        try? micOnly.start()
        if !micOnlyMic.running || !micOnly.notices.contains(where: { if case .microphoneOnly = $0 { true } else { false } }) {
            fail("meeting", "app failed", "mic running \(micOnlyMic.running), notices \(micOnly.notices)")
        }
        micOnly.stop()
        await micOnly.finished()

        // Only silence from the app for a while: the hint about the permission.
        let silent = Source()
        silent.heard = false
        let (quiet, quietMic) = make(app: silent, hint: 1)
        try? quiet.start()
        quietMic.speak(seconds: 2, amplitude: 0.6)
        _ = await waitUntil(timeout: 3) { quiet.notices.contains(.noAppSound("Calls")) }
        if !quiet.notices.contains(.noAppSound("Calls")) {
            // The meeting clock says whether the clock stalled or the hint was not given (#192).
            fail("meeting", "silence", String(format: "no hint after %.1f s of meeting clock: %@", quiet.elapsed,
                                              String(describing: quiet.notices)))
        }
        // Given once, not on every tick after (#192).
        await pause(1)
        let hints = quiet.notices.filter { if case .noAppSound = $0 { true } else { false } }.count
        if hints > 1 { fail("meeting", "silence", "the hint was given \(hints) times") }
        quiet.stop()
        await quiet.finished()

        // No hint too early, with sound from the app, in a meeting with the microphone only, or while paused (#192).
        func hinted(_ session: MeetingSession) -> Bool {
            session.notices.contains { if case .noAppSound = $0 { true } else { false } }
        }
        let early = Source()
        early.heard = false
        let (soon, _) = make(app: early, hint: 1.6)
        try? soon.start()
        await pause(1.1)
        if hinted(soon) { fail("meeting", "silence", String(format: "hint at %.1f s, before its 1.6 s", soon.elapsed)) }
        soon.stop()
        await soon.finished()
        let (heard, _) = make(app: Source(), hint: 1)
        try? heard.start()
        await pause(2)
        if hinted(heard) { fail("meeting", "silence", "a hint although the app was heard") }
        heard.stop()
        await heard.finished()
        let (micAlone, _) = make(app: nil, hint: 1)
        try? micAlone.start()
        await pause(2)
        if hinted(micAlone) { fail("meeting", "silence", "a hint in a meeting with the microphone only") }
        micAlone.stop()
        await micAlone.finished()
        let resting = Source()
        resting.heard = false
        let (paused, _) = make(app: resting, hint: 1)
        try? paused.start()
        paused.pause()
        await pause(2)
        if hinted(paused) { fail("meeting", "silence", "a hint while paused") }
        paused.resume()
        _ = await waitUntil(timeout: 3) { hinted(paused) }
        if !hinted(paused) { fail("meeting", "silence", "no hint after the pause, at \(paused.elapsed) s") }
        paused.stop()
        await paused.finished()

        // A model that fails every piece: the meeting says so instead of "Nothing was said".
        struct ModelDown: Error {}
        let (failing2, failingMic) = make(app: nil, model: { _ in throw ModelDown() })
        try? failing2.start()
        failingMic.speak(seconds: 2, amplitude: 0.6)
        await pause(0.7)
        failing2.stop()
        await failing2.finished()
        if case .failed = failing2.phase {} else { fail("meeting", "model failed", "phase \(failing2.phase)") }
        if !failing2.notices.contains(.piecesFailed) { fail("meeting", "model failed", "notices \(failing2.notices)") }

        // A notes folder that can't be written: a notice while recording, then the transcript kept for Copy.
        let (unsaved, unsavedMic) = make(app: nil, writer: MeetingNoteWriter(folder: folder.appendingPathComponent("gone"), createFolder: false))
        try? unsaved.start()
        unsavedMic.speak(seconds: 31, amplitude: 0.6)
        _ = await waitUntil(timeout: 4) { unsaved.notices.contains(.notSaved) }
        if !unsaved.notices.contains(.notSaved) { fail("meeting", "not saved", "no notice: \(unsaved.notices)") }
        unsaved.stop()
        await unsaved.finished()
        if case .failed = unsaved.phase {} else { fail("meeting", "not saved", "phase \(unsaved.phase)") }
        if !unsaved.markdown.contains("My words.") { fail("meeting", "not saved", "the transcript is gone") }

        // Nothing said: no file.
        let (empty, _) = make(app: nil)
        try? empty.start()
        empty.stop()
        await empty.finished()
        if empty.phase != .finished(nil) { fail("meeting", "empty", "phase \(empty.phase)") }
        if empty.emptyReason != .nothingSaid { fail("meeting", "empty", "reason \(empty.emptyReason)") }

        // #262, D-133: a quiet room is not sent to the model and ends "Nothing was said.", with no file.
        var seed: UInt32 = 7
        let room = (0..<(3 * 16_000)).map { _ -> Float in
            seed = seed &* 1_664_525 &+ 1_013_904_223
            return (Float(seed) / Float(UInt32.max) * 2 - 1) * 0.0055   // about -50 dBFS
        }
        let (roomOnly, roomMic) = make(app: nil, model: { _ in "Thank you." })
        try? roomOnly.start()
        roomMic.buffer = room
        await pause(0.7)
        roomOnly.stop()
        await roomOnly.finished()
        if roomOnly.phase != .finished(nil) || roomOnly.emptyReason != .nothingSaid {
            fail("meeting", "room", "a quiet room went to the model: \(roomOnly.phase), \(roomOnly.emptyReason)")
        }
        // Quiet, sparse speech in a long piece is transcribed (the piece's average dropped it).
        let (sparse, sparseMic) = make(app: nil, model: { _ in "Quietly said." })
        try? sparse.start()
        sparseMic.buffer = [Float](repeating: 0, count: 20 * 16_000)
            + (0..<(2 * 16_000)).map { index in
                let time = Float(index) / 16_000
                return 0.0071 * max(0, sin(time * 2 * .pi * 3)) * sin(time * 2 * .pi * 180)   // about -46 dBFS while voiced
            }
        await pause(0.7)
        sparse.stop()
        await sparse.finished()
        // Since #275 (D-139) the silence before is its own piece, so the words carry their own time, not 0:00.
        if file(sparse).range(of: "\(me) \\(0:(1[5-9]|2[0-2])\\): Quietly said\\.", options: .regularExpression) == nil {
            fail("meeting", "quiet speech", "not transcribed: \(sparse.phase), \(file(sparse).replacingOccurrences(of: "\n", with: " | "))")
        }
        // Sound the model makes out no words in: said so, not "Nothing was said.".
        let (wordless, wordlessMic) = make(app: nil, model: { _ in "" })
        try? wordless.start()
        wordlessMic.speak(seconds: 2, amplitude: 0.6)
        await pause(0.7)
        wordless.stop()
        await wordless.finished()
        if wordless.phase != .finished(nil) || wordless.emptyReason != .noWords {
            fail("meeting", "no words", "\(wordless.phase), \(wordless.emptyReason)")
        }
        // A microphone that sends only exact silence: a notice after the hint time (not while paused), then the end says so.
        let (deaf, deafMic) = make(app: nil, hint: 1)
        deafMic.heard = false
        try? deaf.start()
        deaf.pause()
        await pause(1.5)
        if deaf.notices.contains(.noMicrophoneSound) { fail("meeting", "silent microphone", "a notice while paused") }
        deaf.resume()
        _ = await waitUntil(timeout: 3) { deaf.notices.contains(.noMicrophoneSound) }
        if !deaf.notices.contains(.noMicrophoneSound) {
            fail("meeting", "silent microphone", String(format: "no notice after %.1f s: %@", deaf.elapsed, String(describing: deaf.notices)))
        }
        await pause(0.6)
        if deaf.notices.filter({ $0 == .noMicrophoneSound }).count > 1 { fail("meeting", "silent microphone", "the notice was given twice") }
        deaf.stop()
        await deaf.finished()
        if deaf.phase != .finished(nil) || deaf.emptyReason != .noMicrophoneSound {
            fail("meeting", "silent microphone", "\(deaf.phase), \(deaf.emptyReason)")
        }
        // A heard microphone gets no such notice.
        let (hearing, _) = make(app: nil, hint: 1)
        try? hearing.start()
        await pause(1.6)
        if hearing.notices.contains(.noMicrophoneSound) { fail("meeting", "silent microphone", "a notice although the microphone was heard") }
        hearing.stop()
        await hearing.finished()

        // The reminder and the bar fit and show their texts in this language.
        let notes = NoteStore(settings: settings, defaultFolder: folder)
        let controller = MeetingController(engine: TranscriptionEngine(), settings: settings, notes: notes) {
            .init(dictionary: .empty, languages: ["en"], removeDisfluencies: true, usage: LanguageUsage())
        }
        UIProbe.clearSeen()
        controller.showReminder()
        let card = NSHostingView(rootView: MeetingBarView(controller: controller))
        if card.fittingSize.width > 520 || card.fittingSize.height > 360 || card.fittingSize.height < 120 {
            fail("meeting", "reminder", "size \(card.fittingSize)")
        }
        // #225: the panel holds the whole reminder, keeps its top edge when the switch appears, and says one line besides
        // its title, pop-up, switch and buttons.
        await pause(0.4)
        checkMeetingPanel(controller, "reminder")
        // #265: the card's top 8 pt below the menu bar, as the bar's.
        if let panel = controller.panelForChecks, let area = WindowStage.visibleFrame(for: panel),
           abs(panel.frame.maxY - (area.maxY - (MeetingBarLayout.gap - MeetingBarLayout.topPadding))) > 1 {
            fail("meeting", "reminder", "its top is not \(MeetingBarLayout.gap) pt below the visible top: \(panel.frame) in \(area)")
        }
        // #265: a failure's message is whole in the capsule, which grows for it; a one-line notice stays as narrow as it is.
        // Measured off screen without probes, so they don't overwrite the shown bar's capsule frame.
        let probing = UIProbe.isRecording
        UIProbe.isRecording = false
        let failedSession = MeetingSession(
            appName: nil, appBundleID: nil, microphone: Source(), app: nil,
            transcribe: { _ in "" }, writer: MeetingNoteWriter(folder: folder, createFolder: true),
            names: names, heading: { _, _ in "" }, fileTitle: { _ in "" })
        failedSession.showFailedForPreview()
        if case .failed(let message) = failedSession.phase {
            let text = NSHostingView(rootView: Text(message).font(.look(.help)).frame(width: 280).fixedSize(horizontal: false, vertical: true))
                .fittingSize.height
            let bar = NSHostingView(rootView: MeetingSessionBar(session: failedSession, controller: controller).murmeliLook(onGlass: true))
                .fittingSize.height
            if bar + 1 < text + MeetingBarLayout.capsule - MeetingBarLayout.circle {
                fail("meeting", "failed", "the capsule is \(bar) pt high for a message of \(text) pt")
            }
        }
        let shortNotice = NSHostingView(rootView: MeetingNoticeView(notice: .stopped(.limit), controller: controller)
            .murmeliLook(onGlass: true)).fittingSize
        let shortText = NSHostingView(rootView: Text(MeetingNoticeView.text(for: .stopped(.limit))).font(.look(.help))
            .fixedSize()).fittingSize
        if shortText.width + 24 < 340, shortNotice.width > shortText.width + 24 + 1 {
            fail("meeting", "notice", "a one-line notice is \(shortNotice.width) pt wide for \(shortText.width) pt of text")
        }
        UIProbe.isRecording = probing
        if UIProbe.count("beta.reminder") != 1 { fail("meeting", "reminder", "no Beta tag on the reminder (#267)") }
        if UIProbe.count("meeting.reminder.line") != 1 {
            fail("meeting", "reminder", "\(UIProbe.count("meeting.reminder.line")) lines of text, expected one")
        }
        let top = controller.panelForChecks?.frame.maxY
        controller.speakers.showForPreview(state: .notDownloaded)
        controller.showForPreview(choices: [MeetingAppChoice(bundleID: "com.example.calls", name: "Calls", playsSound: true)])
        await pause(0.4)
        checkMeetingPanel(controller, "reminder with an app")
        if let top, let now = controller.panelForChecks?.frame.maxY, abs(now - top) > 1 {
            fail("meeting", "reminder", "the top edge moved from \(top) to \(now) when the switch appeared")
        }
        // The Record pop-up opens Murmeli's menu over the panel, which takes the keys for it without activating Murmeli (the
        // reminder offered for a call leaves them with the app in front until then), and the keys choose an app (#249, AC9).
        if let panel = controller.panelForChecks,
           let popup = descendants(of: panel.contentView ?? NSView()).compactMap({ $0 as? NSPopUpButton }).first {
            LookMenu.shown?.close()
            UIProbe.clearSeen()
            let frame = popup.convert(popup.bounds, to: nil)
            await postMouse(panel, down: NSPoint(x: frame.midX, y: frame.midY))
            if let menu = LookMenu.shown, menu.isOpen, titles(menu).contains("Calls") {
                if UIProbe.count("popup.takesKeys") != 1 { fail("meeting", "reminder", "the panel wouldn't take the keys for its open menu") }
                for (code, characters) in [(UInt16(8), "c"), (UInt16(36), "\r")] {
                    if let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                    windowNumber: panel.windowNumber, context: nil, characters: characters,
                                                    charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code) {
                        NSApp.sendEvent(event)
                    }
                    await pause(0.2)
                }
                await pause(0.2)
                if menu.isOpen || popup.titleOfSelectedItem != "Calls" {
                    fail("meeting", "reminder", "C and Return chose \(popup.titleOfSelectedItem ?? "none"), menu open \(menu.isOpen)")
                }
            } else {
                fail("meeting", "reminder", "the Record pop-up opened \(titles(LookMenu.shown)), without Calls")
                LookMenu.shown?.close()
            }
        } else {
            fail("meeting", "reminder", "no Record pop-up")
        }
        if controller.canTapApps, SpeakerSeparator.isSupported {
            if UIProbe.values["meeting.speakers.caption"]?.contains("35") != true {
                fail("meeting", "reminder", "the switch doesn't name the download's size")
            }
            controller.speakers.showForPreview(state: .ready)
            await pause(0.3)
            if UIProbe.values["meeting.speakers.caption"] != "" {
                fail("meeting", "reminder", "the switch keeps a caption once the model is there")
            }
        }
        controller.showStartErrorForChecks()
        await pause(0.3)
        checkMeetingPanel(controller, "reminder with an error")
        controller.cancel()
        // #264 (AC7): the question under the bar with its two buttons, whole, the keys left with the call app.
        UIProbe.clearSeen()
        controller.present(question)
        await pause(0.4)
        checkMeetingPanel(controller, "question")
        if UIProbe.count("meeting.ask.stop") != 1 || UIProbe.count("meeting.ask.keep") != 1 {
            fail("meeting", "question", "Stop and Keep recording aren't both shown")
        }
        if controller.panelForChecks?.isKeyWindow == true { fail("meeting", "question", "the panel took the keys") }
        controller.keepRecording()
        if asks(question) != nil { fail("meeting", "question", "Keep recording left the question") }
        controller.stopFromQuestion()
        await question.finished()
        controller.cancel()
        let quietApp = Source()
        quietApp.heard = false
        let (shown, shownMic) = make(app: quietApp, reason: AppAudioTapError.unsupportedSystem.localizedDescription, hint: 1)
        // Each write of the file is told, so the Meetings page lists it and shows it growing (#240, AC9).
        var written: [URL] = []
        shown.onWrite = { written.append($0) }
        try? shown.start()
        shownMic.speak(seconds: 2, amplitude: 0.6)
        // #289 (D-151): the display is kept on while it records, never while it is paused or after its end.
        var keepsOn: [Bool] = []
        shown.keepsDisplayOn = { keepsOn.append($0) }
        controller.present(shown)
        let bar = NSHostingView(rootView: MeetingBarView(controller: controller))
        if bar.fittingSize.width > 520 || bar.fittingSize.width < 200 { fail("meeting", "bar", "size \(bar.fittingSize)") }
        // The bar under the menu bar, in the middle, with two notices below it, whole.
        _ = await waitUntil(timeout: 4) { shown.notices.count >= 2 }
        await pause(0.3)
        checkMeetingPanel(controller, "bar with \(shown.notices.count) notices")
        // #265: the capsule as high as the dictation pill, its top `gap` below the menu bar, recording and paused.
        func checkCapsule(_ part: String) {
            guard let panel = controller.panelForChecks, let area = WindowStage.visibleFrame(for: panel),
                  let capsule = UIProbe.frames["meeting.capsule"]?[""] else {
                return fail("meeting", part, "no capsule or panel")
            }
            let top = panel.frame.maxY - capsule.minY
            if abs(top - (area.maxY - MeetingBarLayout.gap)) > 1 || abs(panel.frame.midX - area.midX) > 1 {
                fail("meeting", part, "the capsule's top is \(area.maxY - top) pt below the visible top, not centred: \(panel.frame) in \(area)")
            }
            if abs(capsule.height - MeetingBarLayout.capsule) > 1 {
                fail("meeting", part, "the capsule is \(capsule.height) pt high, expected \(MeetingBarLayout.capsule)")
            }
        }
        checkCapsule("bar")
        shown.pause()
        await pause(0.3)
        checkCapsule("paused bar")
        if keepsOn != [false] { fail("meeting", "display", "paused, the display is kept on: \(keepsOn)") }
        shown.resume()
        if keepsOn != [false, true] { fail("meeting", "display", "after Resume the display may sleep: \(keepsOn)") }
        // #284 (D-150): the displays change. A bar in its usual place takes it there; one that was moved stays, whole.
        if let stage = WindowStage.area, let panel = controller.panelForChecks {
            WindowStage.area = NSRect(x: stage.minX + 80, y: stage.minY + 60, width: stage.width - 300, height: stage.height - 140)
            controller.displaysChanged()
            await pause(0.2)
            checkCapsule("bar after the display changed")
            panel.setFrameOrigin(NSPoint(x: panel.frame.minX - 90, y: panel.frame.minY - 120))
            let moved = panel.frame
            await pause(0.1)
            WindowStage.area = stage
            controller.displaysChanged()
            await pause(0.2)
            if abs(panel.frame.midX - moved.midX) > 1 || abs(panel.frame.maxY - moved.maxY) > 1 {
                fail("meeting", "displays", "a bar that was moved went from \(moved) to \(panel.frame)")
            }
            // Its display is gone: back to the usual place on one that is there.
            WindowStage.area = NSRect(x: stage.minX, y: stage.minY, width: 700, height: 300)
            controller.displaysChanged()
            await pause(0.2)
            checkCapsule("bar after its display went")
            WindowStage.area = stage
            controller.displaysChanged()
            await pause(0.2)
        } else {
            fail("meeting", "displays", "no stage or panel")
        }
        if !controller.isRecording { fail("meeting", "bar", "the controller doesn't report the meeting") }
        // The Meetings page's button says Stop meeting while one records or saves (#240, AC8).
        if !controller.busy { fail("meeting", "bar", "a recording meeting isn't busy for the Meetings page") }
        shown.stop()
        if !controller.isBusy || !controller.busy { fail("meeting", "bar", "a saving meeting isn't busy, so quitting wouldn't wait") }
        await shown.finished()
        if controller.busy { fail("meeting", "bar", "a saved meeting is still busy for the Meetings page") }
        if keepsOn.last != false { fail("meeting", "display", "kept on after the meeting ended: \(keepsOn)") }
        if written.isEmpty || written.contains(where: { $0 != shown.fileURL }) {
            fail("meeting", "file", "the writes told \(written.map(\.lastPathComponent)), file \(shown.fileURL?.lastPathComponent ?? "none")")
        }
        controller.cancel()

        // The naming card with five speakers, whole.
        let told = make(app: Source()).0
        told.showFinishedForPreview(others: (1...5).map { .init(source: .others, start: Double($0), text: "Hello.", speaker: $0) },
                                    file: folder.appendingPathComponent("speakers.md"))
        controller.present(told)
        // Open shows the meeting in the Meetings page (#240, AC10).
        var opened: URL?
        controller.showInApp = { opened = $0 }
        controller.openFile()
        controller.showInApp = nil
        if opened == nil || opened != told.fileURL { fail("meeting", "open", "Open showed \(opened?.lastPathComponent ?? "nothing") in the app") }
        controller.showForPreview(naming: true)
        await pause(0.4)
        checkMeetingPanel(controller, "naming card")
        controller.cancel()
        await checkCallOffer(controller, settings: settings, recorded: told)
    }

    /// #225: the meeting panel holds its whole content and stays inside the visible area.
    static func checkMeetingPanel(_ controller: MeetingController, _ part: String) {
        guard let panel = controller.panelForChecks, panel.isVisible else { return fail("meeting", part, "no panel shown") }
        // Measured on its own: the panel's own view may report the panel's size, not its content's.
        let needed = NSHostingView(rootView: MeetingBarView(controller: controller)).fittingSize
        if needed.width > panel.frame.width + 1 || needed.height > panel.frame.height + 1 {
            fail("meeting", part, "the panel is \(panel.frame.size), its content needs \(needed)")
        }
        if let area = WindowStage.visibleFrame(for: panel), !area.insetBy(dx: -1, dy: -1).contains(panel.frame) {
            fail("meeting", part, "the panel leaves the visible area: \(panel.frame) in \(area)")
        }
    }

    // MARK: - Helpers

    static func fail(_ window: String, _ part: String, _ message: String) {
        failures += 1
        print("FAIL \(window) \(part) \(language): \(message)")
        fflush(stdout)
    }

    static func finish(_ kind: String = "UI check") -> Never {
        print(failures == 0 ? "\(kind)s passed (\(language))" : "\(failures) \(kind)(s) failed (\(language))")
        fflush(stdout)
        exit(failures == 0 ? 0 : 1)
    }

    /// Every view of a type in a view tree, depth first.
    static func views<T: NSView>(of type: T.Type, in root: NSView?) -> [T] {
        guard let root else { return [] }
        return (root as? T).map { [$0] } ?? [] + root.subviews.flatMap { views(of: type, in: $0) }
    }

    static func pause(_ seconds: Double) async {
        try? await Task.sleep(for: .seconds(seconds))
    }

    /// Checks `condition` every 0.1 s until it holds or `timeout` passes; `true` when it held.
    static func waitUntil(timeout: Double = 3, _ condition: () -> Bool) async -> Bool {
        let end = Date().addingTimeInterval(timeout)
        while Date() < end {
            if condition() { return true }
            await pause(0.1)
        }
        return condition()
    }
}

/// A window of the check's own (a stand-in app's window, a measuring window), on the stage while one is set (#190).
/// A window for a check, placed on the stage and kept there: macOS would move a titled window onto a display.
final class StagedWindow: NSWindow {
    override init(contentRect: NSRect, styleMask: NSWindow.StyleMask, backing: NSWindow.BackingStoreType, defer flag: Bool) {
        var rect = contentRect
        if let area = WindowStage.area { rect.origin = CGPoint(x: area.minX + rect.minX, y: area.minY + rect.minY) }
        super.init(contentRect: rect, styleMask: styleMask, backing: backing, defer: flag)
    }

    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        WindowStage.area == nil ? super.constrainFrameRect(frameRect, to: screen) : frameRect
    }
}
#endif
