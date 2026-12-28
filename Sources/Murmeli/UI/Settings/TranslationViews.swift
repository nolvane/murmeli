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

/// One language pair translation needs: whether macOS has it, and its download with the system's own
/// confirmation (#65, D-52), so no one has to find it in System Settings. The framework names no download
/// progress (D-158), so the row shows a spinner until the pair is installed.
@available(macOS 26, *)
struct TranslationPackRow: View {
    let pair: TranslationPair
    @State private var status: LanguageAvailability.Status?
    @State private var downloading = false
    @State private var configuration: TranslationSession.Configuration?

    var body: some View {
        LabeledContent {
            state
        } label: {
            Text(verbatim: "\(TranslationPair.name(pair.source)) → \(TranslationPair.name(pair.target))")
        }
        .uiProbe("translation.pack", item: pair.source)
        // Asked again until installed: a download ends after `prepareTranslation` returns, and may also be
        // started in System Settings.
        .task(id: pair) {
            downloading = false
            status = nil
            while !Task.isCancelled {
                status = await AppleTranslator.status(from: pair.source, to: pair.target)
                if status == .installed { downloading = false }
                if status != .supported { return }
                // Often only while a download runs: the page may stay open for hours.
                try? await Task.sleep(for: .seconds(downloading ? 1 : 5))
            }
        }
        .translationTask(configuration) { session in
            do {
                try await session.prepareTranslation()
            } catch {
                await MainActor.run { downloading = false }
            }
            await MainActor.run { configuration = nil }
        }
    }

    @ViewBuilder
    private var state: some View {
        switch status {
        case .installed:
            DoneLabel("Downloaded")
        case .supported:
            if downloading {
                HStack(spacing: DesignScale.s) {
                    ProgressView().controlSize(.small)
                    Text("Downloading…").foregroundStyle(.look(.textSecondary))
                }
            } else {
                Button("Download…") {
                    downloading = true
                    configuration = TranslationSession.Configuration(source: Locale.Language(identifier: pair.source),
                                                                     target: Locale.Language(identifier: pair.target))
                }
            }
        case .unsupported:
            Text("Not available").foregroundStyle(.look(.textSecondary))
        default:
            ProgressView().controlSize(.small)
        }
    }
}
