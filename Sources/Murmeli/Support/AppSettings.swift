import Foundation
import MurmeliKit

/// User preferences, stored in `UserDefaults`.
@MainActor
final class AppSettings: ObservableObject {
    private enum Key {
        static let pushToTalk = "shortcut.pushToTalk"
        static let toggle = "shortcut.toggle"
        static let pasteLast = "shortcut.pasteLast"
        static let note = "shortcut.note"
        static let translate = "shortcut.translate"
        static let readAloud = "shortcut.readAloud"
        static let translationTarget = "translationTarget"
        static let notesFolder = "notesFolder"
        static let playSounds = "playSounds"
        static let muteWhileDictating = "muteWhileDictating"
        static let livePreview = "livePreview"
        static let restoreClipboard = "restoreClipboard"
        static let smartSpacing = "smartSpacing"
        static let capitalizeSentenceStart = "capitalizeSentenceStart"
        static let microphoneUID = "microphoneUID"
        static let removeDisfluencies = "removeDisfluencies"
        static let typingWordsPerMinute = "typingWordsPerMinute"
        static let historyRetention = "historyRetention"
        static let spokenLanguages = "spokenLanguages"
        static let dictionaryFolder = "dictionaryFolder"
        static let screenWords = "screenWords"
        static let learnFromCorrections = "learnFromCorrections"
        static let rewriteByApp = "rewriteByApp"
        static let appTemplates = "appTemplates"
        static let noteStyle = "noteStyle"
        static let websiteTemplates = "websiteTemplates"
        static let hasLaunchedBefore = "hasLaunchedBefore"
        /// The system key for an app's own language, read by Foundation at launch.
        static let appleLanguages = "AppleLanguages"
    }

    struct Language: Identifiable {
        let code: String
        /// The language's name in that language.
        let name: String
        var id: String { code }
    }

    /// Languages the interface is translated into.
    static let languages = [
        Language(code: "en", name: "English"), Language(code: "de", name: "Deutsch"),
        Language(code: "fr", name: "Français"), Language(code: "it", name: "Italiano"),
        Language(code: "es", name: "Español"),
    ]

    private let defaults: UserDefaults

    /// `nil` means the shortcut is switched off.
    @Published var pushToTalk: Shortcut? { didSet { store(pushToTalk, forKey: Key.pushToTalk) } }
    @Published var toggle: Shortcut? { didSet { store(toggle, forKey: Key.toggle) } }
    @Published var pasteLast: Shortcut? { didSet { store(pasteLast, forKey: Key.pasteLast) } }
    /// Starts and saves a voice note (#85); off until you set it.
    @Published var note: Shortcut? { didSet { store(note, forKey: Key.note) } }
    /// Starts a dictation that is translated into `translationTarget` before it is pasted (#65, D-52).
    @Published var translate: Shortcut? { didSet { store(translate, forKey: Key.translate) } }
    /// Reads the selected text aloud; off until you turn it on (#132, D-72).
    @Published var readAloud: Shortcut? { didSet { store(readAloud, forKey: Key.readAloud) } }
    /// The language the translate shortcut writes in; only languages in `TranslateFlow.targets` take effect.
    @Published var translationTarget: String { didSet { defaults.set(translationTarget, forKey: Key.translationTarget) } }
    /// Where voice notes go (#85, D-42); `nil` is Documents/Murmeli Notes.
    @Published var notesFolder: String? { didSet { defaults.set(notesFolder, forKey: Key.notesFolder) } }
    @Published var playSounds: Bool { didSet { defaults.set(playSounds, forKey: Key.playSounds) } }
    /// Mutes the sound output while recording (#74, D-37, D-49); on unless turned off.
    @Published var muteWhileDictating: Bool {
        didSet { defaults.set(muteWhileDictating, forKey: Key.muteWhileDictating) }
    }
    @Published var livePreview: Bool { didSet { defaults.set(livePreview, forKey: Key.livePreview) } }
    @Published var restoreClipboard: Bool { didSet { defaults.set(restoreClipboard, forKey: Key.restoreClipboard) } }
    @Published var smartSpacing: Bool { didSet { defaults.set(smartSpacing, forKey: Key.smartSpacing) } }
    @Published var capitalizeSentenceStart: Bool {
        didSet { defaults.set(capitalizeSentenceStart, forKey: Key.capitalizeSentenceStart) }
    }
    /// `nil` means the system default input.
    @Published var microphoneUID: String? { didSet { defaults.set(microphoneUID, forKey: Key.microphoneUID) } }
    @Published var removeDisfluencies: Bool {
        didSet { defaults.set(removeDisfluencies, forKey: Key.removeDisfluencies) }
    }
    /// Your typing speed, for the time saved in the statistics.
    @Published var typingWordsPerMinute: Int {
        didSet {
            let range = DictationStats.typingWordsPerMinuteRange
            let clamped = min(max(typingWordsPerMinute, range.lowerBound), range.upperBound)
            if clamped != typingWordsPerMinute {
                typingWordsPerMinute = clamped
            } else {
                defaults.set(typingWordsPerMinute, forKey: Key.typingWordsPerMinute)
            }
        }
    }
    /// The languages you dictate in (codes from `SpeechLanguages.all`). Empty means any language.
    @Published var spokenLanguages: [String] {
        didSet { defaults.set(spokenLanguages, forKey: Key.spokenLanguages) }
    }
    /// The folder of the dictionary file, `nil` for Murmeli's own folder (D-25). A plain path: the app is not
    /// sandboxed.
    @Published var dictionaryFolder: String? {
        didSet { defaults.set(dictionaryFolder, forKey: Key.dictionaryFolder) }
    }
    /// Boost special words of the window you dictate into (#37, beta). Off by default, also after an update.
    @Published var useScreenWords: Bool { didSet { defaults.set(useScreenWords, forKey: Key.screenWords) } }
    /// Add words you correct twice right after dictating to the dictionary (#77, D-41, D-49). Off by default,
    /// also after an update.
    @Published var learnFromCorrections: Bool {
        didSet { defaults.set(learnFromCorrections, forKey: Key.learnFromCorrections) }
    }
    /// Rewrite dictations by app (#38, beta). Off by default, also after an update.
    @Published var rewriteByApp: Bool { didSet { defaults.set(rewriteByApp, forKey: Key.rewriteByApp) } }
    /// The apps whose dictations are rewritten, and in which style.
    @Published var appTemplates: [AppTemplate] {
        didSet { defaults.set(AppTemplates.encode(appTemplates), forKey: Key.appTemplates) }
    }
    /// The style voice notes are rewritten in (#85, D-42), `nil` to keep them as spoken (the default).
    @Published var noteStyle: RewriteStyle? { didSet { defaults.set(noteStyle?.rawValue, forKey: Key.noteStyle) } }
    /// Rules for websites in browsers (#79, D-40): hosts and styles only.
    @Published var websiteTemplates: [WebsiteTemplate] {
        didSet { defaults.set(WebsiteTemplates.encode(websiteTemplates), forKey: Key.websiteTemplates) }
    }
    /// How long dictations stay in the history.
    @Published var historyRetention: HistoryRetention {
        didSet { defaults.set(historyRetention.rawValue, forKey: Key.historyRetention) }
    }
    /// Interface language code, `nil` to follow macOS. Takes effect after a restart.
    @Published var appLanguage: String? {
        didSet {
            if let appLanguage {
                defaults.set([appLanguage], forKey: Key.appleLanguages)
            } else {
                defaults.removeObject(forKey: Key.appleLanguages)
            }
        }
    }

    let isFirstLaunch: Bool
    private let languageAtLaunch: String?

    var languageNeedsRestart: Bool { appLanguage != languageAtLaunch }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        pushToTalk = Self.loadShortcut(defaults, Key.pushToTalk, fallback: .defaultPushToTalk)
        toggle = Self.loadShortcut(defaults, Key.toggle, fallback: .defaultToggle)
        // Off on new installations and after an update: no fallback for a key never set (#76).
        pasteLast = Self.loadShortcut(defaults, Key.pasteLast, fallback: nil)
        note = Self.loadShortcut(defaults, Key.note, fallback: nil)
        translate = Self.loadShortcut(defaults, Key.translate, fallback: nil)
        readAloud = Self.loadShortcut(defaults, Key.readAloud, fallback: nil)
        translationTarget = defaults.string(forKey: Key.translationTarget)
            .flatMap { TranslateFlow.targets.contains($0) ? $0 : nil } ?? TranslateFlow.targets[0]
        notesFolder = defaults.string(forKey: Key.notesFolder)
        playSounds = defaults.object(forKey: Key.playSounds) as? Bool ?? true
        muteWhileDictating = defaults.object(forKey: Key.muteWhileDictating) as? Bool ?? true
        livePreview = defaults.object(forKey: Key.livePreview) as? Bool ?? true
        restoreClipboard = defaults.object(forKey: Key.restoreClipboard) as? Bool ?? true
        smartSpacing = defaults.object(forKey: Key.smartSpacing) as? Bool ?? true
        capitalizeSentenceStart = defaults.object(forKey: Key.capitalizeSentenceStart) as? Bool ?? true
        microphoneUID = defaults.string(forKey: Key.microphoneUID)
        removeDisfluencies = defaults.object(forKey: Key.removeDisfluencies) as? Bool ?? true
        // D-20: a new installation starts at 60 words per minute; an installation of 1.0.0 that never set it
        // keeps the 40 it showed then. D-24: the languages start as the Mac's, saved once.
        let firstLaunch = !defaults.bool(forKey: Key.hasLaunchedBefore)
        let speed = SettingDefault.resolve(
            stored: defaults.object(forKey: Key.typingWordsPerMinute) as? Int, isFirstLaunch: firstLaunch,
            legacy: { DictationStats.legacyTypingWordsPerMinute }, current: DictationStats.defaultTypingWordsPerMinute)
        typingWordsPerMinute = speed.value
        if speed.save { defaults.set(speed.value, forKey: Key.typingWordsPerMinute) }
        let languages = SpeechLanguages.initial(
            stored: defaults.stringArray(forKey: Key.spokenLanguages), isFirstLaunch: firstLaunch,
            preferredLanguages: Locale.preferredLanguages, regionCode: Locale.current.region?.identifier)
        spokenLanguages = languages.value
        if languages.save { defaults.set(languages.value, forKey: Key.spokenLanguages) }
        dictionaryFolder = defaults.string(forKey: Key.dictionaryFolder)
        useScreenWords = defaults.object(forKey: Key.screenWords) as? Bool ?? false
        learnFromCorrections = defaults.object(forKey: Key.learnFromCorrections) as? Bool ?? false
        rewriteByApp = defaults.object(forKey: Key.rewriteByApp) as? Bool ?? false
        appTemplates = AppTemplates.decode(defaults.data(forKey: Key.appTemplates))
        websiteTemplates = WebsiteTemplates.decode(defaults.data(forKey: Key.websiteTemplates))
        noteStyle = defaults.string(forKey: Key.noteStyle).flatMap(RewriteStyle.init(rawValue:))
        historyRetention = defaults.string(forKey: Key.historyRetention).flatMap(HistoryRetention.init(rawValue:))
            ?? .default
        // Only the app's own setting counts; `defaults.array(forKey:)` would also return the system list.
        let ownLanguages = defaults.persistentDomain(forName: Bundle.main.bundleIdentifier ?? "")?[Key.appleLanguages]
        let ownLanguage = (ownLanguages as? [String])?.first
        let language = Self.languages.first { ownLanguage?.hasPrefix($0.code) == true }?.code
        appLanguage = language
        languageAtLaunch = language
        isFirstLaunch = firstLaunch
        defaults.set(true, forKey: Key.hasLaunchedBefore)
    }

    // A missing key means "never set" (use the default); empty data means "switched off".
    private static func loadShortcut(_ defaults: UserDefaults, _ key: String, fallback: Shortcut?) -> Shortcut? {
        guard let data = defaults.data(forKey: key) else { return fallback }
        if data.isEmpty { return nil }
        return (try? JSONDecoder().decode(Shortcut.self, from: data)) ?? fallback
    }

    private func store(_ shortcut: Shortcut?, forKey key: String) {
        let data = shortcut.flatMap { try? JSONEncoder().encode($0) } ?? Data()
        defaults.set(data, forKey: key)
    }
}
