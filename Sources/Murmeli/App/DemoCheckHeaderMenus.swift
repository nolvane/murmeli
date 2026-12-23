#if MURMELI_TOOLS
import AppKit
import MurmeliKit
import SwiftUI

/// The header and settings menus in Murmeli's own menu (#248, D-128): Add language, the speech model's …, Add app and the
/// rewriting model's … with their items, order, dividers and items that are off; Add language and Add app opened for real under
/// their button, left edges together, and typing moving to a language. The History's … is checked with the History.
extension DemoCheck {
    /// Clicks a menu's button as the app gets a click: its menu opens under it, the left edges together for a button with words
    /// and the right edges for a … button, or above it where the stage has no room below. Returns the open menu.
    static func clickMenuButton(_ hook: String, in window: NSWindow, titled: Bool, _ part: String) async -> LookMenu? {
        LookMenu.shown?.close()
        guard let view = RowMenuHooks.anchor[hook]?() else {
            fail(part, "menus", "no \(hook) button")
            return nil
        }
        // A button below the page's fold is scrolled into view first, as a person would.
        // A list above it that just got shorter still moves it (the settings' lists animate), longer on a busy Mac.
        view.scrollToVisible(view.bounds)
        await waitUntilStill(view)
        let frame = view.convert(view.bounds, to: nil)
        await clickInFront(window, at: NSPoint(x: frame.midX, y: frame.midY))
        guard let menu = LookMenu.shown else { return nil }
        DemoMode.keepAlive.append(menu)
        let button = window.convertToScreen(frame), card = menu.cardFrame
        let edge = titled ? abs(card.minX - button.minX) : abs(card.maxX - button.maxX)
        // A menu as tall as the stage scrolls and may cover its button.
        let full = WindowStage.visibleFrame(for: window).map { card.height >= $0.height - 1 } ?? false
        if edge > 1 || (!full && card.maxY > button.minY + 0.5 && card.minY < button.maxY - 0.5) {
            fail(part, "menus", "\(hook)'s menu is at \(card), its button at \(button)")
        }
        return menu
    }

    /// Waits until a view has kept its place in its window for 0.3 s, at most 5 s.
    static func waitUntilStill(_ view: NSView) async {
        var place = view.convert(view.bounds, to: nil), since = Date()
        _ = await waitUntil(timeout: 5) {
            let now = view.convert(view.bounds, to: nil)
            if now != place { (place, since) = (now, Date()) }
            return Date().timeIntervalSince(since) >= 0.3
        }
    }

    static func checkSettingsMenus(settings: AppSettings, defaults: UserDefaults) async {
        let before = settings.spokenLanguages, byApp = settings.rewriteByApp
        defer {
            settings.spokenLanguages = before
            settings.rewriteByApp = byApp
        }
        for filesDeleted in [false, true] {
            let engine = TranscriptionEngine()
            engine.showStateForPreview(.ready, filesDeleted: filesDeleted)
            let usage = LanguageUsageStore(defaults: defaults)
            let controller = SettingsWindowController { _ in AnyView(LanguagesPane(settings: settings, engine: engine, languageUsage: usage)) }
            DemoMode.keepAlive.append(contentsOf: [engine, controller] as [AnyObject])
            RowMenuHooks.header = [:]
            RowMenuHooks.anchor = [:]
            controller.show(.languages, activating: false)
            await pause(0.7)
            defer { controller.window?.close() }
            // The speech model's …: Show in Finder, off once its files are gone (AC5).
            let finder = String(localized: "Show in Finder")
            guard let window = controller.window else { continue }
            let model = await clickMenuButton("speechModel", in: window, titled: false, "settings")
            model?.close()
            if titles(model) != [filesDeleted ? "\(finder) (off)" : finder] { fail("settings", "menus", "the speech model's … offers \(titles(model))") }
            guard !filesDeleted else { continue }
            // Add language (AC3): the languages not chosen, All languages last behind a divider while some are chosen; none chosen
            // means every language, so All languages isn't there; with every language chosen only All languages is left.
            let all = String(localized: "All languages")
            for chosen in [[], ["en", "de"], SpeechLanguages.addable(chosen: [], name: LanguagesPane.name(of:)).map(\.code)] {
                settings.spokenLanguages = chosen
                await pause(0.3)
                let expected = SpeechLanguages.addable(chosen: chosen, name: LanguagesPane.name(of:)).map(\.name) + (chosen.isEmpty ? [] : [all])
                let menu = RowMenuHooks.header["addLanguage"].map { RowMenu($0).make() }
                if titles(menu) != expected { fail("settings", "menus", "Add language with \(chosen.count) chosen offers \(titles(menu))") }
                let entries = menu?.entries ?? []
                if !chosen.isEmpty, expected.count > 1, entries.dropLast().last != .divider { fail("settings", "menus", "All languages is not behind a divider") }
                if entries.contains(.divider), expected.count == 1 { fail("settings", "menus", "a divider with only All languages") }
            }
            // Opened for real: under the button, inside the stage; typing moves to a language (AC7).
            settings.spokenLanguages = ["en"]
            await pause(0.3)
            guard let menu = await clickMenuButton("addLanguage", in: window, titled: true, "settings") else {
                fail("settings", "menus", "a click on Add language opened no menu")
                continue
            }
            if let visible = WindowStage.visibleFrame(for: window), !visible.contains(menu.cardFrame) {
                fail("settings", "menus", "Add language's menu \(menu.cardFrame) leaves \(visible)")
            }
            if let target = menu.entries.indices.last(where: { menu.entries[$0].item != nil && menu.entries[$0].item?.title != all }),
               let title = menu.entries[target].item?.title {
                let typed = String(title.prefix(3))
                if let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                windowNumber: window.windowNumber, context: nil, characters: typed,
                                                charactersIgnoringModifiers: typed, isARepeat: false, keyCode: 0) {
                    NSApp.sendEvent(event)
                }
                await pause(0.1)
                let marked = menu.highlighted.flatMap { menu.entries[$0].item?.title } ?? ""
                if !marked.lowercased().hasPrefix(typed.lowercased()) { fail("settings", "menus", "typing \(typed) marked \(marked)") }
            }
            menu.close()
        }

        // Settings → Rewriting with the model ready: Add app and the model's … (AC4, AC6).
        let model = RewriteModel(folder: FileManager.default.temporaryDirectory.appendingPathComponent("murmeli-check-\(UUID().uuidString)"))
        model.showForPreview(.ready)
        settings.rewriteByApp = true
        let controller = SettingsWindowController { _ in AnyView(RewritingPane(settings: settings, model: model, unloadModel: {})) }
        DemoMode.keepAlive.append(contentsOf: [model, controller] as [AnyObject])
        RowMenuHooks.header = [:]
        RowMenuHooks.anchor = [:]
        controller.show(.rewriting, activating: false)
        await pause(1.0)
        defer { controller.window?.close() }
        guard let window = controller.window else { return fail("settings", "menus", "no rewriting window") }
        let rewriting = await clickMenuButton("rewritingModel", in: window, titled: false, "settings")
        rewriting?.close()
        if titles(rewriting) != [String(localized: "Show in Finder"), String(localized: "Remove model…")] {
            fail("settings", "menus", "the rewriting model's … offers \(titles(rewriting))")
        }
        checkDestructive(rewriting, "settings")
        let other = String(localized: "Other app…")
        let apps = RowMenuHooks.header["addApp"].map { RowMenu($0).make() }
        let shown = titles(apps)
        if shown.last != other || shown.filter({ $0 == other }).count != 1 { fail("settings", "menus", "Add app offers \(shown.suffix(3))") }
        if shown.count > 1, apps?.entries.dropLast().last != .divider { fail("settings", "menus", "Other app… is not behind a divider") }
        guard let open = await clickMenuButton("addApp", in: window, titled: true, "settings") else {
            return fail("settings", "menus", "a click on Add app opened no menu")
        }
        if let visible = WindowStage.visibleFrame(for: window), !visible.contains(open.cardFrame) {
            fail("settings", "menus", "Add app's menu \(open.cardFrame) leaves \(visible)")
        }
        open.close()
        // While Rewrite by app is off, Add app is off and a click opens nothing (AC4).
        settings.rewriteByApp = false
        await pause(0.4)
        if let shown = await clickMenuButton("addApp", in: window, titled: true, "settings") {
            shown.close()
            fail("settings", "menus", "Add app opened its menu while Rewrite by app is off")
        }
    }
}
#endif
