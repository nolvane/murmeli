import CoreGraphics
import Foundation

/// What `Murmeli demo check` measures, judged here so each limit is unit-tested (#44). Every failure is
/// one readable line with the expected and the actual value; an empty list means the check passed.
public enum UICheck {

    /// A settings page (#157, D-70): its title, the sidebar listing every pane in order with this one selected, the
    /// page either shown whole or scrolling, starting at its top, and the window inside the screen's visible area.
    public static func pageFailures(title: String?, expectedTitle: String, sidebar: [String], expectedSidebar: [String],
                                    selected: String?, shownHeight: CGFloat, pageHeight: CGFloat, scrolls: Bool,
                                    atTop: Bool, window: CGRect, screen: CGRect, titleTop: CGFloat? = nil,
                                    expectedTitleTop: CGFloat = 0) -> [String] {
        var failures: [String] = []
        if title != expectedTitle { failures.append("page title \"\(title ?? "none")\", expected \"\(expectedTitle)\"") }
        // A page shorter than the window sits at the top, its title where the scale puts it, never centered.
        if let titleTop, abs(titleTop - expectedTitleTop) > 8 {
            failures.append(String(format: "page title %.0f pt from the page's top, expected %.0f", titleTop, expectedTitleTop))
        }
        if sidebar != expectedSidebar {
            failures.append("sidebar lists \(sidebar), expected \(expectedSidebar)")
        }
        if selected != expectedTitle { failures.append("sidebar selection \"\(selected ?? "none")\", expected \"\(expectedTitle)\"") }
        if pageHeight > shownHeight + 1, !scrolls {
            failures.append(String(format: "page %.0f pt tall, %.0f pt shown, and it does not scroll", pageHeight, shownHeight))
        }
        if !atTop { failures.append("the page does not start at its top") }
        if !screen.insetBy(dx: -0.5, dy: -0.5).contains(window) {
            failures.append(String(format: "window %.0f,%.0f %.0f×%.0f not inside the screen", window.minX,
                                   window.minY, window.width, window.height))
        }
        return failures
    }

    /// One switch between settings pages: the window keeps its frame (a sidebar window doesn't resize per pane) and
    /// the new page starts at its top.
    public static func switchFailures(before: CGRect, after: CGRect, atTop: Bool) -> [String] {
        var failures: [String] = []
        if abs(before.height - after.height) > 0.5 || abs(before.width - after.width) > 0.5 {
            failures.append(String(format: "window changed from %.0f×%.0f to %.0f×%.0f", before.width, before.height,
                                   after.width, after.height))
        }
        if abs(before.maxY - after.maxY) > 0.5 || abs(before.minX - after.minX) > 0.5 {
            failures.append("window moved")
        }
        if !atTop { failures.append("the page does not start at its top") }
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
