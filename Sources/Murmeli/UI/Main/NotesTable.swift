import AppKit
import MurmeliKit
import SwiftUI

/// The notes list as an AppKit table with its own delegate (#135, D-67). SwiftUI's `List` and `Table` make AppKit warn
/// about a reentrant table operation from about 400 rows, which a later macOS turns into an assert; this table keeps
/// the list's selection, keyboard, type-to-select and VoiceOver, because they are the table's own.
struct NotesTable: NSViewRepresentable {
    let notes: [VoiceNote.Listed]
    @Binding var selection: Set<String>
    let open: ([VoiceNote.Listed]) -> Void
    let reveal: (VoiceNote.Listed) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let table = NotesTableView()
        table.headerView = nil
        table.style = .inset
        table.usesAutomaticRowHeights = true
        table.allowsMultipleSelection = true
        table.gridStyleMask = .solidHorizontalGridLineMask
        table.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        let column = NSTableColumn(identifier: Coordinator.column)
        column.resizingMask = .autoresizingMask
        table.addTableColumn(column)
        table.dataSource = context.coordinator
        table.delegate = context.coordinator
        table.target = context.coordinator
        table.doubleAction = #selector(Coordinator.openClicked)
        table.onReturn = { [weak coordinator = context.coordinator] in coordinator?.openSelected() }
        let menu = NSMenu()
        menu.delegate = context.coordinator
        table.menu = menu
        table.setAccessibilityLabel(String(localized: "Notes"))

        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        context.coordinator.table = table
        context.coordinator.reload(notes)
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.parent = self
        context.coordinator.reload(notes)
    }

    @MainActor
    final class Coordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate, NSMenuDelegate {
        static let column = NSUserInterfaceItemIdentifier("note")
        private static let cell = NSUserInterfaceItemIdentifier("note.cell")

        var parent: NotesTable
        weak var table: NSTableView?
        private var notes: [VoiceNote.Listed] = []
        private var updatingSelection = false
        /// The table's own selection while it waits to reach SwiftUI; the table is not reset to an older one meanwhile.
        private var pendingFromTable: Set<String>?

        init(_ parent: NotesTable) { self.parent = parent }

        /// Reloads only when the notes changed, keeping the selection by file name.
        func reload(_ new: [VoiceNote.Listed]) {
            guard let table else { return }
            if new != notes {
                notes = new
                table.reloadData()
            }
            guard pendingFromTable == nil else { return }
            let rows = IndexSet(notes.indices.filter { parent.selection.contains(notes[$0].fileName) })
            if rows != table.selectedRowIndexes {
                updatingSelection = true
                table.selectRowIndexes(rows, byExtendingSelection: false)
                updatingSelection = false
            }
        }

        func numberOfRows(in tableView: NSTableView) -> Int { notes.count }

        func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
            let view = tableView.makeView(withIdentifier: Self.cell, owner: nil) as? NoteCell ?? NoteCell()
            view.identifier = Self.cell
            view.show(notes[row])
            UIProbe.saw(NotesView.rowIdentifier, item: notes[row].fileName)
            return view
        }

        func tableViewSelectionDidChange(_ notification: Notification) {
            guard !updatingSelection, let table else { return }
            let names = Set(table.selectedRowIndexes.map { notes[$0].fileName })
            pendingFromTable = names
            // Written after this delegate call, so the table is never changed from inside one.
            DispatchQueue.main.async { [weak self] in
                guard let self, self.pendingFromTable == names else { return }
                self.pendingFromTable = nil
                if self.parent.selection != names { self.parent.selection = names }
            }
        }

        @objc func openClicked() {
            guard let table, table.clickedRow >= 0, table.clickedRow < notes.count else { return }
            let rows = table.selectedRowIndexes.contains(table.clickedRow)
                ? table.selectedRowIndexes : IndexSet(integer: table.clickedRow)
            parent.open(rows.map { notes[$0] })
        }

        func openSelected() {
            guard let table else { return }
            parent.open(table.selectedRowIndexes.map { notes[$0] })
        }

        /// The context menu acts on the clicked row, as the list's did.
        func menuNeedsUpdate(_ menu: NSMenu) {
            menu.removeAllItems()
            guard let table, table.clickedRow >= 0, table.clickedRow < notes.count else { return }
            let note = notes[table.clickedRow]
            menu.addItem(ClosureMenuItem(String(localized: "Open")) { [weak self] in self?.parent.open([note]) })
            menu.addItem(ClosureMenuItem(String(localized: "Show in Finder")) { [weak self] in self?.parent.reveal(note) })
        }
    }
}

/// Return opens the selected notes, as it did in the list.
private final class NotesTableView: NSTableView {
    var onReturn: () -> Void = {}

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 36 || event.keyCode == 76, !selectedRowIndexes.isEmpty,
           event.modifierFlags.intersection(.deviceIndependentFlagsMask).isEmpty {
            onReturn()
        } else {
            super.keyDown(with: event)
        }
    }
}

/// A note's title (up to two lines) above its date, as the list's row showed them.
private final class NoteCell: NSTableCellView {
    private let title = NSTextField(wrappingLabelWithString: "")
    private let date = NSTextField(labelWithString: "")

    init() {
        super.init(frame: .zero)
        title.maximumNumberOfLines = 2
        title.lineBreakMode = .byTruncatingTail
        title.cell?.truncatesLastVisibleLine = true
        title.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        date.font = .preferredFont(forTextStyle: .callout)
        date.textColor = .secondaryLabelColor
        date.lineBreakMode = .byTruncatingTail
        let stack = NSStackView(views: [title, date])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 3
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
            stack.topAnchor.constraint(equalTo: topAnchor, constant: 6),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -6),
        ])
        textField = title
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func show(_ note: VoiceNote.Listed) {
        title.stringValue = note.title
        date.stringValue = note.date.formatted(date: .complete, time: .shortened)
        setAccessibilityLabel("\(note.title), \(date.stringValue)")
    }
}

/// A menu item that runs a closure.
private final class ClosureMenuItem: NSMenuItem {
    private let run: () -> Void

    init(_ title: String, run: @escaping () -> Void) {
        self.run = run
        super.init(title: title, action: #selector(runClosure), keyEquivalent: "")
        target = self
    }

    required init(coder: NSCoder) { fatalError("init(coder:) is not used") }

    @objc private func runClosure() { run() }
}
