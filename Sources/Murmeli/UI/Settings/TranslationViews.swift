import AppKit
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

/// The downloads asked for here, kept while the app runs so a row still shows its spinner after you left the page.
@MainActor
final class TranslationDownloads: ObservableObject {
    static let shared = TranslationDownloads()
    /// When each pair's download was asked for.
    @Published private var started: [TranslationPair: Date] = [:]
    /// After this the button comes back: macOS names no failed or canceled download.
    private static let limit: TimeInterval = 10 * 60

    func isRunning(_ pair: TranslationPair) -> Bool {
        started[pair].map { Date().timeIntervalSince($0) < Self.limit } ?? false
    }

    func begin(_ pair: TranslationPair) { started[pair] = Date() }
    func end(_ pair: TranslationPair) { if started[pair] != nil { started[pair] = nil } }
}

/// One language pair translation needs: whether macOS has it, and its download with the system's own
/// confirmation (#65, D-52), so no one has to find it in System Settings. The framework names no download
/// progress (D-158), so the row shows a spinner until the pair is installed.
@available(macOS 26, *)
struct TranslationPackRow: View {
    let pair: TranslationPair
    @ObservedObject private var downloads = TranslationDownloads.shared
    @State private var status: LanguageAvailability.Status?
    @State private var configuration: TranslationSession.Configuration?

    var body: some View {
        LabeledContent {
            state
        } label: {
            Text(verbatim: "\(TranslationPair.name(pair.source)) → \(TranslationPair.name(pair.target))")
        }
        .uiProbe("translation.pack", item: pair.source)
        // Asked every second only while a download runs: it ends after `prepareTranslation` returns.
        .task(id: downloads.isRunning(pair)) {
            repeat {
                await refresh()
                try? await Task.sleep(for: .seconds(1))
            } while !Task.isCancelled && downloads.isRunning(pair)
            // Over the time limit: ending it redraws the row, so its button comes back.
            if !Task.isCancelled { downloads.end(pair) }
        }
        // A language added or removed in System Settings shows when you come back.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task { await refresh() }
        }
        .translationTask(configuration) { session in
            do {
                try await session.prepareTranslation()
            } catch {
                // Canceled in the system's question, or by leaving the page before answering it.
                await MainActor.run { downloads.end(pair) }
            }
            await MainActor.run { configuration = nil }
        }
    }

    private func refresh() async {
        status = await AppleTranslator.status(from: pair.source, to: pair.target)
        if status == .installed { downloads.end(pair) }
    }

    @ViewBuilder
    private var state: some View {
        switch status {
        case .installed:
            DoneLabel("Downloaded")
        case .supported:
            if downloads.isRunning(pair) {
                HStack(spacing: DesignScale.s) {
                    ProgressView().controlSize(.small)
                    Text("Downloading…").foregroundStyle(.look(.textSecondary))
                }
            } else {
                Button("Download…") {
                    downloads.begin(pair)
                    // The same pair again runs the task only once the configuration is invalidated.
                    if configuration != nil {
                        configuration?.invalidate()
                    } else {
                        configuration = TranslationSession.Configuration(source: Locale.Language(identifier: pair.source),
                                                                         target: Locale.Language(identifier: pair.target))
                    }
                }
            }
        case .unsupported:
            Text("Not available").foregroundStyle(.look(.textSecondary))
        default:
            ProgressView().controlSize(.small)
        }
    }
}
