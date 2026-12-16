import MurmeliKit
import SwiftUI

enum SettingsRowWidth {
    /// The most a row's control takes (#181).
    static let control: CGFloat = 260
    /// The most a row's help takes: about 60 characters.
    static let help: CGFloat = 420
}

/// A settings pane: its sections as rows (macOS 15 and later, D-95) or a grouped form (macOS 14, which has no way to take a
/// form's sections apart), as wide as its page allows (at most 900 pt, D-121) and as tall as its content, shown in its page
/// (`SettingsPage`).
/// The page's own coordinates, from the top of the page's document, which a scroll doesn't change.
enum SettingsPageSpace {
    static let name = "settingsPage"
}

struct SettingsPane<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        rows
            .frame(maxWidth: .infinity)
            .fixedSize(horizontal: false, vertical: true)
            .murmeliLook()
    }

    @ViewBuilder
    private var rows: some View {
        if #available(macOS 15, *) {
            Form {
                content
            }
            .formStyle(SettingsRowsStyle())
        } else {
            Form {
                content
            }
            .formStyle(.grouped)
            .scrollDisabled(true)
        }
    }
}

/// Sections as a bold heading, then rows between thin lines, then the footnote; no box around them (#181, D-95).
@available(macOS 15, *)
struct SettingsRowsStyle: FormStyle {
    func makeBody(configuration: Configuration) -> some View {
        VStack(alignment: .leading, spacing: DesignScale.xxl) {
            ForEach(sections: configuration.content) { section in
                VStack(alignment: .leading, spacing: DesignScale.s) {
                    if !section.header.isEmpty {
                        // The heading's text in the section size; its buttons (info, menus) keep their own.
                        section.header
                            .font(.look(.section))
                            .foregroundStyle(.look(.textPrimary))
                            .accessibilityElement(children: .contain)
                    }
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(section.content) { row in
                            if row.id != section.content.first?.id { RowDivider() }
                            row
                                .frame(maxWidth: .infinity, minHeight: DesignScale.xl, alignment: .leading)
                                .padding(.vertical, DesignScale.m)
                        }
                    }

                    if !section.footer.isEmpty {
                        section.footer
                    }
                }
            }
        }
        .padding(.top, DesignScale.s)
        // On the whole form: the rows take their environment from here, not from views around them. A menu in a
        // section's heading draws its toggles as menu items, whatever the style.
        .labeledContentStyle(SettingsRowLabeledContent())
        .toggleStyle(SettingsRowToggle())
    }
}

/// The thin line between two rows.
struct RowDivider: View {
    var body: some View {
        Rectangle().fill(.look(.separator)).frame(height: 1).accessibilityHidden(true)
    }
}

/// A row: the title (medium weight) with its line of help on the left, the control on the right.
struct SettingsRowLabeledContent: LabeledContentStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .center, spacing: DesignScale.xl) {
            // Medium for the title; a help line keeps its own size and weight.
            configuration.label
                .font(.look(.rowLabel))
                .frame(maxWidth: .infinity, alignment: .leading)
            // A control that would stretch (a pop-up menu) stops at a width the eye takes in; longer text wraps.
            // A smaller one (a switch, a button) keeps its own width, so the title has the rest of the row.
            CappedWidth(cap: SettingsRowWidth.control) {
                configuration.content
            }
        }
    }
}

/// Lays out its content at its ideal width, but never wider than `cap` or the space offered.
struct CappedWidth: Layout {
    let cap: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let child = subviews.first else { return .zero }
        let ideal = child.sizeThatFits(.unspecified).width
        let width = min(ideal, cap, proposal.width ?? .infinity)
        return child.sizeThatFits(ProposedViewSize(width: width, height: proposal.height))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let child = subviews.first else { return }
        let size = child.sizeThatFits(ProposedViewSize(width: bounds.width, height: bounds.height))
        child.place(at: CGPoint(x: bounds.maxX - size.width, y: bounds.midY), anchor: .leading,
                    proposal: ProposedViewSize(width: bounds.width, height: bounds.height))
    }
}

/// A switch on the right of its title, as in the rows' other controls.
struct SettingsRowToggle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        LabeledContent {
            // The switch keeps its title for VoiceOver; only the eye sees it once, on the left.
            LookSwitch(isOn: configuration.$isOn) { configuration.label }
        } label: {
            configuration.label
        }
    }
}

/// The gray help under a setting's name: at most two lines (#215, D-111); what doesn't fit is behind an info button.
struct HelpLine: View {
    let text: LocalizedStringKey
    /// What went wrong and the next step, in the place of the help.
    var isError = false

    init(_ text: LocalizedStringKey, isError: Bool = false) {
        self.text = text
        self.isError = isError
    }

    var body: some View {
        Text(text)
            .font(.look(.help))
            .foregroundStyle(.look(isError ? .danger : .textSecondary))
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .uiProbeFrame("settings.help", item: UIProbe.isRecording ? Self.key(of: text) : "")
            .frame(maxWidth: SettingsRowWidth.help, alignment: .leading)
    }
}

extension HelpLine {
    /// The English text, for the UI checks' messages.
    static func key(of text: LocalizedStringKey) -> String {
        Mirror(reflecting: text).children.first { $0.label == "key" }?.value as? String ?? "\(text)"
    }
}

/// A section's heading with an info button.
struct HeadingWithHelp: View {
    let title: LocalizedStringKey
    let topic: HelpTopic

    init(_ title: LocalizedStringKey, _ topic: HelpTopic) {
        self.title = title
        self.topic = topic
    }

    var body: some View {
        HStack(spacing: DesignScale.s) {
            Text(title)
            HelpButton(topic: topic)
        }
    }
}

/// A state with its symbol in a row: Ready, Allowed.
struct DoneLabel: View {
    let title: LocalizedStringKey
    init(_ title: LocalizedStringKey) { self.title = title }
    var body: some View {
        Label(title, systemImage: "checkmark.circle.fill").foregroundStyle(.look(.stateOk)).fixedSize()
    }
}

/// A label with a second line of explanation; `beta` adds a small "Beta" tag for features still being
/// tried out (#37, #38).
struct DetailLabel: View {
    let title: LocalizedStringKey
    var detail: LocalizedStringKey?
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
            if let detail { HelpLine(detail) }
        }
    }
}

/// The small "Beta" tag next to a setting's title.
struct BetaTag: View {
    var body: some View {
        Text("Beta")
            .font(.look(.caption))
            .foregroundStyle(.look(.textSecondary))
            .padding(.horizontal, DesignScale.s)
            .padding(.vertical, 1)
            .background(.look(.fillControl), in: Capsule())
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
        }
        .buttonStyle(.look(.info))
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
        case .replacements: return "About replacements"
        case .wordsOnScreen: return "About words on screen"
        case .corrections: return "About words from corrections"
        case .rewriting: return "About rewriting"
        case .languages: return "About your languages"
        case .fillers: return "About filler words and self-corrections"
        case .murmeliFolder: return "About the Murmeli folder"
        case .shortcuts: return "About shortcuts"
        case .translation: return "About translation"
        case .readAloud: return "About reading aloud"
        case .speechModel: return "About the speech model"
        case .appStyles: return "About the styles"
        case .websites: return "About websites"
        case .voiceNotes: return "About voice notes and rewriting"
        }
    }
}

/// What the info button shows: the explanation, then "Learn more" on GitHub.
struct HelpPopover: View {
    let topic: HelpTopic

    static let width: CGFloat = 320
    /// Wider for the styles' explanations (#238), so the longest stays shown whole on a small screen.
    static let stylesWidth: CGFloat = 460

    static func width(of topic: HelpTopic) -> CGFloat { styles(of: topic).isEmpty ? width : stylesWidth }

    var body: some View {
        VStack(alignment: .leading, spacing: DesignScale.m) {
            ForEach(Array(Self.texts(of: topic).enumerated()), id: \.offset) { _, text in
                Text(text)
                    .fixedSize(horizontal: false, vertical: true)
                    .font(.look(.help))
            }
            // What each style does (#238): its menu name, then what it changes and keeps.
            ForEach(Self.styles(of: topic), id: \.name) { style in
                VStack(alignment: .leading, spacing: DesignScale.xs) {
                    Text(style.name)
                        .font(.look(.rowLabel))
                    Text(style.text)
                        .fixedSize(horizontal: false, vertical: true)
                        .font(.look(.help))
                }
                .accessibilityElement(children: .combine)
            }
            Link("Learn more", destination: topic.url)
                .buttonStyle(.look(.link))
        }
        .padding(DesignScale.l)
        .frame(width: Self.width(of: topic), alignment: .leading)
        .murmeliLook()
    }

    /// The explanation, a paragraph each.
    static func texts(of topic: HelpTopic) -> [LocalizedStringKey] {
        switch topic {
        case .wordsAndNames:
            return ["A small extra model listens for these words in your audio and fixes near misses, so \u{201C}Brönemann\u{201D} becomes \u{201C}Brönnimann\u{201D}. A word only replaces one spelled at least 70 percent alike, so a word you said clearly is never swapped. The model (about 100 MB) is downloaded the first time you add a word."]
        case .snippets:
            return ["Say the phrase on its own, and Murmeli pastes the text exactly as written: with its line breaks, without rewriting or translation. Inside a sentence the phrase stays as you said it. {date} and {time} become today\u{2019}s date and the time. A voice note is saved as you said it."]
        case .replacements:
            return ["Applied to the text after you speak, as whole words. Write \\n for a line break and \\t for a tab. \u{201C}New line\u{201D}, \u{201C}new paragraph\u{201D} and spoken signs such as \u{201C}comma\u{201D} said on their own work without an entry. Leave Write instead empty to remove the words."]
        case .wordsOnScreen:
            return ["While you speak, Murmeli reads the windows on your screen, the one you dictate into first, and picks up to 100 words that look like names or terms: a capital inside, all capitals, letters with digits, a name macOS recognizes, a capitalized word the spell checker doesn't know, or a word right before a version number, such as Haiku in \u{201C}Haiku 5.5\u{201D}. They only correct a word the spell checker doesn't know either. Password fields, minimized windows and the apps Passwords, Keychain Access, 1Password, Bitwarden and KeePassXC are never read, and nothing it reads is saved, logged or sent."]
        case .corrections:
            return ["After a dictation, Murmeli watches the field until you leave it, at most a minute. When you replace one word or a short name with a similar spelling, it notes the pair; the second time, the word goes into your dictionary, marked with \u{2728}, and one click removes it. Common words and changed endings never count. Only the word pair is kept, for 30 days, never the text around it. Password fields and password apps are never read."]
        case .rewriting:
            return ["In the apps you list, your dictation is rewritten formal, informal, short, precise or for developers (terms, commands and paths as you type them) before it is pasted, by a language model on your Mac; no text is sent anywhere. If a rewrite drops or adds a number, drops a name, loses a warning, a condition or a deadline, changes the language or takes too long, your dictation is pasted as you said it.",
                    "Rewriting uses about 3 GB of memory. The model is loaded when you press the shortcut in an app below or for a voice note, and freed after 10 minutes without a rewrite.",
                    "A rewrite adds about a second after you let go. After 10 minutes without a rewrite the model loads again while you speak, so the first one can take a moment longer.",
                    "German, French, Italian and English are rewritten. Other languages and password fields are pasted as you dictated them, and so is a rewrite that changes a number or a name or takes too long."]
        case .languages:
            return ["The speech model hears every language by itself. When all your languages use one alphabet, it is held to it, and the clean-up works out which of your languages a dictation is in. When you mostly speak one language, a dictation under three seconds is played to the model after a short sentence in it, which helps with single words like \u{201C}Nein\u{201D}. Which language you use most is learned from counts only.",
                    "Murmeli writes only in the alphabet of these languages (no Cyrillic letters when you speak German, for example). For the clean-up, a single word counts as the language you use most. The speech model can't hear the difference between dialect and Standard German, so you pick one German spelling for both."]
        case .fillers:
            return ["Removes sounds like \u{201C}ähm\u{201D}, \u{201C}uh\u{201D} and \u{201C}hm\u{201D}. When you correct yourself with a word like \u{201C}no\u{201D}, \u{201C}sorry\u{201D} or \u{201C}I mean\u{201D} and then repeat or replace a word, only the correction is written. A sentence that could be read either way is left as you said it.",
                    "Filler words are sounds like \u{201C}ähm\u{201D} or \u{201C}uh\u{201D}, an English \u{201C}like\u{201D} or \u{201C}you know\u{201D} between commas, a \u{201C}So,\u{201D} at the start of a sentence and a small word said twice (\u{201C}the the\u{201D}). When you correct yourself (\u{201C}at 3, no, at 4\u{201D}), only the correction is written. Say \u{201C}new paragraph\u{201D} or \u{201C}new line\u{201D} on its own for a break, and \u{201C}comma\u{201D}, \u{201C}period\u{201D}, \u{201C}question mark\u{201D}, \u{201C}exclamation mark\u{201D} or \u{201C}colon\u{201D} on its own for the sign. For a list, say \u{201C}numbered list\u{201D}, then \u{201C}first\u{201D}, \u{201C}second\u{201D} and so on before each item."]
        case .murmeliFolder:
            return ["Your dictionary, voice notes and synced settings are in this folder, each in its own folder. Settings sync between Macs only when the folder is kept in step, by iCloud Drive or another sync tool. With sync on: your spoken languages, the settings under Writing and While you dictate, the typing speed, muting sound, words on screen and from your corrections, rewriting with its app and website rules, the voice note style, the translation language, the read-aloud voices and speed, how long dictations are kept, offering to record a call and the app language (after a restart). Shortcuts and the microphone stay on each Mac. The history, statistics and models stay in Murmeli's own folder."]
        case .shortcuts:
            return ["Esc cancels while you dictate. Single modifier keys such as right ⌥ or fn need Accessibility access. If fn opens the emoji picker, change what the 🌐 key does in System Settings > Keyboard."]
        case .translation:
            return ["Dictations with the translate shortcut are translated on this Mac, with languages macOS downloads once, and checked: a translation that changes a number, a name, a time, a warning or a condition is pasted as you said it. Nothing is sent anywhere."]
        case .readAloud:
            return ["The read-aloud shortcut is set in Settings → Dictation. Voices are added and removed in System Settings → Accessibility; Murmeli uses the most natural one installed unless you pick one."]
        case .speechModel:
            return ["Runs on the Neural Engine. Downloaded once (about 600 MB), then works offline. It recognizes the language you speak by itself."]
        case .appStyles:
            return ["In the apps you list, what you dictate in German, French, Italian or English is rewritten in the style you pick before it is pasted. Password apps can't be added."]
        case .websites:
            return ["In a browser, the rule for the website you are on wins over the rule for the browser, and covers its subdomains. Murmeli reads only the website's address to pick the rule and never keeps it. Each website's icon is loaded from that website and kept on your Mac."]
        case .voiceNotes:
            return ["While rewriting is on, the model also writes a short title for each note, loaded while you speak it. Notes in other languages, and titles that fail the check, keep the first words."]
        }
    }

    /// One style's explanation (#238): the name its menus show, and what it changes and keeps.
    struct StyleHelp: Equatable {
        let name: String
        let text: String
    }

    /// The styles' explanations after the topic's own text, in the menus' order: on Apps, Websites and Voice notes, which
    /// starts with As spoken; none elsewhere. Every statement is the style's prompt (`RewritePrompt.styleText`) in short.
    static func styles(of topic: HelpTopic) -> [StyleHelp] {
        let styles = RewriteStyle.allCases.map { StyleHelp(name: $0.title, text: explanation(of: $0)) }
        switch topic {
        case .appStyles, .websites:
            return styles
        case .voiceNotes:
            let asSpoken = StyleHelp(name: String(localized: "As spoken"),
                                     text: String(localized: "Keeps the note as you said it. A style rewrites notes up to 150 words; longer ones stay as spoken."))
            return [asSpoken] + styles
        default:
            return []
        }
    }

    private static func explanation(of style: RewriteStyle) -> String {
        switch style {
        case .formal:
            return String(localized: "A polite tone and the polite form of address for the person you write to (Sie, vous, Lei); how you refer to others stays as you said it.")
        case .informal:
            return String(localized: "A relaxed tone and the familiar form of address (du, tu). A request stays a request.")
        case .short:
            return String(localized: "Drops filler words, repetitions and sign-offs; keeps the greeting, every fact, warning, condition and deadline, and a question stays a question. \u{201C}Hi Anna, the meeting, the meeting is on Monday at 3, best regards\u{201D} becomes \u{201C}Hi Anna, the meeting is on Monday at 3.\u{201D}")
        case .precise:
            return String(localized: "Complete, unambiguous sentences: repetitions dropped and half sentences completed from what you said, nothing added. No legal review. \u{201C}The delivery, it comes on Monday, but only if the warehouse confirms\u{201D} becomes \u{201C}The delivery comes on Monday, but only if the warehouse confirms it.\u{201D}")
        case .developer:
            return String(localized: "Your wording, with terms, commands, paths and spoken symbols the way developers type them: \u{201C}dash dash force\u{201D} becomes -\u{2060}-\u{2060}force, \u{201C}main ts\u{201D} becomes main.ts.")
        }
    }
}
