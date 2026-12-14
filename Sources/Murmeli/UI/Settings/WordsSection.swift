import MurmeliKit
import SwiftUI

/// Settings → Dictation → Words (#169, D-86): the word boost's state and the two switches that add words to it.
/// They are set once, so they stayed in Settings when the dictionary's lists moved to the main window.
struct WordsSection: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var engine: TranscriptionEngine
    @ObservedObject var dictionaryStore: DictionaryStore

    var body: some View {
        Section {
            LabeledContent("Word boost") { Text(vocabularyStatus).foregroundStyle(.look(.textSecondary)) }
                .settingsItem(.wordBoost)
            Toggle(isOn: $settings.useScreenWords) {
                DetailLabel(title: "Use words on screen",
                            detail: "Names in the windows on your screen. Never passwords, nothing saved.",
                            beta: true, help: .wordsOnScreen)
            }
            .settingsItem(.screenWords)
            Toggle(isOn: $settings.learnFromCorrections) {
                DetailLabel(title: "Add words from my corrections",
                            detail: "Words you correct twice right after dictating. Only the word pair is kept, for 30 days.",
                            help: .corrections)
            }
            .uiProbe("dictionary.corrections")
            .settingsItem(.correctionWords)
        } header: {
            Text("Words")
        }
    }

    private var vocabularyStatus: String {
        switch engine.vocabularyState {
        case .off:
            guard settings.useScreenWords else { return String(localized: "Add words to turn it on") }
            return engine.keywordModelReady ? String(localized: "On for words on screen") : String(localized: "Preparing…")
        case .loading: return String(localized: "Preparing…")
        case .active(let count):
            // The list shows only your own words, so say when pack words are in the count (D-68).
            return dictionaryStore.dictionary.packWords.isEmpty
                ? String(localized: "On for \(count) words")
                : String(localized: "On for \(count) words, packs included")
        case .failed: return String(localized: "Unavailable, replacements still work")
        }
    }
}
