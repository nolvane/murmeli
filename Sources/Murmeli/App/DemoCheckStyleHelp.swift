#if MURMELI_TOOLS
import AppKit
import MurmeliKit
import SwiftUI

extension DemoCheck {
    /// The info buttons of Apps, Websites and Voice notes explain each style (#238): one paragraph per style in the
    /// menus' order under its menu name, after the topic's own text; Voice notes starts with As spoken; nothing else
    /// gets them; and the longest of these explanations fits on the smallest screen Murmeli supports, in every language.
    static func checkStyleHelp() async {
        let names = RewriteStyle.allCases.map(\.title)
        for topic in HelpTopic.allCases {
            let shown = HelpPopover.styles(of: topic)
            let expected: [String]
            switch topic {
            case .appStyles, .websites: expected = names
            case .voiceNotes: expected = [String(localized: "As spoken")] + names
            default: expected = []
            }
            if shown.map(\.name) != expected {
                fail("settings", "rewriting", "the \(topic.rawValue) explanation names \(shown.map(\.name)), expected \(expected)")
            }
            for style in shown where style.text.isEmpty {
                fail("settings", "rewriting", "the \(topic.rawValue) explanation of \(style.name) says nothing")
            }
            // The topic's own text comes first: on Apps a sentence on what a rule does and that password apps can't be
            // added, on Websites the rule's text, on Voice notes the titles' text.
            if !expected.isEmpty, HelpPopover.texts(of: topic).isEmpty {
                fail("settings", "rewriting", "the \(topic.rawValue) explanation has no text of its own")
            }
        }
        // Shown whole (AC6): the popover's height at its fixed width, against the smallest screen's height below the menu
        // bar (13-inch MacBook Air, 1,440 by 900 points) with room for the arrow and the button it points at.
        let tallest = [HelpTopic.appStyles, .websites, .voiceNotes].map { topic -> (HelpTopic, CGFloat) in
            let host = NSHostingView(rootView: HelpPopover(topic: topic))
            return (topic, host.fittingSize.height)
        }.max { $0.1 < $1.1 }
        if let (topic, height) = tallest {
            UIProbe.saw("help.styles.height", item: "\(Int(height.rounded()))")
            if height > Self.tallestPopover {
                fail("settings", "rewriting", "the \(topic.rawValue) explanation is \(Int(height)) pt tall, more than \(Int(Self.tallestPopover)) pt")
            }
        }
    }

    /// The tallest explanation that still shows whole on a 900-point screen below the menu bar, beside the button it
    /// belongs to.
    static let tallestPopover: CGFloat = 640
}
#endif
