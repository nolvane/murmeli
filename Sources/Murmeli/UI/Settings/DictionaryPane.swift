import SwiftUI

/// Your words, names and replacement rules.
struct DictionaryPane: View {
    @ObservedObject var engine: TranscriptionEngine
    @ObservedObject var dictionaryStore: DictionaryStore

    var body: some View {
        SettingsPane {
            Section {
                LabeledContent("Words and names", value: "\(dictionaryStore.dictionary.terms.count)")
                LabeledContent("Replacements", value: "\(dictionaryStore.dictionary.replacements.count)")
                LabeledContent("Word boost") { Text(vocabularyStatus).foregroundStyle(.secondary) }
                HStack {
                    Button("Open dictionary") { dictionaryStore.open() }
                    Button("Show in Finder") { dictionaryStore.revealInFinder() }
                    Spacer()
                }
            } header: {
                Text("Dictionary")
            } footer: {
                Text("A text file with one entry per line. A plain word (Kubernetes) is listened for and spelled exactly that way. A rule like \u{201C}chat gpt -> ChatGPT\u{201D} replaces text. Changes apply as soon as you save.")
                    .settingsFootnote()
            }
        }
    }

    private var vocabularyStatus: String {
        switch engine.vocabularyState {
        case .off: return String(localized: "Add words to turn it on")
        case .loading: return String(localized: "Preparing…")
        case .active(let count): return String(localized: "On for \(count) words")
        case .failed: return String(localized: "Unavailable, replacements still work")
        }
    }
}
