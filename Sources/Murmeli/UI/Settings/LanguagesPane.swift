import AppKit
import MurmeliKit
import SwiftUI

/// The languages you speak, what translation writes in (#201, D-103), and the speech model.
struct LanguagesPane: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var engine: TranscriptionEngine
    @ObservedObject var languageUsage: LanguageUsageStore
    /// Language pairs into the translation target that macOS hasn't downloaded yet (#65, D-52).
    @State private var missingLanguages: [TranslationPair] = []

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
