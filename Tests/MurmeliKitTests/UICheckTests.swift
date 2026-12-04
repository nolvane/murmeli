import CoreGraphics
import Testing
@testable import MurmeliKit

@Suite("UI check verdicts (#44)", .timeLimit(.minutes(1)))
struct UICheckTests {

    static let screen = CGRect(x: 0, y: 0, width: 1512, height: 944)

    @Test("A settings pane shown whole, as tall as its content, with all panes in the toolbar passes")
    func paneOK() {
        let failures = UICheck.paneFailures(contentHeight: 412, paneHeight: 412.4, contentGap: 0,
                                            toolbarVisible: 7, toolbarTotal: 7,
                                            window: CGRect(x: 400, y: 200, width: 540, height: 470), screen: Self.screen)
        #expect(failures.isEmpty)
    }

    @Test("A pane one point too short, a gap above it, a hidden toolbar item or a window off screen each fail")
    func paneBroken() {
        func failures(content: CGFloat = 412, gap: Double = 0, visible: Int = 7,
                      window: CGRect = CGRect(x: 400, y: 200, width: 540, height: 470)) -> [String] {
            UICheck.paneFailures(contentHeight: content, paneHeight: 413.5, contentGap: gap,
                                 toolbarVisible: visible, toolbarTotal: 7, window: window, screen: Self.screen)
        }
        #expect(failures(content: 413.5).isEmpty)
        #expect(failures(content: 412).first?.contains("pane needs") == true)
        #expect(failures(content: 413.5, gap: 8).first?.contains("gap") == true)
        #expect(failures(content: 413.5, visible: 6).first?.contains("6 of 7") == true)
        #expect(failures(content: 413.5, window: CGRect(x: 1200, y: 200, width: 540, height: 470)).first?
            .contains("screen") == true)
    }

    @Test("A switch in one movement, without moving back, top edge fixed and settled in time passes")
    func switchOK() {
        #expect(UICheck.switchFailures(resizes: 1, reversals: 0, topMoved: 0, settledMs: 240, limitMs: 400).isEmpty)
        #expect(UICheck.switchFailures(resizes: 0, reversals: 0, topMoved: 0, settledMs: 0, limitMs: 400).isEmpty)
    }

    @Test("Two resizes, a reversal, a moving top edge or a slow switch each fail, naming expected and actual")
    func switchBroken() {
        #expect(UICheck.switchFailures(resizes: 2, reversals: 0, topMoved: 0, settledMs: 240, limitMs: 400)
            == ["2 resizes, expected at most 1"])
        #expect(UICheck.switchFailures(resizes: 1, reversals: 1, topMoved: 0, settledMs: 240, limitMs: 400)
            == ["1 reversal(s), expected 0"])
        #expect(UICheck.switchFailures(resizes: 1, reversals: 0, topMoved: 3, settledMs: 240, limitMs: 400)
            == ["top edge moved 3 pt, expected 0"])
        #expect(UICheck.switchFailures(resizes: 1, reversals: 0, topMoved: 0, settledMs: 520, limitMs: 400)
            == ["settled after 520 ms, expected at most 400 ms"])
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
