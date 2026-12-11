import Foundation
import Testing
@testable import MurmeliKit

@Suite("Words from the whole screen (#104)", .timeLimit(.minutes(1)))
struct ScreenWindowsTests {

    static let known: Set<String> = ["Haiku", "haiku", "Windows", "windows", "Seite", "Frau", "Settings", "settings",
                                     "Meeting", "Release", "release"]
    static func candidates(_ text: String, names: Set<String> = [], nouns: Set<String> = [],
                           limit: Int = ScreenVocabulary.limit) -> [String] {
        ScreenVocabulary.candidates(in: text, isKnownWord: { known.contains($0) }, names: names,
                                    isKnownNoun: { nouns.contains($0) }, limit: limit)
    }

    @Test("A known word directly followed by a version number is taken, also when it is a German noun")
    func versioned() {
        #expect(Self.candidates("Lumivar Haiku 5.5 | Lumivar Haiku 5.5 is fast.", nouns: ["Haiku"]).contains("Haiku"))
        #expect(Self.candidates("Upgrade to Windows 11 today").contains("Windows"))
        #expect(Self.candidates("Released with Haiku 5.5.").contains("Haiku"))
    }

    @Test("Known words without a version right after them stay out")
    func notVersioned() {
        #expect(!Self.candidates("Settings\n3").contains("Settings"), "a line break separates elements")
        #expect(Self.candidates("Frau Oberholzer").filter { $0 != "Oberholzer" }.isEmpty)
        #expect(!Self.candidates("Haiku poems are short").contains("Haiku"))
        #expect(!Self.candidates("Meeting 10am").contains("Meeting"), "a time is no version")
        #expect(!Self.candidates("haiku 5.5").contains("haiku"), "only capitalized words")
        #expect(Self.candidates("RELEASE 2").isEmpty)
        #expect(!Self.candidates("Release 4711-0815").contains("Release"), "an order number is no version")
    }

    @Test("Versioned words rank after capitals inside and names, before letters with digits")
    func ranking() {
        let words = Self.candidates("10am Haiku 5.5 Quorvex iPhone")
        #expect(words == ["iPhone", "Quorvex", "Haiku", "10am"], "\(words)")
        let letters = Array("abcdefghij")
        let names: [String] = (0..<100).map { (index: Int) -> String in
            "Quor\(letters[index / 10])\(letters[index % 10])ex"
        }
        let full = Self.candidates("Haiku 5.5 " + names.joined(separator: " "), limit: 100)
        #expect(full.count == 100)
        #expect(!full.contains("Haiku"), "with 100 names, versioned words don't push them out")
    }

    @Test("A misheard versioned name is corrected, a clearly spoken known word is kept")
    func knownWordsStay() {
        let known: (String) -> Bool = { Self.known.contains($0) || ["Hike", "hike", "you"].contains($0) }
        let fixed = ScreenVocabulary.keepingKnownWords(
            in: "Try Haiku today", replacements: [("Haikuh", "Haiku")], screenWords: ["Haiku"], isKnownWord: known)
        #expect(fixed == "Try Haiku today")
        let kept = ScreenVocabulary.keepingKnownWords(
            in: "Let's Haiku today", replacements: [("hike", "Haiku")], screenWords: ["Haiku"], isKnownWord: known)
        #expect(kept == "Let's hike today")
    }

    @Test("The focused window's words come first and fill the limit before other windows'")
    func focusedFirst() {
        #expect(ScreenVocabulary.combined(focused: ["Quorvex", "Haiku"], others: ["haiku", "Tavolix"], limit: 100)
                == ["Quorvex", "Haiku", "Tavolix"])
        #expect(ScreenVocabulary.combined(focused: ["A1", "B1"], others: ["C1"], limit: 2) == ["A1", "B1"])
        #expect(ScreenVocabulary.combined(focused: [], others: ["C1"], limit: 2) == ["C1"])
    }

    static func window(_ pid: Int32, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat,
                       layer: Int = 0, alpha: Double = 1) -> ScreenWindow {
        ScreenWindow(processID: pid, layer: layer, alpha: alpha, frame: CGRect(x: x, y: y, width: w, height: h))
    }

    @Test("Visible normal windows are read front to back; covered, tiny, transparent and other layers are not")
    func visibleWindows() {
        let list = [
            Self.window(9, 0, 0, 1440, 25, layer: 24),           // menu bar
            Self.window(10, 0, 0, 1440, 900, layer: 20),         // the Dock's overlay over the whole screen
            Self.window(1, 0, 25, 700, 800),                      // front app, left half
            Self.window(2, 700, 25, 740, 800),                    // browser, right half
            Self.window(3, 100, 100, 400, 400),                   // behind the front app, covered
            Self.window(4, 650, 100, 200, 200),                   // half behind, half visible
            Self.window(5, 10, 10, 30, 30),                       // a badge
            Self.window(6, 0, 0, 500, 500, alpha: 0),             // invisible
            Self.window(7, 2000, 0, 800, 600),                    // a second display
        ]
        let picked = ScreenWindows.visible(list, mayRead: { _ in true }).map(\.processID)
        #expect(picked == [1, 2, 7], "\(picked)")
    }

    @Test("Murmeli, password apps and whatever the policy refuses are never read, but still cover others")
    func policy() {
        let list = [Self.window(8, 0, 0, 800, 800), Self.window(2, 100, 100, 300, 300), Self.window(3, 900, 0, 300, 300)]
        let picked = ScreenWindows.visible(list, mayRead: { $0 != 8 }).map(\.processID)
        #expect(picked == [3], "a password app in front hides what is behind it and is not read itself")
    }

    @Test("Accessibility windows match visible frames; minimized windows never do")
    func matching() {
        let visible = [CGRect(x: 0, y: 25, width: 700, height: 800)]
        let windows: [(frame: CGRect, minimized: Bool)] = [
            (CGRect(x: 1, y: 25, width: 700, height: 799), false),
            (CGRect(x: 0, y: 25, width: 700, height: 800), true),
            (CGRect(x: 300, y: 300, width: 500, height: 500), false),
        ]
        #expect(ScreenWindows.matching(windows, visible: visible) == [0])
        let tabs: [(frame: CGRect, minimized: Bool)] = [(visible[0], false), (visible[0], false)]
        #expect(ScreenWindows.matching(tabs, visible: visible) == [0], "a hidden tab behind the front one stays unread")
    }

    @Test("The booster with every window replaces the focused window's, only for the same dictation")
    func laterDelivery() {
        var scoped = DictationScoped<String>()
        scoped.begin(session: 1)
        scoped.deliver("focused", session: 1)
        scoped.deliver("all windows", session: 1)
        scoped.deliver("old", session: 0)
        #expect(scoped.take(session: 1) == "all windows")
    }
}
