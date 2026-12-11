import CoreGraphics
import Testing
@testable import MurmeliKit

@Suite("UI check verdicts (#44)", .timeLimit(.minutes(1)))
struct UICheckTests {

    static let screen = CGRect(x: 0, y: 0, width: 1512, height: 944)

    private static let sidebar = ["General", "Dictation", "Languages", "Dictionary", "Rewriting", "History", "About"]

    @Test("A page with its title, every pane in the sidebar, selected, shown whole and from its top passes (#157)")
    func pagePasses() {
        let failures = UICheck.pageFailures(title: "Dictation", expectedTitle: "Dictation", sidebar: Self.sidebar,
                                            expectedSidebar: Self.sidebar, selected: "Dictation", shownHeight: 600,
                                            pageHeight: 420, scrolls: false, atTop: true,
                                            window: CGRect(x: 100, y: 100, width: 796, height: 640), screen: Self.screen)
        #expect(failures.isEmpty)
        // A page taller than shown passes when it scrolls.
        #expect(UICheck.pageFailures(title: "Dictation", expectedTitle: "Dictation", sidebar: Self.sidebar,
                                     expectedSidebar: Self.sidebar, selected: "Dictation", shownHeight: 600,
                                     pageHeight: 1200, scrolls: true, atTop: true,
                                     window: CGRect(x: 100, y: 100, width: 796, height: 640), screen: Self.screen).isEmpty)
    }

    @Test("A wrong title, a missing pane, another selection, a page cut off, scrolled down or off screen each fail")
    func pageFails() {
        func failures(title: String? = "Dictation", sidebar: [String] = Self.sidebar, selected: String? = "Dictation",
                      page: CGFloat = 420, scrolls: Bool = false, atTop: Bool = true,
                      window: CGRect = CGRect(x: 100, y: 100, width: 796, height: 640)) -> [String] {
            UICheck.pageFailures(title: title, expectedTitle: "Dictation", sidebar: sidebar, expectedSidebar: Self.sidebar,
                                 selected: selected, shownHeight: 600, pageHeight: page, scrolls: scrolls, atTop: atTop,
                                 window: window, screen: Self.screen)
        }
        #expect(failures(title: nil).count == 1)
        #expect(failures(sidebar: Array(Self.sidebar.dropLast())).count == 1)
        #expect(failures(selected: "General").count == 1)
        #expect(failures(page: 602) == ["page 602 pt tall, 600 pt shown, and it does not scroll"])
        #expect(failures(page: 601).isEmpty)
        #expect(failures(atTop: false) == ["the page does not start at its top"])
        // A short page centered in a taller window puts its title far below the top.
        let centered = UICheck.pageFailures(title: "Dictation", expectedTitle: "Dictation", sidebar: Self.sidebar,
                                            expectedSidebar: Self.sidebar, selected: "Dictation", shownHeight: 600,
                                            pageHeight: 420, scrolls: false, atTop: true,
                                            window: CGRect(x: 100, y: 100, width: 796, height: 640), screen: Self.screen,
                                            titleTop: 126, expectedTitleTop: 36)
        #expect(centered == ["page title 126 pt from the page's top, expected 36"])
        #expect(UICheck.pageFailures(title: "Dictation", expectedTitle: "Dictation", sidebar: Self.sidebar,
                                     expectedSidebar: Self.sidebar, selected: "Dictation", shownHeight: 600,
                                     pageHeight: 420, scrolls: false, atTop: true,
                                     window: CGRect(x: 100, y: 100, width: 796, height: 640), screen: Self.screen,
                                     titleTop: 38, expectedTitleTop: 36).isEmpty)
        #expect(failures(window: CGRect(x: 100, y: -20, width: 796, height: 640)).count == 1)
    }

    @Test("A switch keeps the window's frame and shows the page from its top")
    func switching() {
        let frame = CGRect(x: 100, y: 100, width: 796, height: 640)
        #expect(UICheck.switchFailures(before: frame, after: frame, atTop: true).isEmpty)
        #expect(UICheck.switchFailures(before: frame, after: CGRect(x: 100, y: 60, width: 796, height: 680), atTop: true)
                == ["window changed from 796×640 to 796×680"])
        #expect(UICheck.switchFailures(before: frame, after: frame.offsetBy(dx: 0, dy: 10), atTop: true) == ["window moved"])
        #expect(UICheck.switchFailures(before: frame, after: frame, atTop: false) == ["the page does not start at its top"])
    }

    @Test("Menu items: every expected title present in order passes, other items between are fine; a missing or misplaced one fails")
    func menuItems() {
        let expected = ["Start dictation", "Copy last dictation", "History", "Settings…"]
        #expect(UICheck.missingTitles(expected, in: ["Ready", "Start dictation", "Copy last dictation", "History",
                                                     "Settings…", "Quit"]).isEmpty)
        #expect(UICheck.missingTitles(expected, in: ["Start dictation", "History", "Settings…"])
            == ["missing \"Copy last dictation\""])
        #expect(UICheck.missingTitles(expected, in: ["Copy last dictation", "Start dictation", "History", "Settings…"])
            == ["\"Copy last dictation\" out of order"])
    }

    @Test("A label that fits its column passes; one wider than its column fails with both widths")
    func labelFits() {
        #expect(UICheck.labelFailures(["Words dictated": 70.2, "Words per minute": 85.4], columnWidth: 92.5).isEmpty)
        #expect(UICheck.labelFailures(["Palabras por minuto": 96.4], columnWidth: 92.5)
            == ["\"Palabras por minuto\" is 97 pt wide, its column 92 pt"])
    }

    @Test("A count within the limit passes; more fails")
    func countLimit() {
        #expect(UICheck.countFailures("history entries", count: 8, atMost: 8).isEmpty)
        #expect(UICheck.countFailures("history entries", count: 9, atMost: 8) == ["9 history entries, expected at most 8"])
    }
}
