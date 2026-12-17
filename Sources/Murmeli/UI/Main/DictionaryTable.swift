import AppKit
import MurmeliKit
import SwiftUI

/// What the Dictionary's table shows (#198, D-105).
enum DictionaryKind: String, CaseIterable, Identifiable {
    case words, replacements, snippets
    var id: String { rawValue }

    var title: LocalizedStringKey {
        switch self {
        case .words: return "Words"
        case .replacements: return "Replacements"
        case .snippets: return "Snippets"
        }
    }

    /// The fields edited in place, in their columns' order.
    var fieldCount: Int { self == .words ? 1 : 2 }

    /// The entry the typed fields make.
    func entry(from fields: [String]) -> DictionaryEntry {
        switch self {
        case .words: return .term(fields[0])
        case .replacements:
            return .replacement(DictionaryReplacement(pattern: fields[0], replacement: UserDictionary.unescape(fields[1])))
        case .snippets: return .snippet(DictionarySnippet(trigger: fields[0], text: fields[1]))
        }
    }

    /// The fields as they are edited: a replacement's line breaks as `\n`.
    static func fields(of entry: DictionaryEntry) -> [String] {
        switch entry {
        case .term(let term): return [term]
        case .replacement(let rule): return [rule.pattern, UserDictionary.escape(rule.replacement)]
        case .snippet(let snippet): return [snippet.trigger, snippet.text]
        }
    }
}

/// One row of the Dictionary's table.
struct DictionaryTableRow: Equatable {
    let entry: DictionaryEntry
    let count: Int
    let lastUsed: Date?
    /// Added from your corrections (#77, D-41): shows the badge.
    let added: Bool
    var fields: [String] { DictionaryKind.fields(of: entry) }
}

/// The Dictionary as one AppKit table (#198, D-105), with its own delegate as `NotesTable` (D-67): 40 pt rows with
/// hairlines, no border or alternating rows, sortable columns, several rows selected, editing in place, Delete. SwiftUI's `Table` makes AppKit warn about a reentrant operation from about 400 rows.
struct DictionaryTable: NSViewRepresentable {
    let kind: DictionaryKind
    let rows: [DictionaryTableRow]
    /// Bumped by Add word: a new row at the top.
    let addRequests: Int
    /// An entry to select and scroll to once it shows (after an add or a change).
    let reveal: DictionaryEntry?
    let isEditable: Bool
    /// Saves an entry, new (`old` nil) or changed, and returns nil or why it can't be.
    let save: (_ old: DictionaryEntry?, _ new: DictionaryEntry) -> String?
    /// Deletes entries, with Undo (#216, D-114).
    let delete: ([DictionaryEntry]) -> Void
    /// Puts what the entries write on the clipboard.
    let copy: ([DictionaryEntry]) -> Void
    /// The new row went (saved or dropped), so the pane may show its empty state again.
    var draftEnded: () -> Void = {}

    static let rowHeight: CGFloat = 40
    /// How far in from the table's edge its text starts.
    static let textInset: CGFloat = 12

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let table = DictionaryTableView()
        table.style = .plain
        table.rowHeight = Self.rowHeight
        table.usesAlternatingRowBackgroundColors = false
        table.backgroundColor = .look(.surfaceContent)
        // The rows draw the line under them: macOS's grid would go on below the last one.
        table.gridStyleMask = []
        let header = LookHeaderView(frame: NSRect(x: 0, y: 0, width: 100, height: LookHeaderView.height))
        header.textInset = Self.textInset
        table.headerView = header
        table.intercellSpacing = NSSize(width: 12, height: 0)
        table.allowsMultipleSelection = true
        table.allowsColumnReordering = false
        table.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle
        table.dataSource = context.coordinator
        table.delegate = context.coordinator
        table.target = context.coordinator
        table.doubleAction = #selector(Coordinator.doubleClicked)
        table.onReturn = { [weak coordinator = context.coordinator] in coordinator?.editSelected() }
        table.onDelete = { [weak coordinator = context.coordinator] in coordinator?.deleteSelected() }
        table.onCopy = { [weak coordinator = context.coordinator] in coordinator?.copySelected() }
        table.rowActions = { [weak coordinator = context.coordinator] row in coordinator?.clickedActions(row: row) ?? [] }
        table.setAccessibilityLabel(String(localized: "Dictionary"))

        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .noBorder
        scroll.drawsBackground = false
        context.coordinator.table = table
        context.coordinator.update(from: self)
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.update(from: self)
    }

    static func dismantleNSView(_ scroll: NSScrollView, coordinator: Coordinator) {
        coordinator.closePopovers()
    }

    @MainActor
    final class Coordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate, NSTextFieldDelegate {
        var parent: DictionaryTable
        weak var table: DictionaryTableView?
        private var kind: DictionaryKind?
        private var rows: [DictionaryTableRow] = []
        /// The new row being typed, shown above the others, next to the button that added it; nil without one.
        private(set) var draft: [String]?
        private var addRequests: Int
        private var revealed: DictionaryEntry?
        private var staysAtClick = false
        /// The last row that ended its typing could not be saved.
        private var refused = false
        /// Rows that came while a field was edited, shown once editing ends.
        private var waiting: [DictionaryTableRow]?
        private var errorPopover: NSPopover?
        private var textPopover: NSPopover?
        /// While the shown list changes: an edit ending meanwhile saves nothing.
        private var switching = false

        init(_ parent: DictionaryTable) {
            self.parent = parent
            addRequests = parent.addRequests
        }

        var rowCount: Int { rows.count + (draft == nil ? 0 : 1) }

        /// Whether a row of the table is the new one.
        private func isDraft(_ row: Int) -> Bool { draft != nil && row == 0 }

        /// The entry a row of the table shows; nil for the new row and for none.
        private func entry(at row: Int) -> DictionaryTableRow? {
            let index = row - (draft == nil ? 0 : 1)
            return rows.indices.contains(index) ? rows[index] : nil
        }

        /// Where the entry at `index` is in the table.
        private func tableRow(_ index: Int) -> Int { index + (draft == nil ? 0 : 1) }

        /// The row whose field is being typed in, or -1. The field editor counts too, as the table doesn't always report
        /// an edit it didn't start itself.
        var editingRow: Int {
            guard let table else { return -1 }
            if table.editedRow >= 0 { return table.editedRow }
            if let editor = table.window?.firstResponder as? NSTextView, let field = editor.delegate as? NSTextField,
               field.isDescendant(of: table) {
                return table.row(for: field)
            }
            return -1
        }

        /// The column of the field being typed in, or -1.
        var editingColumn: Int {
            guard let table else { return -1 }
            if table.editedColumn >= 0 { return table.editedColumn }
            if let editor = table.window?.firstResponder as? NSTextView, let field = editor.delegate as? NSTextField,
               field.isDescendant(of: table) {
                return table.column(for: field)
            }
            return -1
        }

        // MARK: Updates

        func update(from parent: DictionaryTable) {
            self.parent = parent
            guard let table else { return }
            if kind != parent.kind {
                // An edit in the list shown so far ends first, without saving, while its rows are still here.
                switching = true
                if editingRow >= 0 { table.window?.makeFirstResponder(table) }
                textPopover?.close()
                closeError()
                switching = false
                kind = parent.kind
                draft = nil
                waiting = nil
                // No rows while the columns change, so no row of the old list is drawn in the new columns.
                rows = []
                table.reloadData()
                configureColumns(of: table, for: parent.kind)
                rows = sorted(parent.rows)
                table.reloadData()
            } else if parent.rows != rows || waiting != nil {
                let new = sorted(parent.rows)
                if editingRow >= 0 || textPopover?.isShown == true {
                    waiting = new
                } else if new != rows {
                    reload(new)
                }
            }
            // Only a new request adds: the pane resets its count when the list changes.
            if parent.addRequests > addRequests {
                DispatchQueue.main.async { [weak self] in self?.addRow() }
            }
            addRequests = parent.addRequests
            if let entry = parent.reveal, entry != revealed {
                revealed = entry
                DispatchQueue.main.async { [weak self] in self?.select(entry) }
            } else if parent.reveal == nil {
                revealed = nil
            }
        }

        /// Shows new rows, keeping the selection by entry.
        private func reload(_ new: [DictionaryTableRow]) {
            guard let table else { return }
            let selected = Set(table.selectedRowIndexes.compactMap { entry(at: $0)?.entry })
            rows = new
            waiting = nil
            table.reloadData()
            let keep = IndexSet(rows.indices.filter { selected.contains(rows[$0].entry) }.map(tableRow))
            table.selectRowIndexes(keep, byExtendingSelection: false)
        }

        func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
            let actions: ((LookRowView) -> [[RowAction]])? = isDraft(row) ? nil : { [weak self, weak tableView] view in
                guard let self, let tableView else { return [] }
                return self.actions(forRow: tableView.row(for: view))
            }
            // The ground from edge to edge, as before; the … button as far in as the text.
            return LookRowView.row(in: tableView, lineStart: DictionaryTable.textInset, lineEnd: DictionaryTable.textInset,
                                   moreInset: DictionaryTable.textInset, choose: { [weak self, weak tableView] view in
                if let tableView { self?.choose(tableView.row(for: view)) }
            }, actions: actions)
        }

        private func configureColumns(of table: NSTableView, for kind: DictionaryKind) {
            for column in table.tableColumns { table.removeTableColumn(column) }
            func add(_ id: String, _ title: String, width: CGFloat, min: CGFloat, max: CGFloat = 10_000,
                     sortable: Bool = true, trailing: Bool = false) {
                let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(id))
                column.title = title
                column.width = width
                column.minWidth = min
                column.maxWidth = max
                column.resizingMask = [.autoresizingMask, .userResizingMask]
                column.headerCell.font = .look(.caption)
                if trailing { column.headerCell.alignment = .right }
                if sortable {
                    column.sortDescriptorPrototype = NSSortDescriptor(key: id, ascending: true)
                }
                table.addTableColumn(column)
            }
            switch kind {
            case .words:
                add("field0", String(localized: "Word or name"), width: 320, min: 140)
            case .replacements:
                add("field0", String(localized: "When the model writes"), width: 180, min: 110)
                // Room for its placeholder in every language (#231, AC11): the columns start at their least.
                add("field1", String(localized: "Write instead"), width: 180, min: 140)
            case .snippets:
                add("field0", String(localized: "When you say"), width: 160, min: 100)
                add("field1", String(localized: "Murmeli pastes"), width: 280, min: 140, sortable: false)
            }
            if kind != .snippets {
                add("count", String(localized: "Used"), width: 76, min: 68, max: 110, trailing: true)
                // Wide enough for "13. Dez. 2026" and "13 déc. 2026" at the system font.
                add("lastUsed", String(localized: "Last used"), width: 132, min: 124, max: 170)
            }
            // The … button's place (`LookRowView`), empty without it, so no text moves when it shows.
            add(Self.moreColumn, "", width: LookRowView.moreRoom, min: LookRowView.moreRoom, max: LookRowView.moreRoom, sortable: false)
            table.sortDescriptors = []
            // The columns fill the table's width: the first takes the room the others leave, each of them at its least, as when
            // the table first shows. (`sizeToFit` widened every column in a wide window, and a narrower one then pushed the last
            // ones out of view and pressed the first to its least, cutting its placeholder, #231.)
            for column in table.tableColumns.dropFirst() { column.width = column.minWidth }
            if let first = table.tableColumns.first, let room = table.superview?.bounds.width, room > 0 {
                let others = table.tableColumns.dropFirst().reduce(0) { $0 + $1.width }
                    + table.intercellSpacing.width * CGFloat(table.numberOfColumns)
                first.width = max(first.minWidth, room - others)
            }
        }

        // MARK: Sorting

        func tableView(_ tableView: NSTableView, sortDescriptorsDidChange oldDescriptors: [NSSortDescriptor]) {
            // Not under a field being typed in or a snippet's open text: the rows move once it ends.
            if editingRow >= 0 || textPopover?.isShown == true {
                waiting = sorted(parent.rows)
            } else {
                reload(sorted(parent.rows))
            }
        }

        private func sorted(_ rows: [DictionaryTableRow]) -> [DictionaryTableRow] {
            guard let descriptor = table?.sortDescriptors.first, let key = descriptor.key else { return rows }
            let ascending = descriptor.ascending
            return rows.enumerated().sorted { a, b in
                let order: ComparisonResult
                switch key {
                case "count": order = a.element.count == b.element.count ? .orderedSame
                    : (a.element.count < b.element.count ? .orderedAscending : .orderedDescending)
                case "lastUsed":
                    let x = a.element.lastUsed ?? .distantPast, y = b.element.lastUsed ?? .distantPast
                    order = x == y ? .orderedSame : (x < y ? .orderedAscending : .orderedDescending)
                default:
                    let index = key == "field1" ? 1 : 0
                    order = a.element.fields[index].localizedStandardCompare(b.element.fields[index])
                }
                // The file's order among equals.
                if order == .orderedSame { return a.offset < b.offset }
                return ascending ? order == .orderedAscending : order == .orderedDescending
            }.map(\.element)
        }

        // MARK: Data

        func numberOfRows(in tableView: NSTableView) -> Int { rowCount }

        func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
            guard let id = tableColumn?.identifier.rawValue, let kind, id != Self.moreColumn else { return nil }
            let cell = tableView.makeView(withIdentifier: NSUserInterfaceItemIdentifier(id), owner: nil) as? DictionaryCell
                ?? DictionaryCell(identifier: id)
            let isDraft = isDraft(row)
            let entryRow = entry(at: row)
            var fields = entryRow?.fields ?? draft ?? []
            while fields.count < 2 { fields.append("") }
            switch id {
            case "field0", "field1":
                let index = id == "field1" ? 1 : 0
                if kind == .snippets, index == 1 {
                    cell.show(text: Self.firstLine(of: fields[1]), secondary: true, editable: false)
                } else if kind == .replacements, index == 1, let entryRow,
                          case .replacement(let rule) = entryRow.entry, rule.replacement.isEmpty || rule.isCommand {
                    // A rule that removes the words says so; line breaks and tabs as ↵ and ⇥, as before (#108).
                    let shown = rule.replacement.isEmpty ? String(localized: "removes the words")
                        : rule.replacement.map { $0 == "\t" ? "⇥" : "↵" }.joined()
                    cell.show(text: shown, secondary: rule.replacement.isEmpty, editable: false)
                    cell.field.delegate = self
                    cell.placeholder = nil
                } else {
                    // Editable only while an edit started by double-click or Return runs, so a click into a
                    // selected row starts none.
                    cell.show(text: fields[index], secondary: false, editable: false)
                    cell.field.delegate = self
                    cell.placeholder = isDraft ? Self.placeholder(for: kind, field: index) : nil
                }
                cell.isAdded = index == 0 && entryRow?.added == true
                if cell.isAdded { UIProbe.saw("dictionary.added", item: fields[0]) }
                if index == 0, let entryRow { UIProbe.saw("dictionary.row", item: entryRow.fields[0]) }
            case "count":
                let count = entryRow?.count ?? 0
                cell.show(text: entryRow == nil ? "" : count.formatted(), secondary: count == 0, editable: false)
                cell.field.alignment = .right
                cell.field.font = .monospacedDigitSystemFont(ofSize: DesignScale.body, weight: .regular)
            default:
                if let date = entryRow?.lastUsed {
                    cell.show(text: date.formatted(.dateTime.day().month(.abbreviated).year()), secondary: false, editable: false)
                } else {
                    cell.show(text: entryRow == nil ? "" : String(localized: "Never"), secondary: true, editable: false)
                }
            }
            return cell
        }

        static func firstLine(of text: String) -> String {
            let lines = text.split(whereSeparator: \.isNewline)
            let first = lines.first.map(String.init) ?? ""
            return lines.count > 1 ? first + " …" : first
        }

        static func placeholder(for kind: DictionaryKind, field: Int) -> String {
            switch (kind, field) {
            case (.words, _): return String(localized: "New word")
            case (.replacements, 0): return String(localized: "New replacement")
            case (.replacements, _): return String(localized: "Empty removes it")
            case (.snippets, _): return String(localized: "New snippet")
            }
        }

        // MARK: The rows' menu (#216, D-115)

        static let moreColumn = "more"

        /// What the menu on the clicked row offers; a click on a row that isn't chosen chooses it first.
        func clickedActions(row: Int) -> [[RowAction]] {
            guard let target = entry(at: row)?.entry else { return [] }
            choose(target)
            return actions(for: target)
        }

        /// Chooses a row unless it is one of those chosen.
        func choose(_ row: Int) {
            if let target = entry(at: row)?.entry { choose(target) }
        }

        /// Chooses an entry's row unless it is one of those chosen. A field being typed in ends first, which can take the new
        /// row away and move every row up, so the entry is looked for after that, never kept as a row number.
        private func choose(_ target: DictionaryEntry) {
            guard let table else { return }
            if editingRow >= 0 { table.window?.makeFirstResponder(table) }
            guard let row = row(of: target) else { return }
            if !table.selectedRowIndexes.contains(row) { table.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false) }
        }

        /// Where an entry is in the table now.
        private func row(of target: DictionaryEntry) -> Int? {
            rows.firstIndex { $0.entry == target }.map(tableRow)
        }

        /// For one row or, when it is one of several chosen, for all of them. Only looks, since VoiceOver asks for it too; an
        /// action chooses the row's entry when it runs.
        func actions(forRow row: Int) -> [[RowAction]] {
            guard let target = entry(at: row)?.entry else { return [] }
            return actions(for: target)
        }

        private func actions(for target: DictionaryEntry) -> [[RowAction]] {
            guard let table, let row = row(of: target) else { return [] }
            let count = table.selectedRowIndexes.contains(row) ? selectedEntries.count : 1, canEdit = parent.isEditable
            // A replacement that removes words writes nothing, so there is nothing to copy.
            let copies = count == 1 ? !target.written.isEmpty : selectedEntries.contains { !$0.written.isEmpty }
            func act(_ run: @escaping (Coordinator) -> Void) -> () -> Void {
                { [weak self] in
                    guard let self else { return }
                    self.choose(target)
                    run(self)
                }
            }
            return [[
                RowAction(title: String(localized: "Edit"), key: .edit, isOff: !canEdit || count > 1, run: act { $0.editSelected() }),
                RowAction(title: String(localized: "Copy"), key: .copy, isOff: !copies, run: act { $0.copySelected() }),
            ], [
                RowAction(title: deleteTitle(count), key: .delete, isOff: !canEdit, isDestructive: true, run: act { $0.deleteSelected() }),
            ]]
        }

        private func deleteTitle(_ count: Int) -> String {
            guard count > 1 else { return String(localized: "Delete") }
            switch kind {
            case .replacements: return String(localized: "Delete \(count) replacements")
            case .snippets: return String(localized: "Delete \(count) snippets")
            default: return String(localized: "Delete \(count) words")
            }
        }

        /// The chosen entries, from top to bottom.
        private var selectedEntries: [DictionaryEntry] { table?.selectedRowIndexes.compactMap { entry(at: $0)?.entry } ?? [] }

        func copySelected() {
            let chosen = selectedEntries
            if !chosen.isEmpty { parent.copy(chosen) }
        }

        // MARK: Adding and editing

        /// Add word: an empty row at the top, its first field focused.
        func addRow() {
            guard let table, let kind, parent.isEditable else { return }
            textPopover?.close()
            refused = false
            if editingRow >= 0 { table.window?.makeFirstResponder(table) }
            // A row that can't be saved keeps what was typed and the keyboard; the new one waits for the next click.
            guard !refused else { return }
            if let pending = waiting, editingRow < 0 { reload(pending) }
            if draft == nil {
                draft = Array(repeating: "", count: kind.fieldCount)
                table.insertRows(at: IndexSet(integer: 0), withAnimation: [])
            }
            let row = 0
            table.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
            table.scrollRowToVisible(row)
            // Once the scrolled row is laid out: a row far from the visible ones has no cell to edit yet.
            DispatchQueue.main.async { [weak self] in self?.beginEditing(row: row, column: 0, select: true) }
            UIProbe.saw("dictionary.newRow", item: "\(row)")
        }

        /// Makes the cell's field editable and starts editing it.
        private func beginEditing(row: Int, column: Int, select: Bool) {
            guard let table, row < table.numberOfRows, column < table.numberOfColumns else { return }
            let cell = table.view(atColumn: column, row: row, makeIfNecessary: true) as? DictionaryCell
            // A rule's right side is edited as written in the file: `\n`, `\t`, or empty.
            if let kind, kind == .replacements, column == 1, let shown = entry(at: row) {
                cell?.field.stringValue = shown.fields[1]
                cell?.field.textColor = .look(.textPrimary)
            }
            cell?.field.isEditable = true
            cell?.field.isSelectable = true
            table.editColumn(column, row: row, with: nil, select: select)
        }

        /// Delete: the selected rows go in one write.
        func deleteSelected() {
            guard table != nil, parent.isEditable, editingRow < 0 else { return }
            let entries = selectedEntries
            guard !entries.isEmpty else { return }
            // Off this call, so the table is never changed from inside its own menu.
            DispatchQueue.main.async { [weak self] in self?.parent.delete(entries) }
        }

        func closePopovers() {
            textPopover?.close()
            textPopover = nil
            closeError()
        }

        @objc func doubleClicked() {
            guard let table, table.clickedRow >= 0 else { return }
            let column = max(0, table.clickedColumn)
            edit(row: table.clickedRow, column: column)
        }

        /// Return on a selected row edits it in place.
        func editSelected() {
            guard let table, table.selectedRowIndexes.count == 1, let row = table.selectedRowIndexes.first else { return }
            edit(row: row, column: 0)
        }

        private func edit(row: Int, column: Int) {
            guard let table, let kind, parent.isEditable, row < rowCount else { return }
            // A snippet's text is edited in a popover at the row (decision on #198).
            if kind == .snippets, column == 1 {
                showTextEditor(row: row)
                return
            }
            let editable = column < kind.fieldCount ? column : 0
            table.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
            beginEditing(row: row, column: editable, select: true)
        }

        /// The typed fields of a row: the field editor's text for the field being edited, the cells' for the others.
        private func typedFields(row: Int) -> [String] {
            guard let table, let kind else { return [] }
            return (0..<kind.fieldCount).map { index in
                if kind == .snippets, index == 1 {
                    let fields = entry(at: row)?.fields ?? draft ?? []
                    return fields.count > 1 ? fields[1] : ""
                }
                let cell = table.view(atColumn: index, row: row, makeIfNecessary: false) as? DictionaryCell
                return cell?.field.stringValue ?? ""
            }
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            guard selector == #selector(NSResponder.cancelOperation(_:)), let table else { return false }
            // Esc: the row as it was; a new row goes.
            let row = table.row(for: control)
            control.abortEditing()
            (control as? NSTextField)?.isEditable = false
            (control as? NSTextField)?.isSelectable = false
            closeError()
            if isDraft(row) {
                dropDraft()
            } else if row >= 0 {
                table.reloadData(forRowIndexes: IndexSet(integer: row), columnIndexes: IndexSet(0..<table.numberOfColumns))
            }
            table.window?.makeFirstResponder(table)
            showWaiting()
            return true
        }

        func controlTextDidEndEditing(_ notification: Notification) {
            guard let table, let kind, let field = notification.object as? NSTextField else { return }
            let row = table.row(for: field)
            let column = table.column(for: field)
            field.isEditable = false
            field.isSelectable = false
            guard !switching, row >= 0, row < rowCount, column >= 0, column < kind.fieldCount else { showWaiting(); return }
            let movement = (notification.userInfo?["NSTextMovement"] as? Int).flatMap(NSTextMovement.init(rawValue:))
            let isDraft = isDraft(row)
            if isDraft { draft?[column] = field.stringValue }
            // Tab goes on to a replacement's second field, or to a new snippet's text, before saving.
            if movement == .tab, column + 1 < kind.fieldCount {
                DispatchQueue.main.async { [weak self] in self?.edit(row: row, column: column + 1) }
                return
            }
            if movement == .backtab, column > 0 {
                DispatchQueue.main.async { [weak self] in self?.edit(row: row, column: column - 1) }
                return
            }
            // A new replacement saved from its first field would silently remove that word from every dictation:
            // Return goes on to "Write instead" first, where leaving it empty is a choice.
            if kind == .replacements, isDraft, column == 0, movement != .cancel,
               !(draft?[0].trimmingCharacters(in: .whitespaces).isEmpty ?? true) {
                DispatchQueue.main.async { [weak self] in self?.edit(row: row, column: 1) }
                return
            }
            if kind == .snippets, isDraft, !(draft?[0].trimmingCharacters(in: .whitespaces).isEmpty ?? true),
               draft?[1].isEmpty ?? true {
                DispatchQueue.main.async { [weak self] in self?.showTextEditor(row: row) }
                return
            }
            // Return in the new row saves it and opens the next one, so several words go in without the pointer.
            commit(row: row, fields: typedFields(row: row), column: column, opensNext: isDraft && movement == .return)
        }

        /// Saves a row; a refused one keeps what was typed and says why at the row (AC8).
        @discardableResult
        private func commit(row: Int, fields: [String], column: Int, opensNext: Bool = false) -> Bool {
            guard let kind else { return false }
            let isDraft = isDraft(row)
            if isDraft, fields.allSatisfy({ $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) {
                dropDraft()
                showWaiting()
                return true
            }
            let old = entry(at: row)?.entry
            let new = kind.entry(from: fields)
            if let old, DictionaryKind.fields(of: old) == fields {
                showWaiting()
                return true
            }
            if let reason = parent.save(old, new) {
                refused = true
                if isDraft { draft = fields }
                showError(reason, row: row, column: column)
                DispatchQueue.main.async { [weak self] in
                    guard let self, let table = self.table, row < self.rowCount else { return }
                    if kind == .snippets, column == 1 { return }
                    _ = table
                    self.beginEditing(row: row, column: min(column, kind.fieldCount - 1), select: false)
                }
                return false
            }
            closeError()
            // A saved entry is chosen, unless a click into another row ended the typing: then that row stays chosen.
            let window = table?.window as? PagedWindow
            staysAtClick = false
            window?.afterClick { [weak self] in
                guard let chosen = self?.table?.selectedRowIndexes else { return }
                self?.staysAtClick = !chosen.isEmpty && !chosen.contains(row)
            }
            if isDraft {
                removeDraft { coordinator in
                    if opensNext {
                        DispatchQueue.main.async { [weak coordinator] in coordinator?.addRow() }
                    } else {
                        coordinator.parent.draftEnded()
                        coordinator.showWaiting()
                    }
                }
                return true
            }
            showWaiting()
            return true
        }

        private func dropDraft() { removeDraft { $0.parent.draftEnded() } }

        /// Takes the new row away. A click into another row ends the typing before the table looks which row was clicked, so then
        /// the rows move up only after it.
        private func removeDraft(_ done: @escaping (Coordinator) -> Void) {
            let remove = { [weak self] in
                guard let self, let table = self.table, self.draft != nil else { return }
                let chosen = table.selectedRowIndexes.filter { $0 > 0 }.map { $0 - 1 }
                self.draft = nil
                table.removeRows(at: IndexSet(integer: 0), withAnimation: [])
                // Chosen anew: macOS moves the selection along but keeps the old row number in `selectedRow`.
                table.deselectAll(nil)
                table.selectRowIndexes(IndexSet(chosen), byExtendingSelection: false)
                done(self)
            }
            if let window = table?.window as? PagedWindow { window.afterClick(remove) } else { remove() }
        }

        private func showWaiting() {
            guard let pending = waiting else { return }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.table != nil, self.editingRow < 0, self.textPopover?.isShown != true,
                      let pending = self.waiting else { return }
                self.reload(pending)
            }
            _ = pending
        }

        private func select(_ entry: DictionaryEntry) {
            // Not while the next new row waits for its word at the top.
            guard !staysAtClick, let table, draft == nil, let index = rows.firstIndex(where: { $0.entry == entry }) else { return }
            table.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)
            table.scrollRowToVisible(index)
        }

        // MARK: Popovers

        private func showError(_ text: String, row: Int, column: Int) {
            guard let table, row < table.numberOfRows else { return }
            closeError()
            let label = NSTextField(wrappingLabelWithString: text)
            label.preferredMaxLayoutWidth = 260
            label.textColor = .look(.textPrimary)
            label.font = .look(.help)
            let controller = NSViewController()
            let container = NSView()
            label.translatesAutoresizingMaskIntoConstraints = false
            container.addSubview(label)
            NSLayoutConstraint.activate([
                label.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 12),
                label.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -12),
                label.topAnchor.constraint(equalTo: container.topAnchor, constant: 10),
                label.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -10),
                label.widthAnchor.constraint(lessThanOrEqualToConstant: 260),
            ])
            controller.view = container
            let popover = NSPopover()
            popover.contentViewController = controller
            popover.behavior = .semitransient
            popover.show(relativeTo: table.frameOfCell(atColumn: max(0, column), row: row), of: table, preferredEdge: .maxY)
            errorPopover = popover
            UIProbe.saw("dictionary.error", item: text)
            NSAccessibility.post(element: table, notification: .announcementRequested,
                                 userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.high.rawValue])
        }

        private func closeError() {
            errorPopover?.close()
            errorPopover = nil
        }

        /// A snippet's text in a popover at the row, with Cancel and Save (decision on #198).
        private func showTextEditor(row: Int) {
            guard let table, row < rowCount else { return }
            textPopover?.close()
            let isDraft = isDraft(row)
            let fields = entry(at: row)?.fields ?? draft ?? ["", ""]
            let phrase = fields[0], text = fields[1]
            // The entry, not its row: rows may move while the popover is open.
            let old = entry(at: row)?.entry
            let popover = NSPopover()
            popover.behavior = .applicationDefined
            let editor = SnippetTextEditor(text: text, save: { [weak self, weak popover] typed in
                guard let self else { return nil }
                if isDraft { self.draft?[1] = typed }
                let fields = [phrase, typed]
                let kind = DictionaryKind.snippets
                if let reason = self.parent.save(old, kind.entry(from: fields)) { return reason }
                popover?.close()
                if isDraft, self.draft != nil {
                    self.draft = nil
                    self.table?.removeRows(at: IndexSet(integer: 0), withAnimation: [])
                    self.parent.draftEnded()
                }
                self.showWaiting()
                return nil
            }, cancel: { [weak self, weak popover] in
                popover?.close()
                guard let self else { return }
                if isDraft, (self.draft?[1] ?? "").isEmpty { self.dropDraft() }
                self.showWaiting()
            })
            popover.contentViewController = NSHostingController(rootView: editor)
            popover.show(relativeTo: table.rect(ofRow: row), of: table, preferredEdge: .maxY)
            textPopover = popover
        }
    }
}

/// Return edits the selected row; Delete removes the selected rows, ⌘C copies them.
final class DictionaryTableView: RowMenuTableView {
    var onReturn: () -> Void = {}
    var onDelete: () -> Void = {}
    var onCopy: () -> Void = {}

    override func keyDown(with event: NSEvent) {
        let plain = event.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting([.numericPad, .function]).isEmpty
        if plain, event.keyCode == 36 || event.keyCode == 76, !selectedRowIndexes.isEmpty {
            onReturn()
        } else if plain, event.keyCode == 51 || event.keyCode == 117, !selectedRowIndexes.isEmpty {
            onDelete()
        } else {
            super.keyDown(with: event)
        }
    }

    /// Edit → Delete too.
    @objc func delete(_ sender: Any?) { onDelete() }
    @objc func copy(_ sender: Any?) { onCopy() }

    override func validateUserInterfaceItem(_ item: NSValidatedUserInterfaceItem) -> Bool {
        if item.action == #selector(delete(_:)) || item.action == #selector(copy(_:)) { return !selectedRowIndexes.isEmpty }
        return super.validateUserInterfaceItem(item)
    }
}

/// "From your corrections" beside a word, a quiet pill (#214, D-110).
private final class CorrectionBadge: NSView {
    private let label = NSTextField(labelWithString: String(localized: "From your corrections"))

    init() {
        super.init(frame: .zero)
        label.font = .look(.caption)
        label.textColor = .look(.textSecondary)
        label.lineBreakMode = .byTruncatingTail
        // In a narrow column the badge is cut before the word is.
        label.setContentCompressionResistancePriority(.init(200), for: .horizontal)
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        toolTip = label.stringValue
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
            heightAnchor.constraint(equalToConstant: 20),
            widthAnchor.constraint(greaterThanOrEqualToConstant: 44),
        ])
        setContentHuggingPriority(.required, for: .horizontal)
        label.setContentHuggingPriority(.required, for: .horizontal)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.look(.fillControl).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: DesignScale.innerRadius, yRadius: DesignScale.innerRadius).fill()
    }
}

/// A cell: one text field, cut with an ellipsis, and for words from corrections their badge.
final class DictionaryCell: NSTableCellView {
    let field = RowField(string: "")
    private let mark = CorrectionBadge()
    /// The design system's field behind the text while it is edited (#231, D-125).
    let ground = RowFieldGround()
    var isAdded = false { didSet { mark.isHidden = !isAdded } }
    /// What an empty new row's field asks for, in the secondary text color (macOS draws a prompt lighter than text may be).
    var placeholder: String? {
        didSet {
            let style = NSMutableParagraphStyle()
            style.lineBreakMode = .byTruncatingTail
            field.placeholderAttributedString = placeholder.map {
                NSAttributedString(string: $0, attributes: [.foregroundColor: NSColor.look(.textSecondary), .font: NSFont.look(.body),
                                                            .paragraphStyle: style])
            }
        }
    }

    init(identifier: String) {
        super.init(frame: .zero)
        self.identifier = NSUserInterfaceItemIdentifier(identifier)
        field.isBordered = false
        field.drawsBackground = false
        field.isEditable = false
        field.lineBreakMode = .byTruncatingTail
        field.cell?.truncatesLastVisibleLine = true
        field.usesSingleLineMode = true
        // The ground's ring instead of macOS's (#231).
        field.focusRingType = .none
        field.setContentCompressionResistancePriority(.init(220), for: .horizontal)
        field.setContentHuggingPriority(.init(1), for: .horizontal)
        let stack = NSStackView(views: [field, mark])
        stack.orientation = .horizontal
        stack.spacing = 4
        stack.translatesAutoresizingMaskIntoConstraints = false
        ground.translatesAutoresizingMaskIntoConstraints = false
        ground.isHidden = true
        addSubview(ground)
        addSubview(stack)
        // Shown exactly while the field can be edited: from `beginEditing` until Return, Tab, Esc or a refused entry ends it.
        field.editableChanged = { [weak self] editable in self?.ground.isHidden = !editable }
        let out = RowFieldGround.padding + RowFieldGround.ring
        NSLayoutConstraint.activate([
            // 8 pt before the text and after it, then the ring: in the first column its edge meets the table's, and the text
            // stays where it is (#231, AC3).
            ground.leadingAnchor.constraint(equalTo: field.leadingAnchor, constant: -out),
            ground.trailingAnchor.constraint(equalTo: field.trailingAnchor, constant: out),
            ground.centerYAnchor.constraint(equalTo: centerYAnchor),
            ground.heightAnchor.constraint(equalToConstant: DesignScale.controlHeight + 2 * RowFieldGround.ring),
            // With half the space between the columns, `DictionaryTable.textInset`: the text itself, not the field's edge, is
            // what Auto Layout lines up.
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
        textField = field
        mark.isHidden = true
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func show(text: String, secondary: Bool, editable: Bool) {
        field.stringValue = text
        field.textColor = .look(secondary ? .textSecondary : .textPrimary)
        field.isEditable = editable
        // Not selectable either: a click into a selected row's text would take the keys Return and Delete.
        field.isSelectable = editable
        field.alignment = .natural
        field.font = .look(.body)
        field.toolTip = text.count > 40 ? text : nil
    }

}

/// A snippet's text, several lines, in a popover at its row (#198).
struct SnippetTextEditor: View {
    @State var text: String
    /// Saves and returns nil, or why it can't be.
    let save: (String) -> String?
    let cancel: () -> Void
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: DesignScale.s) {
            Text("Murmeli pastes").font(.look(.section))
            TextEditor(text: $text)
                .font(.look(.body))
                .frame(width: 320, height: 110)
                .scrollContentBackground(.hidden)
                .padding(DesignScale.xs)
                .background(.look(.fillControl), in: RoundedRectangle(cornerRadius: DesignScale.controlRadius, style: .continuous))
                .systemControlRing(always: true)
                .uiProbe("dictionary.snippetText")
            Text("Several lines are fine. {date} and {time} become today\u{2019}s date and the time when it is pasted.")
                .font(.look(.help))
                .foregroundStyle(.look(.textSecondary))
                .fixedSize(horizontal: false, vertical: true)
            if let error {
                Text(error).font(.look(.help)).foregroundStyle(.look(.danger)).fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel, action: cancel)
                    .keyboardShortcut(.cancelAction)
                Button("Save") { error = save(text) }
                    .buttonStyle(.look(.main))
                    .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(DesignScale.l)
        .frame(width: 352)
        .murmeliLook()
    }
}
