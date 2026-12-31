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
        static let translateKey = "shortcut.translateKey"
        static let readAloud = "shortcut.readAloud"
        static let translationTarget = "translationTarget"
        static let notesFolder = "notesFolder"
        static let playSounds = "playSounds"
        static let meetingSpeakers = "meetingSpeakers"
        static let offerMeetings = "offerMeetings"
        static let stopMeetingsAtCallEnd = "stopMeetingsAtCallEnd"
        static let notesListWidth = "notesListWidth"
        static let pillPlace = "pillPlace"
        static let muteWhileDictating = "muteWhileDictating"
        static let livePreview = "livePreview"
        static let restoreClipboard = "restoreClipboard"
        static let smartSpacing = "smartSpacing"
        static let capitalizeSentenceStart = "capitalizeSentenceStart"
        static let microphoneUID = "microphoneUID"
        static let microphoneName = "microphoneName"
        static let removeDisfluencies = "removeDisfluencies"
        static let typingWordsPerMinute = "typingWordsPerMinute"
        static let historyRetention = "historyRetention"
        static let readAloudVoices = "readAloudVoices"
        static let readAloudRate = "readAloudRate"
        static let spokenLanguages = "spokenLanguages"
        static let dictionaryFolder = "dictionaryFolder"
        static let screenWords = "screenWords"
        static let learnFromCorrections = "learnFromCorrections"
        static let rewriteByApp = "rewriteByApp"
        static let appTemplates = "appTemplates"
        static let noteStyle = "noteStyle"
        static let websiteTemplates = "websiteTemplates"
        static let hasLaunchedBefore = "hasLaunchedBefore"
        static let syncSettings = "syncSettings"
        static let murmeliFolder = "murmeliFolder"
        static let syncDevice = "syncDevice"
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
    private let perMac: PerMacSettings

    /// `nil` means the shortcut is switched off.
    @Published var pushToTalk: Shortcut? {
        didSet {
            store(pushToTalk, forKey: Key.pushToTalk)
            // The translate key can't be the same kind of key as push to talk (D-160).
            if let talk = pushToTalk?.modifierKey, translateKey?.flag == talk.flag { translateKey = nil }
        }
    }
    @Published var toggle: Shortcut? { didSet { store(toggle, forKey: Key.toggle) } }
    @Published var pasteLast: Shortcut? { didSet { store(pasteLast, forKey: Key.pasteLast) } }
    /// Starts and saves a voice note (#85); ⌥⇧N in a new installation, off in one that never set it (#185, D-92).
    @Published var note: Shortcut? { didSet { store(note, forKey: Key.note) } }
    /// Starts a dictation that is translated into `translationTarget` before it is pasted (#65, D-52).
    @Published var translate: Shortcut? { didSet { store(translate, forKey: Key.translate) } }
    /// Reads the selected text aloud (#132, D-72); ⌥⇧S on a new installation (D-116).
    @Published var readAloud: Shortcut? { didSet { store(readAloud, forKey: Key.readAloud) } }
    /// Held with a single-key push-to-talk, it translates that dictation (D-160); off until chosen. Per Mac, like the
    /// shortcuts.
    @Published var translateKey: ModifierKey? {
        didSet { defaults.set(translateKey.map { Int($0.rawValue) }, forKey: Key.translateKey) }
    }
    /// The language the translate shortcut writes in; only languages in `TranslateFlow.targets` take effect.
    @Published var translationTarget: String { didSet { defaults.set(translationTarget, forKey: Key.translationTarget) } }
    /// Where voice notes go (#85, D-42); `nil` is Documents/Murmeli Notes.
    @Published var notesFolder: String? { didSet { defaults.set(notesFolder, forKey: Key.notesFolder) } }
    @Published var playSounds: Bool { didSet { defaults.set(playSounds, forKey: Key.playSounds) } }
    /// Tells the others in a meeting apart (#112, part 3, D-83); off until turned on in Settings → General, which
    /// downloads the speaker model. Not synced: each Mac downloads its own model.
    @Published var meetingSpeakers: Bool { didSet { defaults.set(meetingSpeakers, forKey: Key.meetingSpeakers) } }
    /// The meeting reminder appears by itself when a call starts in another app (#226, D-119); on unless turned off.
    @Published var offerMeetings: Bool { didSet { defaults.set(offerMeetings, forKey: Key.offerMeetings) } }
    /// A meeting stops by itself when its call ends, and asks when that isn't sure (#264, D-135); on unless turned off.
    @Published var stopMeetingsAtCallEnd: Bool {
        didSet { defaults.set(stopMeetingsAtCallEnd, forKey: Key.stopMeetingsAtCallEnd) }
    }
    /// Where the pill shows (#263, D-136): chosen by dragging it or in General; this Mac's screens, so never synced.
    @Published var pillPlace: PillPlace { didSet { defaults.set(pillPlace.rawValue, forKey: Key.pillPlace) } }
    /// The notes list's dragged width (#229, D-120): this Mac's screen, so never synced.
    @Published var notesListWidth: Double { didSet { defaults.set(notesListWidth, forKey: Key.notesListWidth) } }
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
    @Published var microphoneUID: String? {
        didSet {
            defaults.set(microphoneUID, forKey: Key.microphoneUID)
            // The name belongs to the microphone chosen before; the page that chose this one knows its own.
            if microphoneUID != oldValue { microphoneName = nil }
        }
    }
    /// The chosen microphone's name, so Settings can name it while it isn't connected (#286, D-145). Stays on this Mac, like
    /// the choice itself, and is never logged.
    @Published var microphoneName: String? { didSet { defaults.set(microphoneName, forKey: Key.microphoneName) } }
    @Published var removeDisfluencies: Bool {
        didSet { defaults.set(removeDisfluencies, forKey: Key.removeDisfluencies) }
    }
    /// Your typing speed, for the time saved in the statistics.
    @Published var typingWordsPerMinute: Int {
        didSet {
            let range = DictationStats.typingWordsPerMinuteRange
            let clamped = min(max(typingWordsPerMinute, range.lowerBound), range.upperBound)
            // Stored also when corrected: setting it here doesn't run this again (#286).
            if clamped != typingWordsPerMinute { typingWordsPerMinute = clamped }
            defaults.set(clamped, forKey: Key.typingWordsPerMinute)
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
    /// Add words you correct twice right after dictating to the dictionary (#77, D-41). On by default (#182, D-90);
    /// a choice you made stays.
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
    /// The voice chosen for reading aloud, per language ("de" → a voice identifier); a language without one reads with
    /// its most natural installed voice (#202, D-104).
    @Published var readAloudVoices: [String: String] {
        didSet { defaults.set(readAloudVoices, forKey: Key.readAloudVoices) }
    }
    /// How fast reading aloud speaks, as `AVSpeechUtterance.rate` counts it (#202, D-104).
    @Published var readAloudRate: Double {
        didSet {
            // An assignment inside didSet runs no second didSet: the clamped value is written here either way.
            let clamped = ReadAloud.clampedRate(readAloudRate)
            if clamped != readAloudRate { readAloudRate = clamped }
            defaults.set(clamped, forKey: Key.readAloudRate)
        }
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

    /// Settings sync between Macs through the dictionary's folder (#121, D-80); this Mac's choice, never synced.
    @Published var syncSettings: Bool { didSet { defaults.set(syncSettings, forKey: Key.syncSettings) } }
    /// The Murmeli folder (#200, D-107) with `Dictionary`, `Notes` and `Settings`; nil until one is chosen or moved
    /// into, while an installation from before keeps its folders.
    @Published var murmeliFolder: String? { didSet { defaults.set(murmeliFolder, forKey: Key.murmeliFolder) } }

    /// A random ID for this Mac's settings file in the sync folder, made once; never the Mac's name. Settings copied to a
    /// new Mac (Migration Assistant) get a new ID there, or both Macs would write one file and never sync (#280, D-142):
    /// the ID counts only while the settings macOS keeps per Mac hold it too, which copied settings don't bring along.
    var syncDevice: String {
        let saved = defaults.string(forKey: Key.syncDevice)
        if let saved, !saved.isEmpty, saved == perMac.string(Key.syncDevice) { return saved }
        let id = String(UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(12))
        defaults.set(id, forKey: Key.syncDevice)
        perMac.set(id, Key.syncDevice)
        return id
    }

    let isFirstLaunch: Bool
    private let languageAtLaunch: String?

    var languageNeedsRestart: Bool { appLanguage != languageAtLaunch }

    /// - Parameter perMac: settings of this Mac only; a throwaway store (UI checks, previews) keeps them in itself.
    init(defaults: UserDefaults = .standard, perMac: PerMacSettings? = nil) {
        self.defaults = defaults
        self.perMac = perMac ?? (defaults === UserDefaults.standard ? .system : .inside(defaults))
        let firstLaunch = !defaults.bool(forKey: Key.hasLaunchedBefore)
        pushToTalk = Self.loadShortcut(defaults, Key.pushToTalk, fallback: .defaultPushToTalk)
        toggle = Self.loadShortcut(defaults, Key.toggle, fallback: .defaultToggle)
        // D-116: on a new installation every action has its standard shortcut, saved once; an older installation that never
        // set one keeps it off, as D-92 did for voice notes.
        pasteLast = Self.newInstallShortcut(defaults, Key.pasteLast, standard: .defaultPasteLast, isFirstLaunch: firstLaunch)
        translate = Self.newInstallShortcut(defaults, Key.translate, standard: .defaultTranslate, isFirstLaunch: firstLaunch)
        readAloud = Self.newInstallShortcut(defaults, Key.readAloud, standard: .defaultReadAloud, isFirstLaunch: firstLaunch)
        translateKey = (defaults.object(forKey: Key.translateKey) as? Int)
            .flatMap(UInt16.init(exactly:)).flatMap(ModifierKey.init(rawValue:))
        translationTarget = defaults.string(forKey: Key.translationTarget)
            .flatMap { TranslateFlow.targets.contains($0) ? $0 : nil } ?? TranslateFlow.targets[0]
        notesFolder = defaults.string(forKey: Key.notesFolder)
        playSounds = defaults.object(forKey: Key.playSounds) as? Bool ?? true
        meetingSpeakers = defaults.bool(forKey: Key.meetingSpeakers)
        offerMeetings = defaults.object(forKey: Key.offerMeetings) as? Bool ?? true
        stopMeetingsAtCallEnd = defaults.object(forKey: Key.stopMeetingsAtCallEnd) as? Bool ?? true
        notesListWidth = defaults.object(forKey: Key.notesListWidth) as? Double ?? Double(NotesListWidth.standard)
        pillPlace = PillPlace(stored: defaults.string(forKey: Key.pillPlace))
        muteWhileDictating = defaults.object(forKey: Key.muteWhileDictating) as? Bool ?? true
        livePreview = defaults.object(forKey: Key.livePreview) as? Bool ?? true
        restoreClipboard = defaults.object(forKey: Key.restoreClipboard) as? Bool ?? true
        smartSpacing = defaults.object(forKey: Key.smartSpacing) as? Bool ?? true
        capitalizeSentenceStart = defaults.object(forKey: Key.capitalizeSentenceStart) as? Bool ?? true
        microphoneUID = defaults.string(forKey: Key.microphoneUID)
        microphoneName = defaults.string(forKey: Key.microphoneName)
        removeDisfluencies = defaults.object(forKey: Key.removeDisfluencies) as? Bool ?? true
        // D-20: a new installation starts at 60 words per minute; an installation of 1.0.0 that never set it
        // keeps the 40 it showed then. D-24: the languages start as the Mac's, saved once.
        let speed = SettingDefault.resolve(
            stored: defaults.object(forKey: Key.typingWordsPerMinute) as? Int, isFirstLaunch: firstLaunch,
            legacy: { DictationStats.legacyTypingWordsPerMinute }, current: DictationStats.defaultTypingWordsPerMinute)
        typingWordsPerMinute = speed.value
        if speed.save { defaults.set(speed.value, forKey: Key.typingWordsPerMinute) }
        // D-92: voice notes start on in a new installation, saved once; an older one that never set the shortcut
        // keeps it off. A shortcut turned off is stored as empty data and stays off.
        note = Self.newInstallShortcut(defaults, Key.note, standard: .defaultNote, isFirstLaunch: firstLaunch)
        let languages = SpeechLanguages.initial(
            stored: defaults.stringArray(forKey: Key.spokenLanguages), isFirstLaunch: firstLaunch,
            preferredLanguages: Locale.preferredLanguages, regionCode: Locale.current.region?.identifier)
        spokenLanguages = languages.value
        if languages.save { defaults.set(languages.value, forKey: Key.spokenLanguages) }
        dictionaryFolder = defaults.string(forKey: Key.dictionaryFolder)
        useScreenWords = defaults.object(forKey: Key.screenWords) as? Bool ?? false
        learnFromCorrections = defaults.object(forKey: Key.learnFromCorrections) as? Bool ?? true
        rewriteByApp = defaults.object(forKey: Key.rewriteByApp) as? Bool ?? false
        appTemplates = AppTemplates.decode(defaults.data(forKey: Key.appTemplates))
        websiteTemplates = WebsiteTemplates.decode(defaults.data(forKey: Key.websiteTemplates))
        noteStyle = defaults.string(forKey: Key.noteStyle).flatMap(RewriteStyle.init(rawValue:))
        historyRetention = defaults.string(forKey: Key.historyRetention).flatMap(HistoryRetention.init(rawValue:))
            ?? .default
        readAloudVoices = defaults.dictionary(forKey: Key.readAloudVoices) as? [String: String] ?? [:]
        readAloudRate = ReadAloud.clampedRate(defaults.object(forKey: Key.readAloudRate) as? Double ?? ReadAloud.defaultRate)
        // Only the app's own setting counts; `defaults.array(forKey:)` would also return the system list.
        let ownLanguages = defaults.persistentDomain(forName: Bundle.main.bundleIdentifier ?? "")?[Key.appleLanguages]
        let ownLanguage = (ownLanguages as? [String])?.first
        let language = Self.languages.first { ownLanguage?.hasPrefix($0.code) == true }?.code
        appLanguage = language
        languageAtLaunch = language
        syncSettings = defaults.object(forKey: Key.syncSettings) as? Bool ?? false
        murmeliFolder = defaults.string(forKey: Key.murmeliFolder)
        isFirstLaunch = firstLaunch
        defaults.set(true, forKey: Key.hasLaunchedBefore)
    }

    // A missing key means "never set" (use the default); empty data means "switched off".
    private static func loadShortcut(_ defaults: UserDefaults, _ key: String, fallback: Shortcut?) -> Shortcut? {
        guard let data = defaults.data(forKey: key) else { return fallback }
        if data.isEmpty { return nil }
        return (try? JSONDecoder().decode(Shortcut.self, from: data)) ?? fallback
    }

    /// D-92, D-116: the standard shortcut on a new installation, saved once; none on an older one that never set it. A shortcut
    /// turned off is stored as empty data and stays off.
    private static func newInstallShortcut(_ defaults: UserDefaults, _ key: String, standard: Shortcut,
                                           isFirstLaunch: Bool) -> Shortcut? {
        let resolved = SettingDefault.resolve(stored: defaults.data(forKey: key).map { decodeShortcut($0) },
                                              isFirstLaunch: isFirstLaunch, legacy: { nil }, current: standard)
        if resolved.save { defaults.set(resolved.value.flatMap { try? JSONEncoder().encode($0) } ?? Data(), forKey: key) }
        return resolved.value
    }

    /// A stored shortcut; empty data, or data that can't be read, is no shortcut.
    private static func decodeShortcut(_ data: Data) -> Shortcut? {
        data.isEmpty ? nil : try? JSONDecoder().decode(Shortcut.self, from: data)
    }

    private func store(_ shortcut: Shortcut?, forKey key: String) {
        let data = shortcut.flatMap { try? JSONEncoder().encode($0) } ?? Data()
        defaults.set(data, forKey: key)
    }
}

// MARK: Sync between Macs (#121, D-80)

extension AppSettings {
    /// The lists synced entry by entry: rewriting rules by app and by website.
    enum SyncedList: String, CaseIterable {
        case appRules
        case websiteRules
    }

    /// Every setting that syncs, by its key in the sync file. Shortcuts, the microphone, the folders and the sync
    /// switch itself stay on each Mac (the owner's "build everything", triage option A), and so does how long dictations
    /// are kept: a shorter time from another Mac would delete this Mac's history without a question (#280, D-142).
    static let syncedKeys = [
        "spokenLanguages", "removeDisfluencies", "smartSpacing", "capitalizeSentenceStart", "livePreview",
        "playSounds", "muteWhileDictating", "restoreClipboard", "typingWordsPerMinute", "useScreenWords",
        "learnFromCorrections", "rewriteByApp", "noteStyle", "appLanguage", "translationTarget",
        "readAloudVoices", "readAloudRate", "offerMeetings", "stopMeetingsAtCallEnd",
    ]

    private static func json<T: Encodable>(_ value: T) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return (try? encoder.encode(value)).flatMap { String(data: $0, encoding: .utf8) } ?? "null"
    }

    private static func value<T: Decodable>(_ json: String, as type: T.Type) -> T? {
        try? JSONDecoder().decode(T.self, from: Data(json.utf8))
    }

    /// The synced settings as JSON text.
    func syncedValues() -> [String: String] {
        [
            "spokenLanguages": Self.json(spokenLanguages),
            "removeDisfluencies": Self.json(removeDisfluencies),
            "smartSpacing": Self.json(smartSpacing),
            "capitalizeSentenceStart": Self.json(capitalizeSentenceStart),
            "livePreview": Self.json(livePreview),
            "playSounds": Self.json(playSounds),
            "muteWhileDictating": Self.json(muteWhileDictating),
            "restoreClipboard": Self.json(restoreClipboard),
            "typingWordsPerMinute": Self.json(typingWordsPerMinute),
            "useScreenWords": Self.json(useScreenWords),
            "learnFromCorrections": Self.json(learnFromCorrections),
            "rewriteByApp": Self.json(rewriteByApp),
            "noteStyle": Self.json(noteStyle?.rawValue),
            "appLanguage": Self.json(appLanguage),
            "translationTarget": Self.json(translationTarget),
            "readAloudVoices": Self.json(readAloudVoices),
            "readAloudRate": Self.json(readAloudRate),
            "offerMeetings": Self.json(offerMeetings),
            "stopMeetingsAtCallEnd": Self.json(stopMeetingsAtCallEnd),
        ]
    }

    /// Takes one synced setting from another Mac. False, and nothing changed, when this version can't use the
    /// value (a setting or a choice from a newer Murmeli): it stays in the folder for the Macs that can.
    @discardableResult
    func applySynced(_ key: String, _ json: String) -> Bool {
        func bool(_ set: (Bool) -> Void) -> Bool {
            guard let value = Self.value(json, as: Bool.self) else { return false }
            set(value)
            return true
        }
        switch key {
        case "spokenLanguages":
            guard let value = Self.value(json, as: [String].self), !value.isEmpty else { return false }
            if spokenLanguages != value { spokenLanguages = value }
        case "removeDisfluencies": return bool { if removeDisfluencies != $0 { removeDisfluencies = $0 } }
        case "smartSpacing": return bool { if smartSpacing != $0 { smartSpacing = $0 } }
        case "capitalizeSentenceStart": return bool { if capitalizeSentenceStart != $0 { capitalizeSentenceStart = $0 } }
        case "livePreview": return bool { if livePreview != $0 { livePreview = $0 } }
        case "playSounds": return bool { if playSounds != $0 { playSounds = $0 } }
        case "muteWhileDictating": return bool { if muteWhileDictating != $0 { muteWhileDictating = $0 } }
        case "restoreClipboard": return bool { if restoreClipboard != $0 { restoreClipboard = $0 } }
        case "useScreenWords": return bool { if useScreenWords != $0 { useScreenWords = $0 } }
        case "learnFromCorrections": return bool { if learnFromCorrections != $0 { learnFromCorrections = $0 } }
        case "offerMeetings": return bool { if offerMeetings != $0 { offerMeetings = $0 } }
        case "stopMeetingsAtCallEnd": return bool { if stopMeetingsAtCallEnd != $0 { stopMeetingsAtCallEnd = $0 } }
        // Rewriting turned on here starts no download: the Rewriting pane offers Download… (AC9).
        case "rewriteByApp": return bool { if rewriteByApp != $0 { rewriteByApp = $0 } }
        case "typingWordsPerMinute":
            guard let value = Self.value(json, as: Int.self), value > 0 else { return false }
            if typingWordsPerMinute != value { typingWordsPerMinute = value }
        case "noteStyle":
            guard let raw = Self.value(json, as: String?.self) else { return false }
            guard let raw else { if noteStyle != nil { noteStyle = nil }; return true }
            guard let style = RewriteStyle(rawValue: raw) else { return false }
            if noteStyle != style { noteStyle = style }
        case "appLanguage":
            // Applies at the next start, as when it is changed here.
            guard let raw = Self.value(json, as: String?.self) else { return false }
            if let raw, !Self.languages.contains(where: { $0.code == raw }) { return false }
            if appLanguage != raw { appLanguage = raw }
        case "translationTarget":
            guard let value = Self.value(json, as: String.self), TranslateFlow.targets.contains(value) else { return false }
            if translationTarget != value { translationTarget = value }
        case "readAloudVoices":
            // A voice not installed here reads with the most natural installed one, so the choice is kept as it came.
            guard let value = Self.value(json, as: [String: String].self) else { return false }
            if readAloudVoices != value { readAloudVoices = value }
        case "readAloudRate":
            guard let value = Self.value(json, as: Double.self), value.isFinite else { return false }
            let clamped = ReadAloud.clampedRate(value)
            if readAloudRate != clamped { readAloudRate = clamped }
        default:
            return false
        }
        return true
    }

    /// A list's entries as JSON text by their ID.
    func syncedEntries(_ list: SyncedList) -> [String: String] {
        switch list {
        case .appRules: Dictionary(appTemplates.map { ($0.id, Self.json($0)) }, uniquingKeysWith: { a, _ in a })
        case .websiteRules: Dictionary(websiteTemplates.map { ($0.id, Self.json($0)) }, uniquingKeysWith: { a, _ in a })
        }
    }

    /// Sets a list to the entries synced from the folder that this version can use, in a stable order; entries it
    /// can't use are left out here and kept in the folder.
    func applySyncedEntries(_ list: SyncedList, _ entries: [String: String]) {
        let ordered = entries.sorted { $0.key < $1.key }.map(\.value)
        switch list {
        case .appRules:
            let local = appTemplates
            var next = local.filter { entries[$0.id] != nil }.compactMap { old in
                entries[old.id].flatMap { Self.value($0, as: AppTemplate.self) } ?? old
            }
            for template in ordered.compactMap({ Self.value($0, as: AppTemplate.self) }) where !next.contains(where: { $0.id == template.id }) {
                next.append(template)
            }
            if next != local { appTemplates = next }
        case .websiteRules:
            let local = websiteTemplates
            var next = local.filter { entries[$0.id] != nil }.compactMap { old in
                entries[old.id].flatMap { Self.value($0, as: WebsiteTemplate.self) } ?? old
            }
            for template in ordered.compactMap({ Self.value($0, as: WebsiteTemplate.self) }) where !next.contains(where: { $0.id == template.id }) {
                next.append(template)
            }
            if next != local { websiteTemplates = next }
        }
    }
}

