import MurmeliKit
import SwiftUI
import Translation

/// A language pair to translate (#65, D-52).
struct TranslationPair: Hashable {
    let source: String
    let target: String

    /// The language's name in the app's language: "English", "Englisch".
    static func name(_ code: String) -> String {
        let name = Locale.current.localizedString(forLanguageCode: code) ?? code
        return name.prefix(1).uppercased() + name.dropFirst()
    }
}

/// Asks macOS to download the language pairs translation needs, one system confirmation each (#65, D-52), so no one
/// has to find them in System Settings.
@available(macOS 26, *)
struct TranslationDownload: View {
    let pairs: [TranslationPair]
    let done: () -> Void
    @State private var configuration: TranslationSession.Configuration?
    @State private var queue: [TranslationPair] = []

    var body: some View {
        LabeledContent {
            Button("Download…") {
                queue = pairs
                next()
            }
            .disabled(configuration != nil)
            .uiProbe("rewriting.translationDownload")
        } label: {
            DetailLabel(title: "Languages to download",
                        detail: LocalizedStringKey(pairs.map { "\(TranslationPair.name($0.source)) → \(TranslationPair.name($0.target))" }
                            .joined(separator: ", ")))
        }
        .translationTask(configuration) { session in
            try? await session.prepareTranslation()
            await MainActor.run { next() }
        }
    }

    private func next() {
        guard !queue.isEmpty else {
            configuration = nil
            done()
            return
        }
        let pair = queue.removeFirst()
        configuration = TranslationSession.Configuration(source: Locale.Language(identifier: pair.source),
                                                         target: Locale.Language(identifier: pair.target))
    }
}
