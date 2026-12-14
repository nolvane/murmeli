import MurmeliKit
import SwiftUI

/// The form's width in a settings page.
enum SettingsPaneWidth {
    static let value: CGFloat = 540
    /// The most a row's control takes (#181).
    static let control: CGFloat = 260
}

/// A settings pane: its sections as rows (macOS 15 and later, D-95) or a grouped form (macOS 14), as tall as its
/// content, shown in its page (`SettingsPage`).
struct SettingsPane<Content: View>: View {
    /// macOS 14's grouped form: a pane with lists that scroll inside it keeps scrolling on; a pane that turns it off
    /// turns it off for every scroll view it contains (`scrollDisabled`). The rows of macOS 15 have no scroll view.
    var innerScrolling = false
    /// Shown in the main window instead (#118, D-54): the form fills the space it gets and scrolls itself.
    var fillsWindow = false
    @ViewBuilder let content: Content

    static var width: CGFloat { SettingsPaneWidth.value }

    var body: some View {
        pane.murmeliLook()
    }

    @ViewBuilder private var pane: some View {
        if fillsWindow {
            if #available(macOS 15, *) {
                // The main window's Dictionary in the same rows as the settings (#181, D-95), scrolling itself.
                ScrollView {
                    Form {
                        content
                    }
                    .formStyle(SettingsRowsStyle())
                    .frame(maxWidth: SettingsPaneWidth.value + 2 * DesignScale.xl)
                    .padding(.horizontal, DesignScale.xl)
                    .frame(maxWidth: .infinity)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Form {
                    content
                }
                .formStyle(.grouped)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        } else {
            rows
                .frame(width: Self.width)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

extension SettingsPane {
    /// The rows of #181 (D-95) on macOS 15 and later: bold section headings, rows between thin lines, no boxes. macOS
    /// 14 keeps the grouped form, which has no way to take its sections apart.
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
            .scrollDisabled(!innerScrolling)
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
                                .padding(.vertical, DesignScale.m)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }

                    if !section.footer.isEmpty {
                        section.footer
                    }
                }
            }
        }
        .padding(.horizontal, SettingsPageWidth.formInset)
        .padding(.vertical, DesignScale.l)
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
        HStack(alignment: .center, spacing: DesignScale.l) {
            // Medium for the title; a help line keeps its own size and weight.
            configuration.label
                .font(.look(.rowLabel))
                .frame(maxWidth: .infinity, alignment: .leading)
            // A control that would stretch (a pop-up menu) stops at a width the eye takes in; longer text wraps.
            // A smaller one (a switch, a button) keeps its own width, so the title has the rest of the row.
            CappedWidth(cap: SettingsPaneWidth.control) {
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

extension Text {
    /// The small explanation under a settings section.
    func settingsFootnote() -> some View {
        font(.look(.help))
            .foregroundStyle(.look(.textSecondary))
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
            Text(detail).font(.look(.help)).foregroundStyle(.look(.textSecondary))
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
                .font(.look(.help))
            Link("Learn more", destination: topic.url)
                .buttonStyle(.look(.link))
        }
        .padding(DesignScale.l)
        .frame(width: Self.width, alignment: .leading)
        .murmeliLook()
    }

    static func text(of topic: HelpTopic) -> LocalizedStringKey {
        switch topic {
        case .wordsAndNames:
            return "A small extra model listens for these words in your audio and fixes near misses, so \u{201C}Brönemann\u{201D} becomes \u{201C}Brönnimann\u{201D}. A word only replaces one spelled at least 70 percent alike, so a word you said clearly is never swapped. The model (about 100 MB) is downloaded the first time you add a word."
        case .snippets:
            return "Say the phrase on its own, and Murmeli pastes the text exactly as written: with its line breaks, without rewriting or translation. Inside a sentence the phrase stays as you said it. {date} and {time} become today\u{2019}s date and the time. A voice note is saved as you said it."
        case .replacements:
            return "Applied to the text after you speak, as whole words. Write \\n for a line break and \\t for a tab. \u{201C}New line\u{201D}, \u{201C}new paragraph\u{201D} and spoken signs such as \u{201C}comma\u{201D} said on their own work without an entry. Leave Write instead empty to remove the words."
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
