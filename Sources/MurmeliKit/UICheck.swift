import CoreGraphics
import Foundation

/// What `Murmeli demo check` measures, judged here so each limit is unit-tested (#44). Every failure is
/// one readable line with the expected and the actual value; an empty list means the check passed.
public enum UICheck {

    /// A settings pane: the window's content as tall as the pane (within 1 pt), no gap above the content,
    /// every pane in the toolbar, and the window inside the screen's visible area.
    public static func paneFailures(contentHeight: CGFloat, paneHeight: CGFloat, contentGap: Double,
                                    toolbarVisible: Int, toolbarTotal: Int,
                                    window: CGRect, screen: CGRect) -> [String] {
        var failures: [String] = []
        if abs(contentHeight - paneHeight) > 1 {
            failures.append(String(format: "content %.0f pt tall, pane needs %.0f pt", contentHeight, paneHeight))
        }
        if abs(contentGap) > 1 {
            failures.append(String(format: "gap of %.0f pt above the content, expected 0", contentGap))
        }
        if toolbarVisible != toolbarTotal {
            failures.append("toolbar shows \(toolbarVisible) of \(toolbarTotal) panes")
        }
        if !screen.insetBy(dx: -0.5, dy: -0.5).contains(window) {
            failures.append(String(format: "window %.0f,%.0f %.0f×%.0f not inside the screen", window.minX,
                                   window.minY, window.width, window.height))
        }
        return failures
    }

    /// One switch between settings panes: at most one resize, never moving back, the top edge fixed, and
    /// settled within `limitMs`.
    public static func switchFailures(resizes: Int, reversals: Int, topMoved: Double, settledMs: Double,
                                      limitMs: Double) -> [String] {
        var failures: [String] = []
        if resizes > 1 { failures.append("\(resizes) resizes, expected at most 1") }
        if reversals > 0 { failures.append("\(reversals) reversal(s), expected 0") }
        if topMoved > 0.5 { failures.append(String(format: "top edge moved %.0f pt, expected 0", topMoved)) }
        if settledMs > limitMs {
            failures.append(String(format: "settled after %.0f ms, expected at most %.0f ms", settledMs, limitMs))
        }
        return failures
    }

    /// The expected titles, each present and in this order among `titles` (other titles may sit between).
    public static func missingTitles(_ expected: [String], in titles: [String]) -> [String] {
        var failures: [String] = []
        var lastIndex = -1
        for title in expected {
            guard let index = titles.firstIndex(of: title) else {
                failures.append("missing \"\(title)\"")
                continue
            }
            if index < lastIndex { failures.append("\"\(title)\" out of order") }
            lastIndex = max(lastIndex, index)
        }
        return failures
    }

    /// Labels that must fit on one line in a column: each label's natural width against the column's.
    public static func labelFailures(_ widths: [String: CGFloat], columnWidth: CGFloat) -> [String] {
        widths.sorted { $0.key < $1.key }.compactMap { label, width in
            width <= columnWidth ? nil
                : String(format: "\"%@\" is %.0f pt wide, its column %.0f pt", label, width.rounded(.up),
                         columnWidth.rounded(.down))
        }
    }

    /// A count that must stay within a limit, such as the entries of the history submenu.
    public static func countFailures(_ what: String, count: Int, atMost limit: Int) -> [String] {
        count <= limit ? [] : ["\(count) \(what), expected at most \(limit)"]
    }
}
