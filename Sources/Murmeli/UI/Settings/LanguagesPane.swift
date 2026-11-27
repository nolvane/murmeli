import AppKit
import MurmeliKit
import SwiftUI

/// The languages you speak, and the speech model.
struct LanguagesPane: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var engine: TranscriptionEngine
    @ObservedObject var languageUsage: LanguageUsageStore

    var body: some View {
        SettingsPane {
            Section {
                if settings.spokenLanguages.isEmpty {
                    Text("All languages")
                        .foregroundStyle(.secondary)
                }
                ForEach(settings.spokenLanguages, id: \.self) { code in
                    LabeledContent {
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
                    } label: {
                        if code == SpeechLanguages.swissGerman {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(verbatim: Self.name(of: code))
                                Text("Swiss spelling: ss instead of ß, 30'000")
                                    .font(.callout).foregroundStyle(.secondary)
                            }
                        } else {
                            Text(verbatim: Self.name(of: code))
                        }
                    }
                }
                HStack {
                    Menu("Add language") {
                        ForEach(addable, id: \.self) { code in
                            Button(Self.name(of: code)) { add(code) }
                        }
                    }
                    .fixedSize()
                    .disabled(addable.isEmpty)
                    Spacer()
                }
                if let mostUsed {
                    LabeledContent("Used most") {
                        Text(verbatim: mostUsed).foregroundStyle(.secondary)
                    }
                }
            } header: {
                Text("Languages you speak")
            } footer: {
                Text("Murmeli writes only in the alphabet of these languages (no Cyrillic letters when you speak German, for example). For the clean-up, a single word counts as the language you use most. The speech model can't hear the difference between dialect and Standard German, so Swiss spelling follows the language you choose here.")
                    .settingsFootnote()
            }

            Section {
                LabeledContent("Model") {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(TranscriptionEngine.modelName)
                        Text(TranscriptionEngine.modelSummary).font(.callout).foregroundStyle(.secondary)
                    }
                }
                LabeledContent("Status") { modelStatus }
                HStack {
                    Button("Show model files") {
                        NSWorkspace.shared.activateFileViewerSelecting([TranscriptionEngine.modelDirectory])
                    }
                    .disabled(!TranscriptionEngine.isModelDownloaded)
                    Spacer()
                }
            } header: {
                Text("Speech model")
            } footer: {
                Text("Runs on the Neural Engine. Downloaded once (about 600 MB), then works offline. It recognises the language you speak by itself.")
                    .settingsFootnote()
            }
        }
        .animation(.snappy, value: settings.spokenLanguages)
    }

    // MARK: - Languages

    private var addable: [String] {
        let chosen = Set(settings.spokenLanguages.map(SpeechLanguages.baseCode))
        return SpeechLanguages.all
            .filter { !chosen.contains(SpeechLanguages.baseCode($0)) }
            .sorted { Self.name(of: $0).localizedStandardCompare(Self.name(of: $1)) == .orderedAscending }
    }

    private func add(_ code: String) {
        withAnimation(.snappy) { settings.spokenLanguages.append(code) }
    }

    /// "Deutsch · 78 %" once there are enough dictations to say.
    private var mostUsed: String? {
        let usage = languageUsage.usage
        guard usage.total >= 5, settings.spokenLanguages.count > 1,
              let code = usage.mostUsed(among: settings.spokenLanguages),
              let share = usage.shares(among: settings.spokenLanguages)[code]
        else { return nil }
        let chosen = settings.spokenLanguages.first { SpeechLanguages.baseCode($0) == code } ?? code
        return "\(Self.name(of: chosen)) · \(share.formatted(.percent.precision(.fractionLength(0))))"
    }

    /// The language's name in the interface language, such as "Deutsch (Schweiz)".
    static func name(of code: String) -> String {
        let locale = Locale(identifier: Bundle.main.preferredLocalizations.first ?? "en")
        let name = locale.localizedString(forIdentifier: code) ?? code
        return name.prefix(1).capitalized(with: locale) + name.dropFirst()
    }

    // MARK: - Model

    @ViewBuilder
    private var modelStatus: some View {
        switch engine.state {
        case .idle, .loading:
            HStack(spacing: 6) { ProgressView().controlSize(.small); Text("Loading") }
        case .downloading(let fraction):
            HStack(spacing: 8) {
                ProgressView(value: fraction).frame(width: 120)
                Text(verbatim: fraction.formatted(.percent.precision(.fractionLength(0)))).monospacedDigit()
            }
        case .compiling:
            HStack(spacing: 6) { ProgressView().controlSize(.small); Text("Optimising for this Mac") }
        case .ready:
            Label("Ready", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
        case .failed(let message):
            VStack(alignment: .trailing, spacing: 4) {
                Text(message).font(.callout).foregroundStyle(.red).multilineTextAlignment(.trailing)
                Button("Retry") { Task { await engine.prepare() } }
            }
        }
    }
}
