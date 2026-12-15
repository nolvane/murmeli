import Foundation

/// The settings that get an info button with a short explanation and a link to their section of the
/// guide on GitHub (#66, D-35). The explanations themselves are the app's, translated with its strings.
public enum HelpTopic: String, CaseIterable, Sendable {
    case wordsAndNames
    case snippets
    case replacements
    case wordsOnScreen
    case corrections
    case rewriting
    case languages
    case fillers
    // What stood under the settings' sections until #215 (D-111).
    case murmeliFolder, shortcuts, translation, readAloud, speechModel, appStyles, websites, voiceNotes

    /// The guide: the README on GitHub, where each topic has a heading.
    public static let guide = "https://github.com/nolvane/murmeli"

    /// The anchor GitHub gives the topic's README heading.
    public var anchor: String {
        switch self {
        case .wordsAndNames: return "dictionary"
        case .snippets: return "snippets"
        case .replacements: return "dictionary"
        case .wordsOnScreen: return "words-on-screen"
        case .corrections: return "words-from-corrections"
        case .rewriting: return "rewriting"
        case .languages: return "languages"
        case .fillers: return "fillers-and-self-corrections"
        case .murmeliFolder, .shortcuts, .readAloud: return "settings"
        case .translation: return "translation"
        case .speechModel: return "how-it-works"
        case .appStyles, .websites: return "rewriting"
        case .voiceNotes: return "voice-notes"
        }
    }

    public var url: URL { URL(string: "\(Self.guide)#\(anchor)")! }

    /// The anchor GitHub makes from a Markdown heading: lower case, spaces to hyphens, punctuation dropped.
    public static func anchor(ofHeading heading: String) -> String {
        let text = heading.drop { $0 == "#" }.trimmingCharacters(in: .whitespaces).lowercased()
        return String(text.compactMap { character -> Character? in
            if character == " " { return "-" }
            if character.isLetter || character.isNumber || character == "-" || character == "_" { return character }
            return nil
        })
    }
}
