import Foundation
import NaturalLanguage

/// Reading the selected text aloud (#132, D-72): the pure decisions, so each is tested without a voice.
public enum ReadAloud {

    /// Why nothing is read.
    public enum Refusal: Error, Equatable, Sendable {
        /// Nothing selected, or only spaces.
        case nothingSelected
        /// A password field has the focus, or the front app is a password app (D-27).
        case protected
        /// The clipboard fallback found only something a password manager copied.
        case concealed
        /// Murmeli's own window is in front: its texts are not read (D-27).
        case ownApp
    }

    /// The text to read, or why not. `bundleID` is the front app's; `secureField` whether a password field has the
    /// focus.
    public static func check(selection: String?, bundleID: String?, ownBundleID: String?,
                             secureField: Bool) -> Result<String, Refusal> {
        if !secureField, let bundleID, bundleID == ownBundleID { return .failure(.ownApp) }
        if secureField || !ScreenTextPolicy.mayRead(bundleID: bundleID, ownBundleID: ownBundleID) {
            return .failure(.protected)
        }
        guard let text = selection?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else {
            return .failure(.nothingSelected)
        }
        return .success(text)
    }

    /// Whether the clipboard fallback may use what the copy put on the clipboard: never anything a password manager
    /// marked as concealed (AC5).
    public static func mayUseCopy(itemTypes: [[String]]) -> Bool {
        ClipboardRestore.shouldRestore(itemTypes: itemTypes)
    }

    /// The language of a voice for `text`: the installed voice language that matches the text's language, preferring
    /// the region of `preferredRegions` (the Mac's own, for example "CH"), or nil for the system's default voice
    /// (AC9).
    /// - Parameter voiceLanguages: the languages of the installed voices, such as "de-DE", "de-CH", "en-GB".
    public static func voiceLanguage(for text: String, voiceLanguages: [String],
                                     preferredRegions: [String] = []) -> String? {
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(String(text.prefix(2_000)))
        guard let language = recognizer.dominantLanguage?.rawValue else { return nil }
        let base = language.split(separator: "-").first.map(String.init) ?? language
        let matching = voiceLanguages.filter {
            $0.lowercased() == base || $0.lowercased().hasPrefix(base + "-") || $0.lowercased().hasPrefix(base + "_")
        }
        for region in preferredRegions {
            if let voice = matching.first(where: { $0.uppercased().hasSuffix(region.uppercased()) }) { return voice }
        }
        // Then the language's home region (fr-FR before fr-CA), then any.
        if let home = matching.first(where: { $0.uppercased().hasSuffix("-" + base.uppercased()) }) { return home }
        return matching.sorted().first
    }
}
