import AppKit
import MurmeliKit
import SwiftUI

/// The note shown next to the list (#147, D-79): formatted from its Markdown, or its Markdown in an editor, or a new
/// note being written. A note's text is read only for the note you select and is never logged; saving writes its file.
@MainActor
final class NoteDetailModel: ObservableObject {
    enum Content: Equatable {
        case none
        case several(Int)
        case loading
        case shown(Loaded)
        case unreadable
        case gone
    }

    struct Loaded: Equatable {
        let url: URL
        let text: String
        let modified: Date?
    }

    /// Answers to the questions an edit can raise; `demo check` answers them without a dialog.
    enum LeaveAnswer { case save, discard, cancel }
    enum ConflictAnswer { case keepTheirs, overwrite, cancel }

    @Published private(set) var content: Content = .none
    /// The formatted note, made off the main thread.
    @Published private(set) var formatted: NSAttributedString?
    @Published private(set) var editing = false
    /// A note not saved yet: Save creates its file.
    @Published private(set) var isNew = false
    @Published var draft = ""
    @Published private(set) var saveError: String?

    private let noteStore: NoteStore
    private var original = ""
    private var generation = 0
    var askToLeave: () -> LeaveAnswer = NoteDetailModel.askToLeaveWithAlert
    var askAboutConflict: () -> ConflictAnswer = NoteDetailModel.askAboutConflictWithAlert
    /// A note saved here, so the list selects it once it lists again.
    var onSaved: (URL) -> Void = { _ in }

    init(noteStore: NoteStore) {
        self.noteStore = noteStore
    }

    var hasUnsavedChanges: Bool { editing && draft != original }

    var shownURL: URL? {
        if case let .shown(loaded) = content { return loaded.url }
        return nil
    }

    var canEdit: Bool {
        if case .shown = content { return !editing }
        return false
    }

    // MARK: Showing

    /// Shows what is selected: one note's content, a count, or nothing. Reads off the main thread (D-31).
    func show(_ urls: [URL]) {
        generation += 1
        editing = false
        isNew = false
        saveError = nil
        formatted = nil
        switch urls.count {
        case 0: content = .none
        case 1: load(urls[0])
        default: content = .several(urls.count)
        }
    }

    private func load(_ url: URL) {
        let current = generation
        content = .loading
        Task.detached {
            let result = Self.read(url)
            // Made here, handed to the main thread once and never changed again.
            let formatted = Unchecked(value: result.map { NoteRenderer.attributed($0.text) })
            await MainActor.run { [weak self] in
                guard let self, current == self.generation else { return }
                switch result {
                case let .some(loaded): self.content = .shown(loaded); self.formatted = formatted.value
                case .none: self.content = FileManager.default.fileExists(atPath: url.path) ? .unreadable : .gone
                }
            }
        }
    }

    nonisolated private static func read(_ url: URL) -> Loaded? {
        guard let data = try? Data(contentsOf: url), let text = String(data: data, encoding: .utf8) else { return nil }
        let modified = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        return Loaded(url: url, text: text, modified: modified)
    }

    /// The list changed: a shown note whose file is gone says so (AC12).
    func checkStillThere() {
        guard let url = shownURL, !FileManager.default.fileExists(atPath: url.path) else { return }
        if !editing { content = .gone; formatted = nil }
    }

    // MARK: Editing

    func edit() {
        guard case let .shown(loaded) = content else { return }
        original = loaded.text
        draft = loaded.text
        saveError = nil
        editing = true
    }

    func newNote() {
        generation += 1
        content = .none
        formatted = nil
        original = ""
        draft = ""
        saveError = nil
        isNew = true
        editing = true
    }

    /// Cancel: a new note leaves no file (AC3); an edit goes back to the formatted note.
    func cancelEditing() {
        editing = false
        isNew = false
        saveError = nil
        draft = original
    }

    /// Saves the draft; true when it was written. A failure keeps the editor open with its text (AC16).
    @discardableResult
    func save() -> Bool {
        saveError = nil
        if isNew { return saveNew() }
        guard case let .shown(loaded) = content else { return false }
        let url = loaded.url
        // A note deleted meanwhile is not made again under its old name (AC12).
        guard FileManager.default.fileExists(atPath: url.path) else {
            saveError = String(localized: "This note is gone. Copy your text before you leave the editor.")
            return false
        }
        // Changed by another app or synced from another Mac since it was opened (AC9).
        let now = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        if let before = loaded.modified, let now, now != before {
            switch askAboutConflict() {
            case .cancel: return false
            case .keepTheirs:
                editing = false
                show([url])
                return true
            case .overwrite: break
            }
        }
        do {
            try Self.write(VoiceNote.content(draft), to: url)
        } catch {
            saveError = String(localized: "The note couldn't be saved: \(error.localizedDescription)")
            return false
        }
        editing = false
        onSaved(url)
        show([url])
        return true
    }

    private func saveNew() -> Bool {
        let text = draft
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            saveError = String(localized: "Write something before you save the note.")
            return false
        }
        do {
            let url = try NoteStore.write(VoiceNote.content(text), title: VoiceNote.titleForNewNote(text), date: Date(),
                                          to: noteStore.folder, createFolder: noteStore.usesDefaultFolder)
            noteStore.saved(url)
            isNew = false
            editing = false
            onSaved(url)
            show([url])
            return true
        } catch NoteStore.SaveError.folderMissing {
            saveError = String(localized: "The notes folder is gone. Choose another folder in Settings → Dictation.")
        } catch {
            saveError = String(localized: "The note couldn't be saved: \(error.localizedDescription)")
        }
        return false
    }

    /// Before leaving a note with unsaved changes: save, discard or stay (AC10). True when it may be left.
    func mayLeave() -> Bool {
        guard hasUnsavedChanges || (isNew && !draft.isEmpty) else { return true }
        switch askToLeave() {
        case .save: return save()
        case .discard: cancelEditing(); return true
        case .cancel: return false
        }
    }

    nonisolated static func write(_ text: String, to url: URL) throws {
        var coordinationError: NSError?
        var writeError: Error?
        NSFileCoordinator().coordinate(writingItemAt: url, options: [], error: &coordinationError) { target in
            do { try Data(text.utf8).write(to: target, options: .atomic) } catch { writeError = error }
        }
        if let error = coordinationError ?? writeError { throw error }
    }

    private static func askToLeaveWithAlert() -> LeaveAnswer {
        let alert = NSAlert()
        alert.messageText = String(localized: "Save the changes to this note?")
        alert.informativeText = String(localized: "Your changes are lost if you don't save them.")
        alert.addButton(withTitle: String(localized: "Save"))
        alert.addButton(withTitle: String(localized: "Don't save"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        switch alert.runModal() {
        case .alertFirstButtonReturn: return .save
        case .alertSecondButtonReturn: return .discard
        default: return .cancel
        }
    }

    private static func askAboutConflictWithAlert() -> ConflictAnswer {
        let alert = NSAlert()
        alert.messageText = String(localized: "This note was changed somewhere else")
        alert.informativeText = String(localized: "It changed after you started editing, in another app or on another device.")
        alert.addButton(withTitle: String(localized: "Keep the other version"))
        alert.addButton(withTitle: String(localized: "Overwrite with mine"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        switch alert.runModal() {
        case .alertFirstButtonReturn: return .keepTheirs
        case .alertSecondButtonReturn: return .overwrite
        default: return .cancel
        }
    }
}

private struct Unchecked<Value>: @unchecked Sendable {
    let value: Value
}

/// A note's Markdown as styled text (`NoteMarkdown` blocks): headings larger, list markers, quotes indented, code
/// monospaced, links clickable. Safe off the main thread.
enum NoteRenderer {
    nonisolated static func attributed(_ markdown: String) -> NSAttributedString {
        let out = NSMutableAttributedString()
        let body = NSFont.systemFont(ofSize: 13)
        for (index, block) in NoteMarkdown.blocks(markdown).enumerated() {
            if index > 0 { out.append(NSAttributedString(string: "\n")) }
            let paragraph = NSMutableParagraphStyle()
            paragraph.paragraphSpacing = 8
            paragraph.lineSpacing = 2
            var base: NSFont = body
            var prefix = ""
            switch block.kind {
            case let .heading(level):
                base = .systemFont(ofSize: [22, 17, 15, 13, 13, 13][min(max(level, 1), 6) - 1], weight: level <= 2 ? .bold : .semibold)
                paragraph.paragraphSpacingBefore = index > 0 ? 6 : 0
            case .paragraph:
                break
            case let .listItem(marker, depth):
                let indent = CGFloat(depth) * 20
                prefix = "\(marker)\t"
                paragraph.headIndent = indent + 20
                paragraph.firstLineHeadIndent = indent
                paragraph.tabStops = [NSTextTab(textAlignment: .left, location: indent + 20)]
                paragraph.paragraphSpacing = 4
            case .quote:
                paragraph.headIndent = 16
                paragraph.firstLineHeadIndent = 16
            case .code:
                base = .monospacedSystemFont(ofSize: 12, weight: .regular)
                paragraph.headIndent = 12
                paragraph.firstLineHeadIndent = 12
            }
            let color: NSColor = block.kind == .quote ? .secondaryLabelColor : .labelColor
            let start = out.length
            if !prefix.isEmpty {
                out.append(NSAttributedString(string: prefix, attributes: [.font: body, .foregroundColor: NSColor.secondaryLabelColor]))
            }
            for run in block.runs {
                var font = run.code ? NSFont.monospacedSystemFont(ofSize: base.pointSize - 1, weight: .regular) : base
                var traits: NSFontDescriptor.SymbolicTraits = []
                if run.bold { traits.insert(.bold) }
                if run.italic { traits.insert(.italic) }
                if !traits.isEmpty {
                    let descriptor = font.fontDescriptor.withSymbolicTraits(font.fontDescriptor.symbolicTraits.union(traits))
                    font = NSFont(descriptor: descriptor, size: font.pointSize) ?? font
                }
                var attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
                if run.strikethrough { attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
                if let link = run.link { attributes[.link] = link }
                out.append(NSAttributedString(string: run.text, attributes: attributes))
            }
            out.addAttribute(.paragraphStyle, value: paragraph, range: NSRange(location: start, length: out.length - start))
        }
        return out
    }
}

/// The right side of the Notes section.
struct NoteDetailView: View {
    @ObservedObject var detail: NoteDetailModel

    static let formattedIdentifier = "notes.formatted"
    static let editorIdentifier = "notes.editor"

    var body: some View {
        Group {
            if detail.editing {
                VStack(alignment: .leading, spacing: DesignScale.m) {
                    NoteTextView(text: $detail.draft, editable: true, formatted: nil)
                        .uiProbe(Self.editorIdentifier)
                    if let error = detail.saveError {
                        Label(error, systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.secondary)
                            .uiProbe("notes.saveError")
                    }
                }
                .padding(DesignScale.l)
            } else {
                switch detail.content {
                case .none:
                    ContentUnavailableView("Select a note", systemImage: "note.text",
                                           description: Text("Its text appears here, formatted."))
                case let .several(count):
                    ContentUnavailableView("\(count) notes selected", systemImage: "note.text")
                case .loading:
                    ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                case .shown:
                    NoteTextView(text: .constant(""), editable: false, formatted: detail.formatted)
                        .padding(DesignScale.l)
                        .uiProbe(Self.formattedIdentifier)
                case .unreadable:
                    ContentUnavailableView("This note can't be read", systemImage: "exclamationmark.triangle",
                                           description: Text("Its file isn't plain text."))
                        .uiProbe("notes.unreadable")
                case .gone:
                    ContentUnavailableView("This note is gone", systemImage: "questionmark.folder",
                                           description: Text("Its file was moved or deleted."))
                        .uiProbe("notes.gone")
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// A note's text in AppKit's text view, which keeps long notes responsive (AC14): formatted and read-only, or the
/// Markdown editable with undo.
struct NoteTextView: NSViewRepresentable {
    @Binding var text: String
    let editable: Bool
    let formatted: NSAttributedString?

    func makeCoordinator() -> Coordinator { Coordinator(text: $text) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        scroll.drawsBackground = false
        if let view = scroll.documentView as? NSTextView {
            view.drawsBackground = false
            view.isEditable = editable
            view.isSelectable = true
            view.allowsUndo = true
            view.isRichText = !editable
            view.font = .systemFont(ofSize: 13)
            view.textContainerInset = NSSize(width: 4, height: 4)
            view.isAutomaticQuoteSubstitutionEnabled = false
            view.isAutomaticDashSubstitutionEnabled = false
            view.delegate = context.coordinator
            if editable { view.string = text } else if let formatted { view.textStorage?.setAttributedString(formatted) }
            view.setAccessibilityLabel(editable ? String(localized: "Note text") : String(localized: "Note"))
        }
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let view = scroll.documentView as? NSTextView else { return }
        context.coordinator.text = $text
        if editable {
            if view.string != text { view.string = text }
        } else if let formatted, view.attributedString() != formatted {
            view.textStorage?.setAttributedString(formatted)
        }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var text: Binding<String>
        init(text: Binding<String>) { self.text = text }

        func textDidChange(_ notification: Notification) {
            guard let view = notification.object as? NSTextView, view.isEditable else { return }
            text.wrappedValue = view.string
        }
    }
}
