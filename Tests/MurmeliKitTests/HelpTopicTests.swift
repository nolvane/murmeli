import Foundation
import Testing
@testable import MurmeliKit

@Suite("Help topics in Settings (#66)", .timeLimit(.minutes(1)))
struct HelpTopicTests {

    @Test("GitHub's anchors are made from headings")
    func anchors() {
        #expect(HelpTopic.anchor(ofHeading: "## Fillers and self-corrections") == "fillers-and-self-corrections")
        #expect(HelpTopic.anchor(ofHeading: "### Words on screen") == "words-on-screen")
        #expect(HelpTopic.anchor(ofHeading: "## Use") == "use")
    }

    @Test("Every topic links to a heading that exists in the README")
    func linksExist() throws {
        let readme = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("README.md")
        let anchors = Set(try String(contentsOf: readme, encoding: .utf8)
            .split(separator: "\n").filter { $0.hasPrefix("## ") || $0.hasPrefix("### ") }
            .map { HelpTopic.anchor(ofHeading: String($0)) })
        for topic in HelpTopic.allCases {
            #expect(anchors.contains(topic.anchor), "no README heading for \(topic.url)")
            #expect(topic.url.absoluteString.hasPrefix("https://github.com/nolvane/murmeli#"))
        }
    }
}
