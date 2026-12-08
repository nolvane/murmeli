import Foundation
import Translation

/// the Apple Translation framework on the Mac (#65, D-52): a session per translation for an installed language
/// pair, which needs macOS 26 (`TranslationSession(installedSource:target:)`). The language packs are
/// downloaded by macOS; Murmeli itself sends nothing. Nothing translated is logged.
enum AppleTranslator {

    struct Unavailable: Error {}

    /// Translation needs macOS 26 or later.
    static var isAvailable: Bool {
        if #available(macOS 26, *) { return true }
        return false
    }

    /// Throws when the pair isn't installed (`TranslationError.notInstalled`) or on macOS before 26.
    static func translate(_ text: String, from source: String, to target: String) async throws -> String {
        guard #available(macOS 26, *) else { throw Unavailable() }
        // A session per call: sessions aren't Sendable, and a new one costs about nothing once macOS has the
        // pair loaded (measured 50 ms per dictation, D-52).
        let session = TranslationSession(installedSource: Locale.Language(identifier: source),
                                         target: Locale.Language(identifier: target))
        return try await session.translate(text).targetText
    }

    /// At the key press: loads the pair while you speak, so the first translation doesn't wait (up to 0.7 s).
    static func warm(from source: String, to target: String) {
        guard isAvailable, source != target else { return }
        Task.detached(priority: .utility) { _ = try? await translate("OK.", from: source, to: target) }
    }

    /// The languages among `sources` whose pair into `target` macOS doesn't have installed yet.
    static func missing(sources: [String], target: String) async -> [String] {
        guard #available(macOS 26, *) else { return [] }
        let availability = LanguageAvailability()
        var missing: [String] = []
        for source in sources where source != target {
            let status = await availability.status(from: Locale.Language(identifier: source),
                                                   to: Locale.Language(identifier: target))
            if status == .supported { missing.append(source) }
        }
        return missing
    }
}
