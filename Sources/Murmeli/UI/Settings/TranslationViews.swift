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

/// Each language pair's state, kept while the app runs, so a row still shows its download after you left the page. `demo
/// check` passes in stand-ins for macOS's answer, its download question and the pauses.
@available(macOS 26, *)
@MainActor
final class TranslationPacks: ObservableObject {
    static let shared = TranslationPacks()
    @Published private var packs: [TranslationPair: TranslationPack] = [:]
    /// Counts the reasons to ask macOS anew; a row's check starts over with it.
    @Published private(set) var checks = 0
    private let ask: (TranslationPair) async -> TranslationPack.Answer
    /// macOS's own question and download.
    let request: (TranslationSession) async throws -> Void
    private let pace: Double

    init(ask: @escaping (TranslationPair) async -> TranslationPack.Answer = TranslationPacks.askSystem,
         request: @escaping (TranslationSession) async throws -> Void = { try await $0.prepareTranslation() }, pace: Double = 1) {
        self.ask = ask
        self.request = request
        self.pace = pace
    }

    subscript(pair: TranslationPair) -> TranslationPack { packs[pair] ?? TranslationPack() }

    /// Asks macOS until its answer stands: again and again while a download runs, three times before "not installed" counts.
    func check(_ pair: TranslationPair) async {
        packs[pair, default: .init()].beginCheck()
        while true {
            let answer = await ask(pair)
            guard !Task.isCancelled else { return }
            packs[pair, default: .init()].answered(answer, at: Date())
            guard let pause = self[pair].nextCheck(at: Date()) else { return }
            try? await Task.sleep(for: .seconds(pause * pace))
            guard !Task.isCancelled else { return }
        }
    }

    func checkAgain() { checks += 1 }

    func download(_ pair: TranslationPair) {
        packs[pair, default: .init()].download(at: Date())
        checkAgain()
    }

    func requestFailed(_ pair: TranslationPair, pageLeft: Bool) { packs[pair]?.requestFailed(pageLeft: pageLeft) }

    private static func askSystem(_ pair: TranslationPair) async -> TranslationPack.Answer {
        switch await AppleTranslator.status(from: pair.source, to: pair.target) {
        case .installed: .installed
        case .supported: .available
        default: .unavailable
        }
    }
}

/// One language pair translation needs: whether macOS has it, and its download with the system's own
/// confirmation (#65, D-52), so no one has to find it in System Settings. The framework names no download
/// progress (D-158), so the row shows a spinner until the pair is installed.
@available(macOS 26, *)
struct TranslationPackRow: View {
    let pair: TranslationPair
    @ObservedObject var packs = TranslationPacks.shared
    /// Set while macOS is asked for the download.
    @State private var configuration: TranslationSession.Configuration?
    @State private var lastConfiguration: TranslationSession.Configuration?

    var body: some View {
        LabeledContent {
            state
        } label: {
            Text(verbatim: "\(TranslationPair.name(pair.source)) → \(TranslationPair.name(pair.target))")
        }
        .uiProbe("translation.pack", item: pair.source)
        .uiProbeValue("translation.pack", value: probed)
        .task(id: packs.checks) { await packs.check(pair) }
        // A language added or removed in System Settings shows when you come back.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            packs.checkAgain()
        }
        .translationTask(configuration) { session in
            do {
                try await packs.request(session)
            } catch {
                // Declined in the system's question, or only canceled because the page went, while macOS may still download.
                packs.requestFailed(pair, pageLeft: Task.isCancelled)
            }
            // A canceled request leaves the configuration to the click that replaced it.
            if !Task.isCancelled { configuration = nil }
        }
        // The page keeps its rows: without this, opening it again would bring up the system's question by itself.
        .onDisappear { configuration = nil }
    }

    private var probed: String {
        packs[pair].isDownloading(at: Date()) ? "downloading" : packs[pair].known.map { "\($0)" } ?? "unknown"
    }

    @ViewBuilder
    private var state: some View {
        switch packs[pair].known {
        case .installed:
            DoneLabel("Downloaded")
        case .available:
            if packs[pair].isDownloading(at: Date()) {
                HStack(spacing: DesignScale.s) {
                    ProgressView().controlSize(.small)
                    Text("Downloading…").foregroundStyle(.look(.textSecondary))
                }
            } else {
                Button("Download…") {
                    packs.download(pair)
                    // The same pair runs the task again only with the last configuration invalidated: a new one is equal to it, and
                    // a click after a declined question would ask nothing.
                    var next = lastConfiguration
                        ?? .init(source: Locale.Language(identifier: pair.source), target: Locale.Language(identifier: pair.target))
                    if lastConfiguration != nil { next.invalidate() }
                    lastConfiguration = next
                    configuration = next
                }
                .uiProbeFrame("translation.download", item: "")
            }
        case .unavailable:
            Text("Not available").foregroundStyle(.look(.textSecondary))
        case nil:
            ProgressView().controlSize(.small)
        }
    }
}
