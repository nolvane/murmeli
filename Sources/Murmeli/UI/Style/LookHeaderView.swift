import AppKit
import MurmeliKit

/// A table's column titles in the app's look (#214, D-110): small gray text on the page's own ground with a line under it, no
/// separators between the columns, and an arrow beside the title the table is sorted by. Clicks and resizing stay macOS's.
final class LookHeaderView: NSTableHeaderView {
    static let height: CGFloat = 32
    /// How far in from a column's edge its text starts, as in the rows.
    var textInset: CGFloat = 0

    override func draw(_ dirtyRect: NSRect) {
        NSColor.look(.surfaceContent).setFill()
        bounds.fill()
        NSColor.look(.separator).setFill()
        NSRect(x: textInset, y: isFlipped ? bounds.maxY - 1 : 0, width: max(0, bounds.width - 2 * textInset), height: 1).fill()
        guard let table = tableView else { return }
        for (index, column) in table.tableColumns.enumerated() {
            let title = NSAttributedString(string: column.title, attributes: [
                .font: NSFont.look(.caption), .foregroundColor: NSColor.look(.textSecondary), .paragraphStyle: Self.oneLine,
            ])
            let place = headerRect(ofColumn: index).insetBy(dx: textInset, dy: 0)
            guard place.width > 4 else { continue }
            let sort = table.sortDescriptors.first.flatMap { $0.key == column.identifier.rawValue ? $0 : nil }
            let arrow = sort.flatMap { Self.arrow(up: $0.ascending) }
            let room = arrow.map { $0.size.width + 4 } ?? 0
            let width = min(title.size().width.rounded(.up), max(0, place.width - room)), height = title.size().height
            let x = column.headerCell.alignment == .right ? place.maxX - width - room : place.minX
            title.draw(with: NSRect(x: x, y: (bounds.height - height) / 2, width: width, height: height),
                       options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
            if let arrow {
                let size = arrow.size
                arrow.draw(in: NSRect(x: x + width + 4, y: (bounds.height - size.height) / 2, width: size.width, height: size.height),
                           from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            }
        }
    }

    private static let oneLine: NSParagraphStyle = {
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        return style
    }()

    private static func arrow(up: Bool) -> NSImage? {
        NSImage(systemSymbolName: up ? "chevron.up" : "chevron.down", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 8, weight: .semibold).applying(.init(paletteColors: [.look(.textSecondary)])))
    }
}
