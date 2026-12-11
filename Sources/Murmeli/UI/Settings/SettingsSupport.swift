import MurmeliKit
import SwiftUI

/// The form's width in a settings page.
enum SettingsPaneWidth {
    static let value: CGFloat = 540
}

/// A settings pane: a grouped form as tall as its content, shown in its page (`SettingsPage`).
struct SettingsPane<Content: View>: View {
    /// A pane with lists that scroll inside it keeps scrolling on: a pane that turns it off turns it
    /// off for every scroll view it contains (`scrollDisabled`).
    var innerScrolling = false
    /// Shown in the main window instead (#118, D-54): the form fills the space it gets and scrolls itself.
    var fillsWindow = false
    @ViewBuilder let content: Content

    static var width: CGFloat { SettingsPaneWidth.value }

    var body: some View {
        if fillsWindow {
            Form {
                content
            }
            .formStyle(.grouped)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            Form {
                content
            }
            .formStyle(.grouped)
            .scrollDisabled(!innerScrolling)
            .frame(width: Self.width)
            .fixedSize(horizontal: false, vertical: true)
        }
    }
}

extension Text {
    /// The small explanation under a settings section.
    func settingsFootnote() -> some View {
        font(.callout)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A label with a second line of explanation; `beta` adds a small "Beta" tag for features still being
/// tried out (#37, #38).
struct DetailLabel: View {
    let title: LocalizedStringKey
    let detail: LocalizedStringKey
    var beta = false
    /// An info button after the title (#66).
    var help: HelpTopic?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: DesignScale.s) {
                Text(title)
                // Marked for `demo check` by its info button's topic, so it can tell which settings show the tag.
                if beta { BetaTag().uiProbe("beta.tag", item: help?.rawValue ?? "") }
                if let help { HelpButton(topic: help) }
            }
            Text(detail).font(.callout).foregroundStyle(.secondary)
        }
    }
}

/// The small "Beta" tag next to a setting's title.
struct BetaTag: View {
    var body: some View {
        Text("Beta")
            .font(.caption)
            .foregroundStyle(.secondary)
            .padding(.horizontal, DesignScale.xs)
            .padding(.vertical, 1)
            .background(.quaternary, in: RoundedRectangle(cornerRadius: DesignScale.controlRadius))
    }
}

/// An info button next to a setting with a lot behind it: a click shows a few sentences on what it does
/// and a link to its section of the guide on GitHub (#66, D-35).
struct HelpButton: View {
    let topic: HelpTopic
    @State private var shown = false

    var body: some View {
        Button { shown.toggle() } label: {
            Image(systemName: "info.circle")
                .foregroundStyle(.secondary)
        }
        .buttonStyle(.borderless)
        .help(Text(Self.label(of: topic)))
        .accessibilityLabel(Text(Self.label(of: topic)))
        .popover(isPresented: $shown, arrowEdge: .bottom) { HelpPopover(topic: topic) }
        .uiProbe("help.button", item: topic.rawValue)
        .uiProbeFrame("help.button", item: topic.rawValue)
    }

    static func label(of topic: HelpTopic) -> LocalizedStringKey {
        switch topic {
        case .wordsAndNames: return "About words and names"
        case .snippets: return "About snippets"
        case .wordsOnScreen: return "About words on screen"
        case .corrections: return "About words from corrections"
        case .rewriting: return "About rewriting"
        case .languages: return "About your languages"
        case .fillers: return "About filler words and self-corrections"
        }
    }
}

/// What the info button shows: the explanation, then "Learn more" on GitHub.
struct HelpPopover: View {
    let topic: HelpTopic

    static let width: CGFloat = 320

    var body: some View {
        VStack(alignment: .leading, spacing: DesignScale.m) {
            Text(Self.text(of: topic))
                .fixedSize(horizontal: false, vertical: true)
            Link("Learn more", destination: topic.url)
        }
        .padding(DesignScale.l)
        .frame(width: Self.width, alignment: .leading)
    }

    static func text(of topic: HelpTopic) -> LocalizedStringKey {
        switch topic {
        case .wordsAndNames:
            return "A small extra model listens for these words in your audio and fixes near misses, so \u{201C}Brönemann\u{201D} becomes \u{201C}Brönnimann\u{201D}. A word only replaces one spelled at least 70 percent alike, so a word you said clearly is never swapped. The model (about 100 MB) is downloaded the first time you add a word."
        case .snippets:
            return "Say the phrase on its own, and Murmeli pastes the text exactly as written: with its line breaks, without rewriting or translation. Inside a sentence the phrase stays as you said it. {date} and {time} become today\u{2019}s date and the time. A voice note is saved as you said it."
        case .wordsOnScreen:
            return "While you speak, Murmeli reads the windows on your screen, the one you dictate into first, and picks up to 100 words that look like names or terms: a capital inside, all capitals, letters with digits, a name macOS recognizes, a capitalized word the spell checker doesn't know, or a word right before a version number, such as Haiku in \u{201C}Haiku 5.5\u{201D}. They only correct a word the spell checker doesn't know either. Password fields, minimized windows and the apps Passwords, Keychain Access, 1Password, Bitwarden and KeePassXC are never read, and nothing it reads is saved, logged or sent."
        case .corrections:
            return "After a dictation, Murmeli watches the field until you leave it, at most a minute. When you replace one word or a short name with a similar spelling, it notes the pair; the second time, the word goes into your dictionary, marked with \u{2728}, and one click removes it. Common words and changed endings never count. Only the word pair is kept, for 30 days, never the text around it. Password fields and password apps are never read."
        case .rewriting:
            return "In the apps you list, your dictation is rewritten formal, informal, short or for developers (terms, commands and paths as you type them) before it is pasted, by a language model on your Mac; nothing is sent anywhere. If a rewrite drops or adds a number, drops a name, loses a warning, a condition or a deadline, changes the language or takes too long, your dictation is pasted as you said it."
        case .languages:
            return "The speech model hears every language by itself. When all your languages use one alphabet, it is held to it, and the clean-up works out which of your languages a dictation is in. When you mostly speak one language, a dictation under three seconds is played to the model after a short sentence in it, which helps with single words like \u{201C}Nein\u{201D}. Which language you use most is learned from counts only."
        case .fillers:
            return "Removes sounds like \u{201C}ähm\u{201D}, \u{201C}uh\u{201D} and \u{201C}hm\u{201D}. When you correct yourself with a word like \u{201C}no\u{201D}, \u{201C}sorry\u{201D} or \u{201C}I mean\u{201D} and then repeat or replace a word, only the correction is written. A sentence that could be read either way is left as you said it."
        }
    }
}
