import AppKit
import MurmeliKit
import SwiftUI

/// Every setting the sidebar's search finds (#181, D-97): its row's title and section as the page shows them, and its
/// page. A new setting gets a case here and `.settingsItem(_:)` on its row; `demo check` finds every case on its page.
enum SettingsItem: String, CaseIterable, Identifiable {
    // General
    case microphone, accessibility
    case removeFillers, liveText, pillPlace, smartSpacing, capitalize, restoreClipboard, playSounds, typingSpeed, openAtLogin
    case murmeliFolder, syncSettings
    case appLanguage
    case offerMeetings, stopMeetings, meetingSpeakers
    // Dictation
    case pushToTalk, handsFree, pasteLast, voiceNoteShortcut, translateShortcut, readAloud, translateKey
    case wordBoost, screenWords, correctionWords
    case translateInto
    case microphoneInput, muteWhileDictating
    // Languages
    case spokenLanguages, addLanguage, speechModel
    case readAloudVoice, readAloudSpeed
    // Rewriting
    case rewriteByApp, languageModel, appRules, websiteRules, noteStyle
    // About
    case updateCheck, tutorial

    var id: String { rawValue }

    var pane: SettingsWindowController.Pane {
        switch self {
        case .microphone, .accessibility, .removeFillers, .liveText, .pillPlace, .smartSpacing, .capitalize, .restoreClipboard,
             .playSounds, .typingSpeed, .openAtLogin, .murmeliFolder, .syncSettings, .appLanguage, .offerMeetings,
             .stopMeetings, .meetingSpeakers:
            return .general
        case .pushToTalk, .handsFree, .pasteLast, .voiceNoteShortcut, .translateShortcut, .readAloud, .wordBoost,
             .translateKey, .screenWords, .correctionWords, .microphoneInput, .muteWhileDictating:
            return .dictation
        case .spokenLanguages, .addLanguage, .translateInto, .readAloudVoice, .readAloudSpeed, .speechModel:
            return .languages
        case .rewriteByApp, .languageModel, .appRules, .websiteRules, .noteStyle:
            return .rewriting
        case .updateCheck, .tutorial:
            return .about
        }
    }

    /// The row's title, as on the row.
    var title: String {
        switch self {
        case .microphone: return String(localized: "Microphone")
        case .accessibility: return String(localized: "Accessibility")
        case .removeFillers: return String(localized: "Remove filler words and self-corrections")
        case .liveText: return String(localized: "Show live text while speaking")
        case .pillPlace: return String(localized: "Pill position")
        case .smartSpacing: return String(localized: "Add a space when continuing a sentence")
        case .capitalize: return String(localized: "Capitalize the start of a sentence")
        case .restoreClipboard: return String(localized: "Restore the clipboard after pasting")
        case .playSounds: return String(localized: "Play sounds")
        case .typingSpeed: return String(localized: "Your typing speed")
        case .openAtLogin: return String(localized: "Open at login")
        case .murmeliFolder: return String(localized: "Folder")
        case .syncSettings: return String(localized: "Sync settings through this folder")
        case .appLanguage: return String(localized: "App language")
        case .offerMeetings: return String(localized: "Offer to record when a call starts")
        case .stopMeetings: return String(localized: "Stop recording when the call ends")
        case .meetingSpeakers: return String(localized: "Tell the other speakers apart")
        case .pushToTalk: return String(localized: "Push to talk")
        case .handsFree: return String(localized: "Hands-free")
        case .pasteLast: return String(localized: "Paste last dictation")
        case .voiceNoteShortcut: return String(localized: "Voice note")
        case .translateShortcut: return String(localized: "Translate")
        case .readAloud: return String(localized: "Read aloud")
        case .wordBoost: return String(localized: "Word boost")
        case .screenWords: return String(localized: "Use words on screen")
        case .correctionWords: return String(localized: "Add words from my corrections")
        case .translateKey: return String(localized: "Translate while talking")
        case .translateInto: return String(localized: "Translate into")
        case .microphoneInput: return String(localized: "Input")
        case .muteWhileDictating: return String(localized: "Mute sound while dictating")
        case .spokenLanguages: return String(localized: "Languages you speak")
        case .addLanguage: return String(localized: "Add language")
        case .speechModel: return TranscriptionEngine.modelName
        case .readAloudVoice: return String(localized: "Voice")
        case .readAloudSpeed: return String(localized: "Speed")
        case .rewriteByApp: return String(localized: "Rewrite by app")
        case .languageModel: return String(localized: "Language model")
        case .appRules: return String(localized: "Apps")
        case .websiteRules: return String(localized: "Websites")
        case .noteStyle: return String(localized: "Style")
        case .tutorial: return String(localized: "Tutorial")
        case .updateCheck: return String(localized: "Check automatically")
        }
    }

    /// The section the row is in, also searched, or the page's name.
    var section: String {
        switch self {
        case .microphone, .accessibility: return String(localized: "Permissions")
        case .removeFillers, .smartSpacing, .capitalize: return String(localized: "Writing")
        case .liveText, .pillPlace, .playSounds, .restoreClipboard: return String(localized: "While you dictate")
        case .appLanguage, .typingSpeed, .openAtLogin: return String(localized: "App")
        case .noteStyle: return String(localized: "Voice notes")
        case .updateCheck: return String(localized: "Updates")
        case .tutorial: return String(localized: "Help")
        case .murmeliFolder, .syncSettings: return String(localized: "Murmeli folder")
        case .offerMeetings, .stopMeetings, .meetingSpeakers: return String(localized: "Meetings")
        case .pushToTalk, .handsFree, .pasteLast, .voiceNoteShortcut, .translateShortcut, .readAloud, .translateKey:
            return String(localized: "Shortcuts")
        case .wordBoost, .screenWords, .correctionWords: return String(localized: "Words")
        case .translateInto: return String(localized: "Translation")
        case .microphoneInput, .muteWhileDictating: return String(localized: "Microphone")
        case .speechModel: return String(localized: "Speech model")
        case .readAloudVoice, .readAloudSpeed: return String(localized: "Read aloud")
        default: return pane.title
        }
    }

    /// Whether the row is there on this Mac (translating needs macOS 26).
    var isAvailable: Bool {
        switch self {
        case .translateShortcut, .translateKey, .translateInto: return AppleTranslator.isAvailable
        case .updateCheck: return Updater.showsSettings
        // Telling an app's processes apart needs macOS 14.2 (#226, D-119).
        case .offerMeetings: return MeetingController.canNoticeCalls
        case .meetingSpeakers: return SpeakerSeparator.isSupported
        default: return true
        }
    }

    /// The settings matching what was typed, in page order.
    static func matching(_ query: String) -> [SettingsItem] {
        allCases.filter { $0.isAvailable && SettingsSearch.matches(query, [$0.title, $0.section]) }
    }

    var anchorIdentifier: NSUserInterfaceItemIdentifier { NSUserInterfaceItemIdentifier("settings.item.\(rawValue)") }
}

extension View {
    /// Marks a settings row for the sidebar's search, which scrolls to it and shows it for a moment (#181, D-97).
    func settingsItem(_ item: SettingsItem) -> some View {
        background(SettingsAnchor(item: item))
    }
}

/// An empty view behind a row that the page can find, scroll to and light up.
private struct SettingsAnchor: NSViewRepresentable {
    let item: SettingsItem

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        view.identifier = item.anchorIdentifier
        view.wantsLayer = true
        view.layer?.cornerRadius = DesignScale.controlRadius
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {}
}

enum SettingsReveal {
    /// The row's anchor in a page, if the row is shown.
    static func anchor(_ item: SettingsItem, in root: NSView?) -> NSView? {
        guard let root else { return nil }
        if root.identifier == item.anchorIdentifier { return root }
        for view in root.subviews {
            if let found = anchor(item, in: view) { return found }
        }
        return nil
    }

    /// Scrolls the row into view with some room around it and lights it up for a moment; false when it isn't there.
    @discardableResult
    static func reveal(_ item: SettingsItem, in root: NSView?) -> Bool {
        guard let view = anchor(item, in: root) else { return false }
        view.scrollToVisible(view.bounds.insetBy(dx: 0, dy: -DesignScale.xl))
        guard let layer = view.layer else { return true }
        // The layer stays clear; only the animation shows the tint, held for 1.2 s and faded in 0.6 s.
        layer.backgroundColor = NSColor.clear.cgColor
        var tint = NSColor.clear.cgColor
        view.effectiveAppearance.performAsCurrentDrawingAppearance { tint = NSColor.look(.accentSoft).cgColor }
        let light = CAKeyframeAnimation(keyPath: "backgroundColor")
        light.values = [tint, tint, NSColor.clear.cgColor]
        light.keyTimes = [0, 0.67, 1]
        light.duration = 1.8
        layer.add(light, forKey: "reveal")
        return true
    }
}
