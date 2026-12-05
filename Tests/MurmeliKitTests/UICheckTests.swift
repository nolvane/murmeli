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

    /// Samples as (seconds, height) pairs, for `UICheck.movement`.
    static func samples(_ pairs: [(Double, Double)]) -> [UICheck.HeightSample] {
        pairs.map { UICheck.HeightSample(time: $0.0, height: $0.1) }
    }

    @Test("A switch counts only from when it really started: an earlier switch moving the other way is not a reversal (#54)")
    func movementFromRealStart() {
        // History grows the window from 600; the second click to Languages (target 560) ran only at 4.090 s,
        // although it was planned for 4.080 s. Then the window moves down to 560 in one movement.
        let samples = Self.samples([(4.000, 600), (4.075, 604), (4.085, 610), (4.095, 600), (4.105, 580), (4.115, 560),
                                    (4.200, 560)])
        let movement = UICheck.movement(of: samples, from: 4.090, until: 5.0, restLimit: 0.04)
        #expect(movement?.heightBefore == 610)
        #expect(movement?.heightAfter == 560)
        #expect(movement?.reversals == 0)
        #expect(movement?.resizes == 1)
        #expect(UICheck.switchFailures(resizes: movement!.resizes, reversals: movement!.reversals, topMoved: 0,
                                       settledMs: movement!.settledMs, limitMs: 400).isEmpty)
        // Cut at the planned 4.080 s, the same samples show the turn the old check reported.
        #expect(UICheck.movement(of: samples, from: 4.080, until: 5.0, restLimit: 0.04)?.reversals == 1)
    }

    @Test("A window that turns after the switch really started still fails with a reversal (#54)")
    func movementTurnAfterStart() {
        let samples = Self.samples([(1.5, 500), (1.62, 520), (1.64, 540), (1.66, 530), (1.68, 520), (1.8, 520)])
        let movement = UICheck.movement(of: samples, from: 1.6, until: 2.4, restLimit: 0.04)
        #expect(movement?.reversals == 1)
        #expect(UICheck.switchFailures(resizes: movement!.resizes, reversals: movement!.reversals, topMoved: 0,
                                       settledMs: movement!.settledMs, limitMs: 400) == ["1 reversal(s), expected 0"])
    }

    @Test("Settle time counts from the real start, and a pause longer than the rest limit is a second resize")
    func movementSettleAndResizes() {
        let samples = Self.samples([(0.7, 400), (0.81, 420), (0.83, 440), (0.95, 460), (1.2, 460)])
        let movement = UICheck.movement(of: samples, from: 0.80, until: 1.6, restLimit: 0.04)
        #expect(movement?.resizes == 2)
        #expect(abs((movement?.settledMs ?? 0) - 150) < 0.001)
        #expect(UICheck.movement(of: samples, from: 0.0, until: 0.5, restLimit: 0.04) == nil)
    }

    @Test("A failing switch's height path lists milliseconds from its start and points")
    func heightPath() {
        let samples = Self.samples([(4.0901, 610), (4.0954, 600.4), (4.1061, 580)])
        #expect(UICheck.heightPath(samples, from: 4.09) == "0 ms 610, 5 ms 600, 16 ms 580")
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
