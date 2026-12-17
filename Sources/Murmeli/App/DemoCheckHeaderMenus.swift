import AppKit
import MurmeliKit
import SwiftUI

/// The header and settings menus in Murmeli's own menu (#248, D-128): Add language, the speech model's …, Add app and the
/// rewriting model's … with their items, order, dividers and items that are off; Add language and Add app opened for real under
/// their button, left edges together, and typing moving to a language. The History's … is checked with the History.
extension DemoCheck {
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
            RowMenuHooks.open = [:]
            controller.show(.languages, activating: false)
            await pause(0.7)
            defer { controller.window?.close() }
            // The speech model's …: Show in Finder, off once its files are gone (AC5).
            let finder = String(localized: "Show in Finder")
            let model = RowMenuHooks.header["speechModel"].map { RowMenu($0).make() }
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
            guard let menu = RowMenuHooks.open["addLanguage"]?(), let window = controller.window else {
                fail("settings", "menus", "Add language opened no menu")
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
        RowMenuHooks.open = [:]
        controller.show(.rewriting, activating: false)
        await pause(1.0)
        defer { controller.window?.close() }
        let rewriting = RowMenuHooks.header["rewritingModel"].map { RowMenu($0).make() }
        if titles(rewriting) != [String(localized: "Show in Finder"), String(localized: "Remove model…")] {
            fail("settings", "menus", "the rewriting model's … offers \(titles(rewriting))")
        }
        checkDestructive(rewriting, "settings")
        let other = String(localized: "Other app…")
        let apps = RowMenuHooks.header["addApp"].map { RowMenu($0).make() }
        let shown = titles(apps)
        if shown.last != other || shown.filter({ $0 == other }).count != 1 { fail("settings", "menus", "Add app offers \(shown.suffix(3))") }
        if shown.count > 1, apps?.entries.dropLast().last != .divider { fail("settings", "menus", "Other app… is not behind a divider") }
        guard let open = RowMenuHooks.open["addApp"]?(), let window = controller.window else { return fail("settings", "menus", "Add app opened no menu") }
        if let visible = WindowStage.visibleFrame(for: window), !visible.contains(open.cardFrame) {
            fail("settings", "menus", "Add app's menu \(open.cardFrame) leaves \(visible)")
        }
        if open.window.isKeyWindow { fail("settings", "menus", "Add app's menu took the keyboard") }
        open.close()
    }
}
