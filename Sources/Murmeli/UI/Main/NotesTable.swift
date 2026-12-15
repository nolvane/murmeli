import AppKit
import MurmeliKit
import SwiftUI

/// The notes list as an AppKit table with its own delegate (#135, D-67). SwiftUI's `List` and `Table` make AppKit warn
/// about a reentrant table operation from about 400 rows, which a later macOS turns into an assert; this table keeps
/// the list's selection, keyboard, type-to-select and VoiceOver, because they are the table's own.
struct NotesTable: NSViewRepresentable {
    let notes: [VoiceNote.Listed]
    /// The first line and start of each note's text, by file name; the file name's title until it is read (#199).
    var heads: [String: NotesList.Head] = [:]
    @Binding var selection: Set<String>
    let open: ([VoiceNote.Listed]) -> Void
    let reveal: (VoiceNote.Listed) -> Void
    /// Delete and the context menu's Move to Trash (#199, AC6).
    var delete: ([VoiceNote.Listed]) -> Void = { _ in }
    /// Bumped when the list should take the keyboard (after a delete).
    var focusRequests = 0
    /// Notes are beneath the header above the table, or not.
    var scrolled: (Bool) -> Void = { _ in }

    /// A row's ground starts 12 pt before its text, which lines up with the page's name.
    static let groundInset = DesignScale.pageMargin - DesignScale.m

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let table = NotesTableView()
        table.headerView = nil
        table.style = .plain
        table.intercellSpacing = .zero
        table.usesAutomaticRowHeights = true
        table.allowsMultipleSelection = true
        table.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        let column = NSTableColumn(identifier: Coordinator.column)
        column.resizingMask = .autoresizingMask
        table.addTableColumn(column)
        table.backgroundColor = .look(.surfaceContent)
        table.dataSource = context.coordinator
        table.delegate = context.coordinator
        table.target = context.coordinator
        table.doubleAction = #selector(Coordinator.openClicked)
        table.onReturn = { [weak coordinator = context.coordinator] in coordinator?.openSelected() }
        table.onDelete = { [weak coordinator = context.coordinator] in coordinator?.deleteSelected() }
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
        context.coordinator.observer.changed = scrolled
        context.coordinator.observer.watch(scroll)
        context.coordinator.reload(notes, heads: heads)
        return scroll
    }

    static func dismantleNSView(_ scroll: NSScrollView, coordinator: Coordinator) {
        coordinator.observer.stop()
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        let focuses = focusRequests > context.coordinator.parent.focusRequests
        context.coordinator.parent = self
        context.coordinator.reload(notes, heads: heads)
        if focuses, let table = context.coordinator.table {
            DispatchQueue.main.async { table.window?.makeFirstResponder(table) }
        }
    }

    @MainActor
    final class Coordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate, NSMenuDelegate {
        static let column = NSUserInterfaceItemIdentifier("note")
        private static let cell = NSUserInterfaceItemIdentifier("note.cell")

        var parent: NotesTable
        weak var table: NSTableView?
        let observer = ScrollObserver()
        private var notes: [VoiceNote.Listed] = []
        private var heads: [String: NotesList.Head] = [:]
        private var updatingSelection = false
        /// The table's own selection while it waits to reach SwiftUI; the table is not reset to an older one meanwhile.
        private var pendingFromTable: Set<String>?

        init(_ parent: NotesTable) { self.parent = parent }

        /// Reloads only when the notes changed, keeping the selection by file name.
        func reload(_ new: [VoiceNote.Listed], heads newHeads: [String: NotesList.Head]) {
            guard let table else { return }
            if new != notes {
                notes = new
                heads = newHeads
                table.reloadData()
            } else if newHeads != heads {
                // Only the rows whose text changed are drawn again.
                let changed = IndexSet(notes.indices.filter { heads[notes[$0].fileName] != newHeads[notes[$0].fileName] })
                heads = newHeads
                table.reloadData(forRowIndexes: changed, columnIndexes: IndexSet(integer: 0))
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

        func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
            LookRowView.row(in: tableView, left: NotesTable.groundInset, right: DesignScale.xs,
                            lineStart: DesignScale.pageMargin, lineEnd: DesignScale.l)
        }

        func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
            let view = tableView.makeView(withIdentifier: Self.cell, owner: nil) as? NoteCell ?? NoteCell()
            view.identifier = Self.cell
            view.show(notes[row], head: heads[notes[row].fileName])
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

        func deleteSelected() {
            guard let table, !table.selectedRowIndexes.isEmpty else { return }
            let chosen = table.selectedRowIndexes.filter { $0 < notes.count }.map { notes[$0] }
            // After this delegate call, so the table is never changed from inside one.
            DispatchQueue.main.async { [weak self] in self?.parent.delete(chosen) }
        }

        /// The context menu acts on the clicked row, as the list's did.
        func menuNeedsUpdate(_ menu: NSMenu) {
            menu.removeAllItems()
            guard let table, table.clickedRow >= 0, table.clickedRow < notes.count else { return }
            let note = notes[table.clickedRow]
            menu.addItem(ClosureMenuItem(String(localized: "Open")) { [weak self] in self?.parent.open([note]) })
            menu.addItem(ClosureMenuItem(String(localized: "Show in Finder")) { [weak self] in self?.parent.reveal(note) })
            menu.addItem(.separator())
            menu.addItem(ClosureMenuItem(String(localized: "Move to Trash")) { [weak self] in
                guard let self, let table = self.table else { return }
                let rows = table.selectedRowIndexes.contains(table.clickedRow)
                    ? table.selectedRowIndexes : IndexSet(integer: table.clickedRow)
                self.parent.delete(rows.filter { $0 < self.notes.count }.map { self.notes[$0] })
            })
        }
    }
}

/// Return opens the selected notes, as it did in the list; Delete moves them to the Trash (#199).
final class NotesTableView: NSTableView {
    var onReturn: () -> Void = {}
    var onDelete: () -> Void = {}

    override func keyDown(with event: NSEvent) {
        let plain = event.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting([.numericPad, .function]).isEmpty
        if event.keyCode == 36 || event.keyCode == 76, !selectedRowIndexes.isEmpty, plain {
            onReturn()
        } else if event.keyCode == 51 || event.keyCode == 117, !selectedRowIndexes.isEmpty, plain {
            onDelete()
        } else {
            super.keyDown(with: event)
        }
    }

    /// Edit → Delete too.
    @objc func delete(_ sender: Any?) { onDelete() }
}

/// A note's title on one line, its date and the start of its text on the second (#199, AC4).
private final class NoteCell: NSTableCellView {
    private let title = NSTextField(labelWithString: "")
    private let date = NSTextField(labelWithString: "")

    init() {
        super.init(frame: .zero)
        title.font = .look(.rowLabel)
        title.textColor = .look(.textPrimary)
        title.lineBreakMode = .byTruncatingTail
        title.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        date.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        date.font = .look(.help)
        date.textColor = .look(.textSecondary)
        date.lineBreakMode = .byTruncatingTail
        let stack = NSStackView(views: [title, date])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 3
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: DesignScale.pageMargin),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -DesignScale.l),
            stack.topAnchor.constraint(equalTo: topAnchor, constant: 10),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -11),
        ])
        textField = title
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func show(_ note: VoiceNote.Listed, head: NotesList.Head?) {
        var name = head?.title ?? note.title
        if name == VoiceNote.defaultTitle { name = String(localized: "Note") }
        title.stringValue = name
        let when = note.date.formatted(date: .abbreviated, time: .shortened)
        let preview = head?.preview ?? ""
        date.stringValue = preview.isEmpty ? when : "\(when)  \(preview)"
        setAccessibilityLabel("\(name), \(when). \(preview)")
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
