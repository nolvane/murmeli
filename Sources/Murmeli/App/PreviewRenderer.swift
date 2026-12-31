#if MURMELI_TOOLS
import AppKit
import MurmeliKit
import SwiftUI

/// `Murmeli render-previews <folder> [light|dark|light-contrast|dark-contrast] [accent as RRGGBB]`
///
/// Renders the overlay states and the settings window to PNG files without touching the screen,
/// for checking the UI and for the README.
@MainActor
enum PreviewRenderer {
    /// A website icon's stand-in for the previews (#237): a mark of one color, on a rounded square when `ground` is set.
    static func standInIcon(_ mark: NSColor, ground: NSColor?) -> NSImage {
        NSImage(size: NSSize(width: 64, height: 64), flipped: false) { rect in
            if let ground {
                ground.setFill()
                NSBezierPath(roundedRect: rect, xRadius: 14, yRadius: 14).fill()
            }
            mark.setFill()
            NSBezierPath(ovalIn: rect.insetBy(dx: 16, dy: 16)).fill()
            return true
        }
    }


    static func run(_ arguments: [String]) -> Int32 {
        guard arguments.count >= 2 else {
            FileHandle.standardError.write(Data("Usage: Murmeli render-previews <folder>\n".utf8))
            return 2
        }
        let folder = URL(fileURLWithPath: arguments[1], isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        // Every picture in one appearance, Increase Contrast included (#213, D-108), and with a personal accent color.
        let appearances: [String: NSAppearance.Name] = [
            "light": .aqua, "dark": .darkAqua, "light-contrast": .aqua, "dark-contrast": .darkAqua,
        ]
        for argument in arguments.dropFirst(2) {
            if let name = appearances[argument] {
                NSApp.appearance = NSAppearance(named: name)
                AccentWatch.shared.pretendContrast(argument.hasSuffix("-contrast"))
            } else if argument.count == 6, let hex = UInt32(argument, radix: 16) {
                AccentWatch.shared.pretend(PersonalAccent(light: SRGB(hex), dark: SRGB(hex)))
            }
        }
        let sheet = LookSheet()
        render(sheet, size: NSHostingView(rootView: sheet).fittingSize, to: folder.appendingPathComponent("controls.png"))

        let overlayStates: [(String, OverlayModel.Phase, String)] = [
            ("overlay-listening", .listening, "Guten Morgen, ich möchte heute Nachmittag einen Termin vereinbaren"),
            ("overlay-note", .listening, "Garage anrufen wegen der Winterreifen"),
            // The pointer on the listening pill: a click stops it (#230).
            ("overlay-listening-hover", .listening, ""),
            ("overlay-note-hover", .listening, ""),
            ("overlay-note-saved", .message(String(localized: "Saved to \("Murmeli Notes")"), symbol: "note.text"), ""),
            ("overlay-transcribing", .transcribing, ""),
            ("overlay-rewriting", .rewriting,
             "Können Sie mir bitte den Bericht bis Freitag schicken?"),
            ("overlay-done", .done, ""),
            ("overlay-message", .message(String(localized: "Nothing to write"), symbol: "waveform.slash"), ""),
            ("overlay-not-pasted", .message(String(localized: "Not pasted. Press ⌘V to paste"), symbol: "doc.on.clipboard"), ""),
            ("overlay-message-long", .message(String(localized: "The speech model could not be loaded. Open Settings to retry"),
                                               symbol: "exclamationmark.triangle"), ""),
            ("overlay-reading", .message(String(localized: "Reading aloud · Esc to stop"), symbol: "speaker.wave.2"), ""),
        ]
        for (name, phase, text) in overlayStates {
            let model = OverlayModel()
            for step in 0..<40 {
                model.meter.push(Float(0.55 + 0.4 * sin(Double(step) * 0.8)))
            }
            // A voice note (#85) listens with its own look.
            model.isNote = name.hasPrefix("overlay-note") && phase == .listening
            model.pointerOver = name.hasSuffix("-hover")
            model.phase = phase
            model.previewText = text
            let view = OverlayView(model: model)
                .background(StageBackdrop.gradient)
            render(view, size: NSSize(width: 640, height: 180), to: folder.appendingPathComponent("\(name).png"))
        }
        // The pill at its other places (#263, D-136), upright at the left and right (#273, D-140).
        let sideStates: [(String, OverlayModel.Phase, String, Bool)] = [
            ("listening", .listening, "Guten Morgen, ich möchte heute Nachmittag einen Termin vereinbaren", false),
            ("rewriting", .rewriting, "Guten Morgen, ich möchte heute Nachmittag einen Termin vereinbaren", false),
            ("note", .listening, "", true),
            ("done", .done, "", false),
            ("message", .message(String(localized: "Reading aloud · Esc to stop"), symbol: "speaker.wave.2"), "", false),
        ]
        for place in [PillPlace.top, .left, .right] {
            for (state, phase, text, note) in sideStates {
                let model = OverlayModel()
                for step in 0..<40 { model.meter.push(Float(0.55 + 0.4 * sin(Double(step) * 0.8))) }
                model.place = place
                model.isNote = note
                model.phase = phase
                model.previewText = text
                let view = OverlayView(model: model).background(StageBackdrop.gradient)
                render(view, size: OverlayController.panelSize,
                       to: folder.appendingPathComponent("overlay-\(state)-\(place.rawValue).png"))
            }
        }

        let dictionaryURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("murmeli-preview-\(UUID().uuidString)")
            .appendingPathComponent("Dictionary.txt")
        try? FileManager.default.createDirectory(
            at: dictionaryURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? "Kubernetes\nZürichsee\nBrönnimann\nmac book -> MacBook\nnext column -> \\t\nmy email => name@example.com\nmy signature => Best regards\\nAlex Example\n"
            .write(to: dictionaryURL, atomically: true, encoding: .utf8)

        let defaults = ThrowawayDefaults.make(prefix: "murmeli.preview")
        let engine = TranscriptionEngine()
        engine.showStateForPreview(.ready)
        let stats = StatsStore(defaults: defaults)
        var sample = DictationStats()
        for day in 0..<9 {
            let date = Date().addingTimeInterval(-Double(day) * 86_400)
            for _ in 0..<(6 + day % 3) {
                sample.record(text: Array(repeating: "Wort", count: 38 + day * 3).joined(separator: " "),
                              speakingSeconds: 17, at: date)
            }
        }
        stats.showForPreview(sample)
        let menuStats = StatsMenuView(stats: sample, typingWordsPerMinute: DictationStats.defaultTypingWordsPerMinute)
            .background(Color(nsColor: .windowBackgroundColor))
        render(menuStats, size: Self.menuSize(menuStats),
               to: folder.appendingPathComponent("menu-stats.png"))
        // The real menu can be wider than the view (a long status line while the model loads); the
        // columns must still line up.
        render(menuStats.frame(width: 380), size: Self.menuSize(menuStats.frame(width: 380), width: 380),
               to: folder.appendingPathComponent("menu-stats-wide.png"))
        // Dark mode, the empty state and long figures (#41).
        let darkStats = StatsMenuView(stats: sample, typingWordsPerMinute: DictationStats.defaultTypingWordsPerMinute)
            .background(Color(white: 0.17))
            .environment(\.colorScheme, .dark)
        render(darkStats, size: Self.menuSize(darkStats),
               to: folder.appendingPathComponent("menu-stats-dark.png"))
        let emptyStats = StatsMenuView(stats: DictationStats(), typingWordsPerMinute: DictationStats.defaultTypingWordsPerMinute)
            .background(Color(nsColor: .windowBackgroundColor))
        render(emptyStats, size: Self.menuSize(emptyStats),
               to: folder.appendingPathComponent("menu-stats-empty.png"))
        var long = DictationStats()
        for day in 0..<365 {
            long.record(text: Array(repeating: "Wort", count: 340).joined(separator: " "), speakingSeconds: 150,
                        at: Date().addingTimeInterval(-Double(day) * 86_400))
        }
        let longStats = StatsMenuView(stats: long, typingWordsPerMinute: 20)
            .background(Color(nsColor: .windowBackgroundColor))
        render(longStats, size: Self.menuSize(longStats),
               to: folder.appendingPathComponent("menu-stats-long.png"))
        // At Retina scale, as most menu bars draw it, whatever display this runs on.
        let icons = ImageRenderer(content: Self.menuBarIcons())
        icons.scale = 2
        if let image = icons.nsImage, let tiff = image.tiffRepresentation,
           let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
            try? png.write(to: folder.appendingPathComponent("menubar-icons.png"))
        }
        let yearStats = StatsStore(defaults: ThrowawayDefaults.make(prefix: "murmeli.preview.year"))
        yearStats.showForPreview(Self.yearOfStats())
        let appSettings = AppSettings(defaults: defaults)
        let history = HistoryStore(retention: .week, directory: nil)
        let now = Date()
        history.showForPreview(DictationHistory(entries: [
            .init(date: now.addingTimeInterval(-4 * 60),
                  text: "Danke für die Unterlagen. Ich schaue sie mir bis Freitag an und melde mich dann.",
                  appName: "Mail", appBundleID: "com.apple.mail"),
            .init(date: now.addingTimeInterval(-52 * 60), text: "Brot, Milch, Äpfel und Kaffee", appName: "Notes",
                  appBundleID: "com.apple.Notes"),
            .init(date: now.addingTimeInterval(-3 * 3600),
                  text: "Can we move the meeting to 3 pm? I have another appointment before that.",
                  appName: "Slack", appBundleID: "com.tinyspeck.slackmacgap",
                  translation: .init(from: "de", to: "en")),
            .init(date: now.addingTimeInterval(-26 * 3600),
                  text: "Bitte die neue Version vor dem Release noch einmal auf allen Geräten testen.", appName: nil),
        ]))
        let historyView = HistoryView(history: history, settings: appSettings, copy: { _ in })
        render(historyView, size: NSSize(width: 520, height: 560), to: folder.appendingPathComponent("history.png"))
        // The empty history with the marmot's line mark (#130), light and dark.
        let emptyHistory = HistoryStore(retention: .week, directory: nil)
        for (name, scheme) in [("history-empty", ColorScheme.light), ("history-empty-dark", .dark)] {
            render(HistoryView(history: emptyHistory, settings: appSettings, copy: { _ in })
                    .environment(\.colorScheme, scheme),
                   size: NSSize(width: 520, height: 400), to: folder.appendingPathComponent("\(name).png"))
        }

        let languageUsage = LanguageUsageStore(defaults: defaults)
        languageUsage.showForPreview(LanguageUsage(counts: ["de": 41, "en": 12]))
        appSettings.spokenLanguages = ["de-CH", "en"]
        let dictionaryStore = DictionaryStore(fileURL: dictionaryURL)
        // The sync section as on a Mac with a chosen folder (#121), never started.
        let syncFolder = dictionaryURL.deletingLastPathComponent().appendingPathComponent("Murmeli", isDirectory: true)
        try? FileManager.default.createDirectory(at: syncFolder, withIntermediateDirectories: true)
        let syncStore = DictionaryStore(fileURL: dictionaryURL, folder: syncFolder)
        let syncPreview = SettingsSyncer(settings: appSettings, dictionaryStore: syncStore,
                                         defaults: ThrowawayDefaults.make(prefix: "murmeli.preview.sync"))
        // How often each entry was used (#109): a few made up, the rest never.
        let usageStats = StatsStore(defaults: ThrowawayDefaults.make(prefix: "murmeli.preview.usage"))
        usageStats.showDemoUsage(for: dictionaryStore.dictionary)
        var panes: [(String, AnyView)] = [
            ("settings-general", AnyView(GeneralPane(settings: appSettings, permissions: Permissions(),
                                                     speakers: SpeakerSeparator(standIn: {}), sync: syncPreview))),
            // Accessibility allowed, so the picture never depends on the Mac it is rendered on.
            ("settings-dictation", AnyView(DictationPane(settings: appSettings, hotkeys: HotkeyManager(),
                                                         permissions: Permissions(preview: .authorized, accessibility: true),
                                                         words: WordsSection(settings: appSettings, engine: engine,
                                                                             dictionaryStore: dictionaryStore)))),
            // The main window's Statistics section (#118, D-54; #203), pictured whole at its own height, at the
            // section's default width and at the window's smallest (tiles two by two).
            ("statistics", AnyView(StatisticsPane(settings: appSettings, stats: yearStats, fillsWindow: false)
                .frame(width: Self.statisticsWidth))),
            ("statistics-hover", AnyView(StatisticsPane(settings: appSettings, stats: yearStats,
                                                        previewHoveredDay: Self.lastActiveDay(yearStats.stats),
                                                        previewHoveredBar: Self.lastActiveDay(yearStats.stats),
                                                        fillsWindow: false)
                .frame(width: Self.statisticsWidth))),
            ("statistics-narrow", AnyView(StatisticsPane(settings: appSettings, stats: yearStats, fillsWindow: false)
                .frame(width: Self.statisticsNarrowWidth))),
            ("statistics-empty", AnyView(StatisticsPane(settings: appSettings,
                                                        stats: StatsStore(defaults: ThrowawayDefaults.make(prefix: "murmeli.preview.empty")),
                                                        fillsWindow: false)
                .frame(width: Self.statisticsWidth))),
            ("settings-languages", AnyView(LanguagesPane(settings: appSettings, engine: engine,
                                                         languageUsage: languageUsage))),
            ("settings-about", AnyView(AboutPane(updater: Updater(preview: true), showTutorial: {}))),
        ]
        // The speech model's files deleted while Murmeli runs (#83).
        let deletedEngine = TranscriptionEngine()
        deletedEngine.showStateForPreview(.ready, filesDeleted: true)
        panes.append(("settings-languages-files-deleted", AnyView(LanguagesPane(settings: appSettings, engine: deletedEngine,
                                                                                languageUsage: languageUsage))))
        // Rewriting by app (#38): on with two apps and the model ready, then off while the model downloads.
        let modelFolder = dictionaryURL.deletingLastPathComponent()
        let readyModel = RewriteModel(folder: modelFolder)
        readyModel.showForPreview(.ready)
        let downloadingModel = RewriteModel(folder: modelFolder)
        downloadingModel.showForPreview(.downloading(0.42))
        let rewritingSettings = AppSettings(defaults: ThrowawayDefaults.make(prefix: "murmeli.preview.rewriting"))
        rewritingSettings.rewriteByApp = true
        rewritingSettings.appTemplates = [
            AppTemplate(bundleID: "com.apple.mail", appName: "Mail", style: .formal),
            AppTemplate(bundleID: "com.apple.MobileSMS", appName: "Messages", style: .informal),
            AppTemplate(bundleID: "com.apple.Notes", appName: "Notes", style: .short),
        ]
        rewritingSettings.websiteTemplates = [
            WebsiteTemplate(host: "mail.google.com", style: .formal),
            WebsiteTemplate(host: "web.whatsapp.com", style: .informal),
        ]
        let emptySettings = AppSettings(defaults: ThrowawayDefaults.make(prefix: "murmeli.preview.rewriting-empty"))
        panes.append(("settings-rewriting", AnyView(RewritingPane(settings: rewritingSettings, model: readyModel,
                                                                  unloadModel: {}))))
        // Website icons (#237): drawn stand-ins, never loaded: a dark mark on clear, a full square, a light mark on clear.
        let iconSettings = AppSettings(defaults: ThrowawayDefaults.make(prefix: "murmeli.preview.rewriting-icons"))
        iconSettings.rewriteByApp = true
        iconSettings.websiteTemplates = [
            WebsiteTemplate(host: "example.com", style: .formal),
            WebsiteTemplate(host: "example.org", style: .informal),
            WebsiteTemplate(host: "example.net", style: .short),
            WebsiteTemplate(host: "noicon.example.com", style: .precise),
        ]
        WebsiteIcons.shared.preset(Self.standInIcon(.black, ground: nil), for: "example.com")
        WebsiteIcons.shared.preset(Self.standInIcon(.white, ground: .systemTeal), for: "example.org")
        WebsiteIcons.shared.preset(Self.standInIcon(NSColor(white: 0.9, alpha: 1), ground: nil), for: "example.net")
        panes.append(("settings-rewriting-icons", AnyView(RewritingPane(settings: iconSettings, model: readyModel,
                                                                        unloadModel: {}))))
        panes.append(("settings-rewriting-download", AnyView(RewritingPane(settings: emptySettings,
                                                                           model: downloadingModel, unloadModel: {}))))
        // A single modifier key without Accessibility access says so under its row, with Allow… (#215, AC22).
        let singleKeySettings = AppSettings(defaults: ThrowawayDefaults.make(prefix: "murmeli.preview.single-key"))
        singleKeySettings.pushToTalk = .modifierKey(.rightOption)
        panes.append(("settings-dictation-no-access", AnyView(DictationPane(
            settings: singleKeySettings, hotkeys: HotkeyManager(), permissions: Permissions(preview: .authorized, accessibility: false),
            words: WordsSection(settings: singleKeySettings, engine: engine, dictionaryStore: dictionaryStore)))))
        // Rewriting off with its rules kept: names and styles readable, nothing to change (#215, AC17).
        let offSettings = AppSettings(defaults: ThrowawayDefaults.make(prefix: "murmeli.preview.rewriting-off"))
        offSettings.appTemplates = rewritingSettings.appTemplates
        offSettings.websiteTemplates = rewritingSettings.websiteTemplates
        panes.append(("settings-rewriting-off", AnyView(RewritingPane(settings: offSettings, model: readyModel,
                                                                      unloadModel: {}))))
        // The pane on a Mac with less than 16 GB, with the memory warning under the timing line (#81).
        let smallMacModel = RewriteModel(folder: modelFolder)
        smallMacModel.showForPreview(.ready)
        smallMacModel.previewComfortableMemory = false
        panes.append(("settings-rewriting-small-mac", AnyView(RewritingPane(settings: rewritingSettings,
                                                                            model: smallMacModel, unloadModel: {}))))
        // The message after a delete, with Undo (#216, D-114), at a page's bottom.
        let undoMessages = UndoMessages()
        undoMessages.deleted(String(localized: "Dictation deleted"), undo: { true }, redo: {})
        panes.append(("undo-message", AnyView(UndoMessageView(messages: undoMessages).frame(width: 480, height: 110, alignment: .bottom))))
        for (name, pane) in panes {
            // A settings page as wide as in the smallest window; the others bring their own width.
            let settings = name.hasPrefix("settings-")
            let view = pane.frame(width: settings ? SettingsPageWidth.smallest - 2 * DesignScale.pageMargin : nil)
                .padding(.horizontal, settings ? DesignScale.pageMargin : 0)
                .padding(.vertical, settings ? DesignScale.l : 0)
                .background(Color.look(.surfaceContent))
            render(view, size: NSHostingView(rootView: view).fittingSize, to: folder.appendingPathComponent("\(name).png"))
        }

        // The setup assistant (#125, D-51) at each step, with nothing allowed yet and the model downloading, pictured as a
        // real window with its clear title bar and buttons, as the app shows it (#239, D-127). "How to dictate" is the
        // README's picture (`docs/setup-how-to-dictate.png`).
        let setupPermissions = Permissions(preview: .notDetermined, accessibility: false)
        let setupEngine = TranscriptionEngine()
        setupEngine.showStateForPreview(.downloading(0.42))
        for step in SetupSteps.Step.allCases {
            let assistant = SetupAssistant()
            assistant.show(step)
            let controller = HostingWindowController(title: String(localized: "Welcome to \(AppInfo.name)"),
                                                     size: SetupAssistantView.size, minimumSize: SetupAssistantView.size,
                                                     resizable: false, clearTitleBar: true) {
                SetupAssistantView(assistant: assistant, settings: appSettings, permissions: setupPermissions, engine: setupEngine)
            }
            controller.show(activating: false)
            controller.window?.alphaValue = 0
            RunLoop.main.run(until: Date().addingTimeInterval(0.8))
            if let frame = controller.window?.contentView?.superview,
               let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(frame.bounds.width * 2),
                                          pixelsHigh: Int(frame.bounds.height * 2), bitsPerSample: 8, samplesPerPixel: 4,
                                          hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                          bytesPerRow: 0, bitsPerPixel: 0) {
                rep.size = frame.bounds.size
                frame.cacheDisplay(in: frame.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?
                    .write(to: folder.appendingPathComponent("setup-\(step.rawValue).png"))
            }
            controller.close()
        }

        // The main window (#118, D-54) at each section, pictured as a real window, with its
        // buttons.
        for section in MainSection.allCases {
            let controller = DemoMode.sampleMainWindow(settings: appSettings, defaults: defaults, history: history,
                                                       section: section).controller
            // Drawn into the picture, never seen on the screen.
            controller.show(activating: false)
            controller.window?.alphaValue = 0
            RunLoop.main.run(until: Date().addingTimeInterval(1.0))
            // Twice the points in pixels on any display, like `render` (#68).
            if let frame = controller.window?.contentView?.superview,
               let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(frame.bounds.width * 2),
                                          pixelsHigh: Int(frame.bounds.height * 2), bitsPerSample: 8, samplesPerPixel: 4,
                                          hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                          bytesPerRow: 0, bitsPerPixel: 0) {
                rep.size = frame.bounds.size
                frame.cacheDisplay(in: frame.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?
                    .write(to: folder.appendingPathComponent("main-\(section.rawValue).png"))
            }
            controller.close()
        }

        // A note shown in its editor, styled, a new note (#199, D-106), and a meeting recorded before #272 (D-155).
        for state in ["note", "new", "meeting"] {
            let sample = DemoMode.sampleMainWindow(settings: appSettings, defaults: defaults, history: history,
                                                   section: state == "meeting" ? .meetings : .notes)
            let url = sample.folder.appendingPathComponent(state == "meeting" ? DemoMode.sampleMeetingNames[1] : DemoMode.sampleNoteNames[1])
            if state != "meeting" { try? Data(DemoMode.sampleNoteMarkdown.utf8).write(to: url) }
            sample.notes.detail.show([url])
            sample.controller.show(activating: false)
            sample.controller.window?.alphaValue = 0
            RunLoop.main.run(until: Date().addingTimeInterval(0.8))
            // The Meetings page starts without a selection; the bar's Open asks for a meeting this way.
            if state == "meeting" { sample.notes.requested = url }
            if state == "new" {
                sample.notes.detail.newNote()
                sample.notes.detail.savePause = .seconds(3_600)
                sample.notes.detail.text = "Garage anrufen\n\nWegen der Winterreifen und den Bremsen.\n"
            }
            RunLoop.main.run(until: Date().addingTimeInterval(0.8))
            if let frame = sample.controller.window?.contentView?.superview,
               let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(frame.bounds.width * 2),
                                          pixelsHigh: Int(frame.bounds.height * 2), bitsPerSample: 8, samplesPerPixel: 4,
                                          hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                          bytesPerRow: 0, bitsPerPixel: 0) {
                rep.size = frame.bounds.size
                frame.cacheDisplay(in: frame.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?
                    .write(to: folder.appendingPathComponent("main-notes-\(state).png"))
            }
            sample.controller.close()
        }

        // The Dictionary empty, long, with replacements, and with a folder that can't be reached (#198, D-105): a table
        // has no height of its own, so each is drawn in a window of the main window's default size.
        let longDictionary = (1...200).map { "Begriff \($0)" }.joined(separator: "\n") + "\n"
            + (1...40).map { "wort \($0) -> Wort \($0)" }.joined(separator: "\n") + "\n"
        let base = dictionaryURL.deletingLastPathComponent()
        let gone = base.appendingPathComponent("Disconnected drive/Murmeli", isDirectory: true)
        let cases: [(String, String, DictionaryKind, URL?)] = [
            ("dictionary-empty", "", .words, nil), ("dictionary-long", longDictionary, .words, nil),
            ("dictionary-replacements", longDictionary, .replacements, nil),
            ("dictionary-unreachable", longDictionary, .words, gone),
            // A new row being typed in, with the design system's field (#231).
            ("dictionary-new-word", longDictionary, .words, nil), ("dictionary-new-replacement", longDictionary, .replacements, nil),
        ]
        for (name, text, kind, chosen) in cases {
            let url = base.appendingPathComponent("\(name).txt")
            try? text.write(to: url, atomically: true, encoding: .utf8)
            let store = DictionaryStore(fileURL: url, folder: chosen)
            let controller = HostingWindowController(title: String(localized: "Dictionary"), size: NSSize(width: 720, height: 520),
                                                     minimumSize: NSSize(width: 540, height: 360)) {
                DictionaryPane(settings: appSettings, dictionaryStore: store,
                               corrections: .throwaway(dictionaryStore: store, added: [.term("Begriff 2")]),
                               stats: usageStats, kind: .constant(kind))
            }
            controller.show(activating: false)
            controller.window?.alphaValue = 0
            RunLoop.main.run(until: Date().addingTimeInterval(0.8))
            if name.hasPrefix("dictionary-new"), let coordinator = table(in: controller.window?.contentView)?.delegate
                as? DictionaryTable.Coordinator {
                coordinator.addRow()
                RunLoop.main.run(until: Date().addingTimeInterval(0.4))
            }
            // One picture with a selected row.
            if name == "dictionary-replacements" {
                table(in: controller.window?.contentView)?.selectRowIndexes(IndexSet(integer: 1), byExtendingSelection: false)
                RunLoop.main.run(until: Date().addingTimeInterval(0.3))
            }
            if let frame = controller.window?.contentView?.superview,
               let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(frame.bounds.width * 2),
                                          pixelsHigh: Int(frame.bounds.height * 2), bitsPerSample: 8, samplesPerPixel: 4,
                                          hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                          bytesPerRow: 0, bitsPerPixel: 0) {
                rep.size = frame.bounds.size
                frame.cacheDisplay(in: frame.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent("\(name).png"))
            }
            controller.close()
            _ = store
        }
        // What each info button shows (#66): popovers don't render off screen, so their content alone.
        for topic in HelpTopic.allCases {
            let view = HelpPopover(topic: topic).background(Color.look(.surfaceRaised))
            render(view, size: NSHostingView(rootView: view).fittingSize,
                   to: folder.appendingPathComponent("help-\(topic.rawValue).png"))
        }
        // A snippet's text, edited in a popover at its row (#198).
        let snippetEditor = SnippetTextEditor(text: "Best regards\nAlex Example\n{date}", save: { _ in nil }, cancel: {})
            .background(Color.look(.surfaceRaised))
        render(snippetEditor, size: NSHostingView(rootView: snippetEditor).fittingSize,
               to: folder.appendingPathComponent("dictionary-snippet-editor.png"))

        // Recording a meeting (#112, D-82): the reminder, then the bar recording and paused, with a notice.
        final class Silent: MeetingAudioSource {
            func start() throws {}
            func stop() {}
            func drain() -> [Float] { [] }
            var hasHeardSound: Bool { true }
        }
        let meetings = MeetingController(engine: engine, settings: appSettings,
                                         notes: NoteStore(settings: appSettings, defaultFolder: folder),
                                         speakers: SpeakerSeparator(standIn: {})) {
            .init(dictionary: .empty, languages: ["en"], removeDisfluencies: true, usage: LanguageUsage())
        }
        meetings.showReminder()
        meetings.cancel()
        let backdrop = StageBackdrop.gradient
        // With only the microphone, with an app, and with its longest error (#311, D-164).
        for (name, app) in [("meeting-reminder", nil), ("meeting-reminder-app", MeetingAppChoice(bundleID: "com.example.calls", name: "Calls")),
                            ("meeting-reminder-error", nil)] {
            meetings.showForPreview(app: app)
            if name.hasSuffix("error") { meetings.showStartErrorForChecks() }
            let reminder = MeetingReminderCard(controller: meetings).murmeliLook(onGlass: true).padding(16).background(backdrop)
            render(reminder, size: NSHostingView(rootView: reminder).fittingSize, to: folder.appendingPathComponent("\(name).png"))
        }
        let session = MeetingSession(
            appName: "Calls", appBundleID: "com.example.calls", microphone: Silent(), app: nil,
            microphoneOnlyReason: AppAudioTapError.unsupportedSystem.localizedDescription,
            transcribe: { _ in "" }, writer: MeetingNoteWriter(folder: folder, createFolder: false),
            names: MeetingController.sourceNames, heading: { _, _ in "" }, fileTitle: { _ in "" })
        // Speech in the wave, as the dictation pill's previews have it (#274).
        for step in 0..<40 { session.meter.push(Float(0.55 + 0.4 * sin(Double(step) * 0.8))) }
        for (name, paused) in [("meeting-recording", false), ("meeting-paused", true)] {
            if paused { session.pause() }
            let bar = MeetingSessionBar(session: session, controller: meetings).murmeliLook(onGlass: true).padding(16).background(backdrop)
            render(bar, size: NSHostingView(rootView: bar).fittingSize, to: folder.appendingPathComponent("\(name).png"))
        }

        // Speaker separation (#112, part 3, D-83): the bar after the meeting and its naming card.
        let told = MeetingSession(
            appName: "Calls", appBundleID: "com.example.calls", microphone: Silent(), app: Silent(),
            transcribe: { _ in "" }, writer: MeetingNoteWriter(folder: folder, createFolder: false),
            names: MeetingController.sourceNames, heading: { _, _ in "" }, fileTitle: { _ in "" })
        told.showFinishedForPreview(others: [.init(source: .others, start: 0, text: "Hello.", speaker: 1),
                                             .init(source: .others, start: 4, text: "Hi.", speaker: 2)],
                                    file: folder.appendingPathComponent("meeting.md"))
        meetings.present(told)
        for (name, naming) in [("meeting-saved-speakers", false), ("meeting-naming", true)] {
            meetings.showForPreview(naming: naming)
            let bar = MeetingSessionBar(session: told, controller: meetings).murmeliLook(onGlass: true).padding(16).background(backdrop)
            render(bar, size: NSHostingView(rootView: bar).fittingSize, to: folder.appendingPathComponent("\(name).png"))
        }
        meetings.showForPreview(naming: false)
        meetings.cancel()

        // A meeting without a transcript says why (#262, D-133): the microphone sent no sound, or no words came out.
        for (name, reason) in [("meeting-no-sound", MeetingEmptyReason.noMicrophoneSound), ("meeting-no-words", .noWords)] {
            let empty = MeetingSession(
                appName: nil, appBundleID: nil, microphone: Silent(), app: nil,
                transcribe: { _ in "" }, writer: MeetingNoteWriter(folder: folder, createFolder: false),
                names: MeetingController.sourceNames, heading: { _, _ in "" }, fileTitle: { _ in "" })
            empty.showEmptyForPreview(reason, notice: reason == .noMicrophoneSound ? .noMicrophoneSound : nil)
            let bar = MeetingSessionBar(session: empty, controller: meetings).murmeliLook(onGlass: true).padding(16).background(backdrop)
            render(bar, size: NSHostingView(rootView: bar).fittingSize, to: folder.appendingPathComponent("\(name).png"))
        }

        // A failed meeting: the capsule grows for its message rather than cutting it (#265).
        let failed = MeetingSession(
            appName: nil, appBundleID: nil, microphone: Silent(), app: nil,
            transcribe: { _ in "" }, writer: MeetingNoteWriter(folder: folder, createFolder: false),
            names: MeetingController.sourceNames, heading: { _, _ in "" }, fileTitle: { _ in "" })
        failed.showFailedForPreview()
        let failedBar = MeetingSessionBar(session: failed, controller: meetings).murmeliLook(onGlass: true).padding(16).background(backdrop)
        render(failedBar, size: NSHostingView(rootView: failedBar).fittingSize, to: folder.appendingPathComponent("meeting-failed.png"))

        // The question when the call seems over, and when it has been quiet (#264, D-135).
        for (name, kind) in [("meeting-ask-stop", MeetingEnd.Ask.muted), ("meeting-ask-quiet", .silence)] {
            let asking = MeetingSession(
                appName: nil, appBundleID: nil, microphone: Silent(), app: nil,
                transcribe: { _ in "" }, writer: MeetingNoteWriter(folder: folder, createFolder: false),
                names: MeetingController.sourceNames, heading: { _, _ in "" }, fileTitle: { _ in "" })
            asking.showQuestionForPreview(kind)
            let bar = MeetingSessionBar(session: asking, controller: meetings).murmeliLook(onGlass: true).padding(16).background(backdrop)
            render(bar, size: NSHostingView(rootView: bar).fittingSize, to: folder.appendingPathComponent("\(name).png"))
        }

        print("Wrote previews to \(folder.path)")
        return 0
    }

    static func table(in view: NSView?) -> NSTableView? {
        guard let view else { return nil }
        return view as? NSTableView ?? view.subviews.lazy.compactMap { table(in: $0) }.first
    }

    static func render<V: View>(_ view: V, size: NSSize, to url: URL) {
        let host = NSHostingView(rootView: view)
        host.frame = NSRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        // Give SwiftUI a few run loop turns to lay out and draw.
        RunLoop.main.run(until: Date().addingTimeInterval(0.4))
        draw(host, to: url)
    }

    /// Twice the points in pixels on any display, so the pictures stay sharp on a Retina screen (#68).
    static func draw(_ view: NSView, to url: URL) {
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(view.bounds.width * 2),
                                         pixelsHigh: Int(view.bounds.height * 2), bitsPerSample: 8, samplesPerPixel: 4,
                                         hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                         bytesPerRow: 0, bitsPerPixel: 0) else { return }
        rep.size = view.bounds.size
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }

    /// The Statistics section's width in the main window at its default size, and at its smallest (#203).
    static let statisticsWidth: CGFloat = 650
    static let statisticsNarrowWidth: CGFloat = 558

    /// The size the menu gives the statistics: its fixed width, the height that fits at that width
    /// (as `StatsMenuView.menuItem` measures it).
    static func menuSize<V: View>(_ view: V, width: CGFloat? = nil) -> NSSize {
        let width = width ?? StatsMenuView.width
        let height = NSHostingController(rootView: view)
            .sizeThatFits(in: CGSize(width: width, height: .greatestFiniteMagnitude)).height
        return NSSize(width: width, height: height.rounded(.up))
    }

    /// The menu bar icon in each state, on a light and a dark strip, tinted as the menu bar tints a
    /// template image (#40).
    static func menuBarIcons() -> some View {
        let phases: [StatusIcon.Phase] = [.ready, .downloading, .preparing, .failed, .recording, .transcribing]
        // A non-template icon (the red recording dot) resolves the marmot's color from the appearance it is
        // drawn in, as the menu bar draws it in its own; each strip draws it in its appearance.
        func drawn(_ image: NSImage, in appearance: NSAppearance?) -> NSImage {
            guard let appearance else { return image }
            return NSImage(size: image.size, flipped: false) { rect in
                appearance.performAsCurrentDrawingAppearance { image.draw(in: rect) }
                return true
            }
        }
        func strip(foreground: Color, background: Color, appearance: NSAppearance?) -> some View {
            HStack(spacing: 18) {
                ForEach(phases, id: \.self) { phase in
                    let look = StatusIcon.look(for: phase)
                    if let image = StatusItemController.iconImage(for: look) {
                        Image(nsImage: look.tintRed ? drawn(image, in: appearance) : image)
                            .renderingMode(look.tintRed ? .original : .template)
                            .foregroundStyle(foreground)
                    }
                }
            }
            .padding(.horizontal, 14)
            .frame(height: 24)
            .background(background)
        }
        return VStack(spacing: 0) {
            strip(foreground: .black, background: Color(white: 0.93), appearance: NSAppearance(named: .aqua))
            strip(foreground: .white, background: Color(white: 0.16), appearance: NSAppearance(named: .darkAqua))
        }
    }

    /// The most recent day with a dictation, to show the heatmap with the pointer on it.
    static func lastActiveDay(_ stats: DictationStats) -> Date? {
        let calendar = Calendar.current
        return (0..<400).lazy.compactMap { calendar.date(byAdding: .day, value: -$0, to: Date()) }
            .first { stats.wordsByDay[DictationStats.dayKey($0, calendar: calendar)] != nil }
    }

    /// About 13 months of made-up dictations, recorded oldest first so `since` lies more than a year back:
    /// busy weekdays, quiet weekends, a holiday gap. The same every time.
    static func yearOfStats(now: Date = Date()) -> DictationStats {
        var stats = DictationStats()
        let calendar = Calendar.current
        var seed: UInt64 = 23
        for daysBack in stride(from: 400, through: 0, by: -1) {
            guard let date = calendar.date(byAdding: .day, value: -daysBack, to: now) else { continue }
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            let roll = Int(seed >> 33) % 100
            let weekend = calendar.isDateInWeekend(date)
            if (40...54).contains(daysBack) || roll < (weekend ? 75 : 20) { continue }
            let words = 40 + (roll * 37) % (weekend ? 160 : 900)
            stats.record(text: Array(repeating: "Wort", count: words).joined(separator: " "),
                         speakingSeconds: Double(words) / 2.4, at: date)
        }
        return stats
    }
}
#endif
