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

    var body: some View {
        let addable = SpeechLanguages.addable(chosen: settings.spokenLanguages, name: Self.name(of:))
        SettingsPane {
            Section {
                if settings.spokenLanguages.isEmpty {
                    Text("All languages")
                        .foregroundStyle(.secondary)
                }
                // One row per language; German keeps its row when you switch its spelling.
                ForEach(settings.spokenLanguages.map(SpeechLanguages.baseCode), id: \.self) { base in
                    let code = settings.spokenLanguages.first { SpeechLanguages.baseCode($0) == base } ?? base
                    LabeledContent {
                        HStack(spacing: DesignScale.m) {
                            if base == "de" {
                                Picker("Spelling", selection: spelling(of: code)) {
                                    Text("Standard").tag("de")
                                    Text("Swiss").tag(SpeechLanguages.swissGerman)
                                }
                                .labelsHidden()
                                .fixedSize()
                                .help("Spelling")
                            }
                            removeButton(code)
                        }
                    } label: {
                        if base == "de" {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(verbatim: Self.name(of: "de"))
                                if code == SpeechLanguages.swissGerman {
                                    Text("Swiss spelling: ss instead of ß, 30'000")
                                        .font(.callout).foregroundStyle(.secondary)
                                } else {
                                    Text("Standard spelling: ß, 30.000")
                                        .font(.callout).foregroundStyle(.secondary)
                                }
                            }
                        } else {
                            Text(verbatim: Self.name(of: code))
                        }
                    }
                }
                HStack {
                    Menu("Add language") {
                        ForEach(addable, id: \.code) { language in
                            Button(language.name) { add(language.code) }
                        }
                    }
                    .fixedSize()
                    .disabled(addable.isEmpty)
                    Spacer()
                }
                .settingsItem(.addLanguage)
                if let mostUsed {
                    LabeledContent("Used most") {
                        Text(verbatim: mostUsed).foregroundStyle(.secondary)
                    }
                }
            } header: {
                HStack(spacing: DesignScale.s) {
                    Text("Languages you speak")
                    HelpButton(topic: .languages)
                }
                .settingsItem(.spokenLanguages)
            } footer: {
                Text("Murmeli writes only in the alphabet of these languages (no Cyrillic letters when you speak German, for example). For the clean-up, a single word counts as the language you use most. The speech model can't hear the difference between dialect and Standard German, so you pick one German spelling for both.")
                    .settingsFootnote()
            }

            // What the translate shortcut writes in, and the languages macOS still has to download (#65, D-52; under Languages since #201, D-103).
            Section {
                if AppleTranslator.isAvailable {
                    Picker("Translate into", selection: $settings.translationTarget) {
                        ForEach(TranslateFlow.targets, id: \.self) { language in
                            Text(verbatim: TranslationPair.name(language)).tag(language)
                        }
                    }
                    .uiProbe("translation.target")
                    .settingsItem(.translateInto)
                    if #available(macOS 26, *), !missingLanguages.isEmpty {
                        TranslationDownload(pairs: missingLanguages) { refreshMissingLanguages() }
                    }
                } else {
                    Label("Translating needs macOS 26 or later.", systemImage: "character.bubble")
                        .foregroundStyle(.secondary)
                        .uiProbe("translation.unavailable")
                }
            } header: {
                Text("Translation")
            } footer: {
                Text("Dictations with the translate shortcut are translated on this Mac, with languages macOS downloads once, and checked: a translation that changes a number, a name, a time, a warning or a condition is pasted as you said it. Nothing is sent anywhere.")
                    .settingsFootnote()
            }
            .task(id: [settings.translationTarget] + settings.spokenLanguages) { refreshMissingLanguages() }

            readAloudSection

            Section {
                LabeledContent("Model") {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(TranscriptionEngine.modelName)
                        Text(TranscriptionEngine.modelSummary).font(.callout).foregroundStyle(.secondary)
                    }
                }
                .settingsItem(.speechModel)
                LabeledContent("Status") { ModelStatusView(engine: engine) }
                HStack {
                    Button("Show model files") {
                        // The folder may be gone since the pane appeared (#83): then the button turns off.
                        engine.refreshModelOnDisk()
                        guard engine.modelOnDisk else { return }
                        NSWorkspace.shared.activateFileViewerSelecting([TranscriptionEngine.modelDirectory])
                    }
                    // Not the static check: it walks the model's files on disk, on every evaluation (#59).
                    .disabled(!engine.modelOnDisk)
                    Spacer()
                }
            } header: {
                Text("Speech model")
            } footer: {
                Text("Runs on the Neural Engine. Downloaded once (about 600 MB), then works offline. It recognizes the language you speak by itself.")
                    .settingsFootnote()
            }
        }
        .animation(.snappy, value: settings.spokenLanguages)
        .onAppear { engine.refreshModelOnDisk() }
    }

    // MARK: - Languages

    /// German starts with Swiss spelling on a Mac set to Switzerland.
    private func add(_ code: String) {
        let added = code == "de"
            ? SpeechLanguages.defaults(preferredLanguages: ["de"], regionCode: Locale.current.region?.identifier).first ?? code
            : code
        withAnimation(.snappy) { settings.spokenLanguages.append(added) }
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

    private func removeButton(_ code: String) -> some View {
        Button {
            withAnimation(.snappy) { settings.spokenLanguages.removeAll { $0 == code } }
        } label: {
            Image(systemName: "minus.circle.fill")
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(.red)
                .imageScale(.large)
        }
        .buttonStyle(.borderless)
        .help("Remove")
        .accessibilityLabel(Text("Remove \(Self.name(of: code))"))
    }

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
                HStack(alignment: .firstTextBaseline) {
                    Text("More natural voices can be downloaded for free.")
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Get voices…") { Self.openVoiceSettings() }
                }
                .uiProbe("readAloud.getVoices")
            }
            LabeledContent("Speed") {
                // Steps of 0.05, so today's speed (the middle) can be found again.
                Slider(value: $settings.readAloudRate, in: ReadAloud.rateRange, step: 0.05) {
                    Text("Speed")
                } minimumValueLabel: {
                    Text("Slower").fixedSize()
                } maximumValueLabel: {
                    Text("Faster").fixedSize()
                }
                .labelsHidden()
                .frame(width: SettingsPaneWidth.control)
            }
            .settingsItem(.readAloudSpeed)
        } header: {
            Text("Read aloud")
        } footer: {
            Text("The read-aloud shortcut is set in Settings → Dictation. Voices are added and removed in System Settings → Accessibility; Murmeli uses the most natural one installed unless you pick one.")
                .settingsFootnote()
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
                Picker(Self.name(of: base), selection: Binding(
                    get: { chosen?.identifier ?? "" },
                    set: { id in
                        preview.stop()
                        settings.readAloudVoices[base] = id.isEmpty ? nil : id
                        // Picking a voice plays its sample, as System Settings does, so each one can be heard
                        // before you keep it.
                        let picked = id.isEmpty ? automatic : offered.first { $0.identifier == id }
                        if let picked { preview.toggle(picked, rate: settings.readAloudRate) }
                    })) {
                    // Names the voice Automatic reads with, so the choice is clear.
                    Text(verbatim: automatic.map { String(localized: "Automatic (\($0.name))") } ?? String(localized: "Automatic"))
                        .tag("")
                    Divider()
                    ForEach(offered) { voice in
                        Text(verbatim: Self.label(of: voice)).tag(voice.identifier)
                    }
                }
                .labelsHidden()
                .frame(width: SettingsPaneWidth.control - 28)
                if let shown {
                    Button {
                        preview.toggle(shown, rate: settings.readAloudRate)
                    } label: {
                        Image(systemName: preview.playing == shown.identifier ? "stop.circle" : "play.circle")
                            .imageScale(.large)
                    }
                    .buttonStyle(.borderless)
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
