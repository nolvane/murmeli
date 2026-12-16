import AppKit
import AVFoundation
import MurmeliKit
import SwiftUI

/// The languages you speak, what translation writes in (#201, D-103), and the speech model.
struct LanguagesPane: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var engine: TranscriptionEngine
    @ObservedObject var languageUsage: LanguageUsageStore
    /// Language pairs into the translation target that macOS hasn't downloaded yet (#65, D-52).
    @State private var missingLanguages: [TranslationPair] = []
    /// The installed voices, read off the main thread when the page appears (#202, D-31).
    @State private var voices: [ReadAloud.Voice] = []
    @ObservedObject private var preview = VoicePreview.shared
    /// The language just added, whose row comes into view.
    @State private var added: String?

    @Environment(\.undoMessages) private var undo

    var body: some View {
        let addable = SpeechLanguages.addable(chosen: settings.spokenLanguages, name: Self.name(of:))
        SettingsPane {
            Section {
                ListTable(title: "Language", valueTitle: spokenBases.contains("de") ? "Spelling" : nil,
                          isEmpty: settings.spokenLanguages.isEmpty,
                          emptyText: "All languages. Add yours, and Murmeli writes only in their alphabet.") {
                    // One row per language; German keeps its row when you switch its spelling.
                    ForEach(spokenBases, id: \.self) { base in
                        let code = settings.spokenLanguages.first { SpeechLanguages.baseCode($0) == base } ?? base
                        ListRow(name: base == "de" ? Self.name(of: "de") : Self.name(of: code),
                                // The last one stays: an empty list means every language, which Add language offers.
                                canRemove: settings.spokenLanguages.count > 1, reveals: added == base,
                                remove: { remove(code) }) {
                            if base == "de" {
                                LookPopUp(String(localized: "Spelling"), selection: spelling(of: code), choices: [
                                    // Named by country (#235): Austria writes ß like Germany.
                                    .init(String(localized: "Germany, Austria: ß, 30.000"), "de"),
                                    .init(String(localized: "Switzerland: ss, 30'000"), SpeechLanguages.swissGerman),
                                ])
                                // As wide as its longest choice; the language's name gives way first (#235).
                                .fixedSize()
                            }
                        }
                    }
                }
                .uiProbe("languages.list")
                if let mostUsed {
                    LabeledContent("Used most") {
                        Text(verbatim: mostUsed).foregroundStyle(.look(.textSecondary))
                    }
                }
            } header: {
                ListHeading("Languages you speak", .languages) {
                    Menu("Add language") {
                        ForEach(addable, id: \.code) { language in
                            Button(language.name) { add(language.code) }
                        }
                        if !settings.spokenLanguages.isEmpty {
                            if !addable.isEmpty { Divider() }
                            Button("All languages", action: useAllLanguages)
                        }
                    }
                    .lookMenu()
                    .settingsItem(.addLanguage)
                }
                .settingsItem(.spokenLanguages)
            }

            // What the translate shortcut writes in, and the languages macOS still has to download (#65, D-52; under Languages since #201, D-103).
            Section {
                if AppleTranslator.isAvailable {
                    LabeledContent {
                        LookPopUp(String(localized: "Translate into"), selection: $settings.translationTarget,
                                  choices: TranslateFlow.targets.map { .init(TranslationPair.name($0), $0) })
                    } label: {
                        DetailLabel(title: "Translate into", detail: "On this Mac. Its shortcut is under Dictation.")
                    }
                    .uiProbe("translation.target")
                    .settingsItem(.translateInto)
                    if #available(macOS 26, *), !missingLanguages.isEmpty {
                        TranslationDownload(pairs: missingLanguages) { refreshMissingLanguages() }
                    }
                } else {
                    Label("Translating needs macOS 26 or later.", systemImage: "character.bubble")
                        .foregroundStyle(.look(.textSecondary))
                        .uiProbe("translation.unavailable")
                }
            } header: {
                HeadingWithHelp("Translation", .translation)
            }
            .task(id: [settings.translationTarget] + settings.spokenLanguages) { refreshMissingLanguages() }

            readAloudSection

            Section {
                LabeledContent {
                    HStack(spacing: DesignScale.s) {
                        ModelStatusView(engine: engine)
                        Menu {
                            Button("Show in Finder") {
                                // The folder may be gone since the pane appeared (#83): then the item turns off.
                                engine.refreshModelOnDisk()
                                guard engine.modelOnDisk else { return }
                                NSWorkspace.shared.activateFileViewerSelecting([TranscriptionEngine.modelDirectory])
                            }
                            // Not the static check: it walks the model's files on disk, on every evaluation (#59).
                            .disabled(!engine.modelOnDisk)
                        } label: {
                            Image(systemName: "ellipsis")
                        }
                        .lookMenu(.symbol)
                        .accessibilityLabel(Text("More for the speech model"))
                    }
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: TranscriptionEngine.modelName)
                        HelpLine("Recognizes 25 European languages by itself, offline.")
                    }
                }
                .settingsItem(.speechModel)
            } header: {
                HeadingWithHelp("Speech model", .speechModel)
            }
        }
        .animation(.snappy, value: settings.spokenLanguages)
        .onAppear { engine.refreshModelOnDisk() }
    }

    // MARK: - Languages

    /// Removes one language, with Undo (#216, D-114): it comes back with its spelling, to its place.
    private func remove(_ code: String) {
        var list = settings.spokenLanguages
        guard list.count > 1, let removal = ListRemoval(from: &list, where: { $0 == code }) else { return }
        withAnimation(.snappy) { settings.spokenLanguages = list }
        let name = Self.name(of: SpeechLanguages.baseCode(code) == "de" ? "de" : code)
        undo?.deleted(String(localized: "“\(name)” removed"), undo: {
            var now = settings.spokenLanguages
            let base = SpeechLanguages.baseCode(code)
            // After "All languages" the language alone would be a new choice, not the old one.
            guard !now.isEmpty, removal.restore(into: &now, unless: { SpeechLanguages.baseCode($0) == base }) else { return false }
            withAnimation(.snappy) { settings.spokenLanguages = now }
            return true
        }, redo: { remove(code) })
    }

    /// "All languages" empties the list, so the languages chosen before can come back too.
    private func useAllLanguages() {
        let before = settings.spokenLanguages
        withAnimation(.snappy) { settings.spokenLanguages = [] }
        undo?.deleted(String(localized: "All languages are on"), undo: {
            guard settings.spokenLanguages.isEmpty else { return false }
            withAnimation(.snappy) { settings.spokenLanguages = before }
            return true
        }, redo: { useAllLanguages() })
    }

    /// German starts with Swiss spelling on a Mac set to Switzerland.
    private func add(_ code: String) {
        let new = code == "de"
            ? SpeechLanguages.defaults(preferredLanguages: ["de"], regionCode: Locale.current.region?.identifier).first ?? code
            : code
        withAnimation(.snappy) { settings.spokenLanguages.append(new) }
        added = SpeechLanguages.baseCode(new)
    }

    /// Switches German between standard and Swiss spelling in place.
    private func spelling(of code: String) -> Binding<String> {
        Binding(
            get: { code },
            set: { newCode in
                guard let index = settings.spokenLanguages.firstIndex(of: code) else { return }
                settings.spokenLanguages[index] = newCode
            })
    }

    private var spokenBases: [String] { settings.spokenLanguages.map(SpeechLanguages.baseCode) }

    /// "Deutsch · 78 %" once there are enough dictations to say.
    private var mostUsed: String? {
        let usage = languageUsage.usage
        guard usage.total >= 5, settings.spokenLanguages.count > 1,
              let code = usage.mostUsed(among: settings.spokenLanguages),
              let share = usage.shares(among: settings.spokenLanguages)[code]
        else { return nil }
        // The spelling is a setting of its own, so German is named without it.
        return "\(Self.name(of: SpeechLanguages.baseCode(code))) · \(share.formatted(.percent.precision(.fractionLength(0))))"
    }

    /// The interface language does not change while the app runs.
    private static let interfaceLocale = Locale(identifier: Bundle.main.preferredLocalizations.first ?? "en")

    // MARK: - Read aloud (#202, D-104)

    /// The languages whose voices are offered: the ones you speak, or the Mac's own with "All languages".
    private var readAloudLanguages: [String] {
        let codes = settings.spokenLanguages.isEmpty ? Locale.preferredLanguages : settings.spokenLanguages
        var seen = Set<String>()
        return codes.map(SpeechLanguages.baseCode).map { ReadAloud.Voice.base(of: $0) }
            .filter { seen.insert($0).inserted && !ReadAloud.voices(for: $0, in: voices).isEmpty }
    }

    private var readAloudSection: some View {
        Section {
            ForEach(Array(readAloudLanguages.enumerated()), id: \.element) { index, base in
                if index == 0 {
                    voiceRow(base).settingsItem(.readAloudVoice)
                } else {
                    voiceRow(base)
                }
            }
            if readAloudLanguages.contains(where: { ReadAloud.onlyPlainVoices(for: $0, in: voices) }) {
                LabeledContent {
                    Button("Get voices…") { Self.openVoiceSettings() }
                } label: {
                    DetailLabel(title: "More natural voices", detail: "Free, from System Settings.")
                }
                .uiProbe("readAloud.getVoices")
            }
            LabeledContent("Speed") {
                // Steps of 0.05, so today's speed (the middle) can be found again; the design system's slider (#231).
                HStack(spacing: DesignScale.s) {
                    Text("Slower").fixedSize().accessibilityHidden(true)
                    LookSlider("Speed", value: $settings.readAloudRate, in: ReadAloud.rateRange, step: 0.05)
                        .uiProbe("readAloud.speed")
                    Text("Faster").fixedSize().accessibilityHidden(true)
                }
                .font(.look(.body))
                .foregroundStyle(.look(.textSecondary))
                .frame(width: SettingsRowWidth.control)
            }
            .settingsItem(.readAloudSpeed)
        } header: {
            HeadingWithHelp("Read aloud", .readAloud)
        }
        .task { await loadVoices() }
        // A voice downloaded or removed in System Settings shows without reopening the page.
        .onReceive(NotificationCenter.default.publisher(for: AVSpeechSynthesizer.availableVoicesDidChangeNotification)) { _ in
            Task { await loadVoices() }
        }
        .onDisappear { preview.stop() }
        .uiProbe("readAloud.section")
    }

    private func voiceRow(_ base: String) -> some View {
        let offered = ReadAloud.voices(for: base, in: voices)
        let chosen = settings.readAloudVoices[base].flatMap { id in offered.first { $0.identifier == id } }
        let automatic = ReadAloud.voice(for: base, chosen: [:], voices: voices,
                                        preferredRegions: Locale.current.region.map { [$0.identifier] } ?? [])
        let shown = chosen ?? automatic
        return LabeledContent {
            HStack(spacing: DesignScale.s) {
                LookPopUp(Self.name(of: base), selection: Binding(
                    get: { chosen?.identifier ?? "" },
                    set: { id in
                        preview.stop()
                        settings.readAloudVoices[base] = id.isEmpty ? nil : id
                        // Picking a voice plays its sample, as System Settings does, so each one can be heard
                        // before you keep it.
                        let picked = id.isEmpty ? automatic : offered.first { $0.identifier == id }
                        if let picked { preview.toggle(picked, rate: settings.readAloudRate) }
                    }), groups: [
                        // Names the voice Automatic reads with, so the choice is clear.
                        [.init(automatic.map { String(localized: "Automatic (\($0.name))") } ?? String(localized: "Automatic"), "")],
                        offered.map { .init(Self.label(of: $0), $0.identifier) },
                    ], width: SettingsRowWidth.control - DesignScale.controlHeight - DesignScale.s)
                if let shown {
                    Button {
                        preview.toggle(shown, rate: settings.readAloudRate)
                    } label: {
                        Image(systemName: preview.playing == shown.identifier ? "stop.circle" : "play.circle")
                    }
                    .buttonStyle(.look(.symbol))
                    .help(preview.playing == shown.identifier ? "Stop" : "Listen")
                    .accessibilityLabel(Text(preview.playing == shown.identifier ? "Stop" : "Listen"))
                }
            }
        } label: {
            Text(verbatim: Self.name(of: base))
        }
        .uiProbe("readAloud.voice", item: base)
    }

    private func loadVoices() async {
        voices = await Task.detached { SelectionSpeaker.installedVoices() }.value
    }

    /// "Anna (Deutschland) · Premium": the name, the region in the app's language, and the better qualities marked.
    static func label(of voice: ReadAloud.Voice) -> String {
        let appLocale = Locale(identifier: Bundle.main.preferredLocalizations.first ?? "en")
        let region = voice.language.split(separator: "-").last.flatMap { code in
            appLocale.localizedString(forRegionCode: String(code))
        }
        let quality: String? = switch voice.quality {
        case 3: String(localized: "Premium")
        case 2: String(localized: "Enhanced")
        default: nil
        }
        return [region.map { "\(voice.name) (\($0))" } ?? voice.name, quality].compactMap { $0 }.joined(separator: " · ")
    }

    /// System Settings → Accessibility → Spoken Content (Read & Speak on newer macOS), where voices are downloaded.
    static func openVoiceSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.universalaccess?SpokenContent") {
            NSWorkspace.shared.open(url)
        }
    }

    /// Your languages that can be translated, or all of them when Murmeli detects any language (none set).
    private var translationSources: [String] {
        guard !settings.spokenLanguages.isEmpty else { return TranslateFlow.sources }
        let spoken = Set(settings.spokenLanguages.map(SpeechLanguages.baseCode))
        return TranslateFlow.sources.filter(spoken.contains)
    }

    private func refreshMissingLanguages() {
        let target = settings.translationTarget, sources = translationSources
        Task {
            missingLanguages = await AppleTranslator.missing(sources: sources, target: target)
                .map { TranslationPair(source: $0, target: target) }
        }
    }

    /// The language's name in the interface language, such as "Deutsch (Schweiz)".
    static func name(of code: String) -> String {
        let locale = interfaceLocale
        let name = locale.localizedString(forIdentifier: code) ?? code
        return name.prefix(1).capitalized(with: locale) + name.dropFirst()
    }
}
