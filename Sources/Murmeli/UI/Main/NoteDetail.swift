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
    @Published var draft = "" {
        didSet { if isNew, draft != oldValue { scheduleTitle() } }
    }
    @Published private(set) var saveError: String?
    /// A new note's title (owner's decision on #147): written by the rewriting model from the note while you write,
    /// and yours once you type in it. Empty means the model's, or the first words when the model can't.
    @Published private(set) var title = ""
    @Published private(set) var writingTitle = false
    /// A save is writing its file; the editor waits for it.
    @Published private(set) var saving = false

    /// The rewriting model's title for a note's text, or nil when it can't write one (D-42's checks and time limit).
    struct TitleWriter {
        var isAvailable: () -> Bool
        var write: (String) async -> String?
    }

    var titleWriter: TitleWriter?
    /// How long writing pauses before the model titles the note.
    var titlePause: Duration = .milliseconds(1500)
    private var titleTyped = false
    private var titleTask: Task<Void, Never>?

    private let noteStore: NoteStore
    private var original = ""
    private var generation = 0
    /// Each note opened in the editor, so a save that waited (for the title, for its write) never acts on another.
    private var editSession = 0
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

    /// Whether the model can title a new note now (rewriting on and its model ready).
    var canWriteTitle: Bool { titleWriter?.isAvailable() == true }

    // MARK: Showing

    /// Shows what is selected: one note's content, a count, or nothing. Reads off the main thread (D-31).
    func show(_ urls: [URL]) {
        generation += 1
        editSession += 1
        editing = false
        isNew = false
        endTitle()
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

    /// The date is read before the text, so a change landing in between shows as a change at Save (AC9).
    nonisolated private static func read(_ url: URL) -> Loaded? {
        // A URL keeps resource values it read before; the date must be today's.
        var url = url
        url.removeAllCachedResourceValues()
        let modified = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        guard let data = try? Data(contentsOf: url), let text = String(data: data, encoding: .utf8) else { return nil }
        return Loaded(url: url, text: text, modified: modified)
    }

    /// Changed since it was read: a newer date, or other text when two writes fall in the same second on a disk
    /// that keeps whole seconds (AC9).
    nonisolated private static func changed(since loaded: Loaded) -> Bool {
        var url = loaded.url
        url.removeAllCachedResourceValues()
        let now = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        if let before = loaded.modified, let now, now != before { return true }
        guard let data = try? Data(contentsOf: url) else { return false }
        return String(data: data, encoding: .utf8) != loaded.text
    }

    /// The list changed: a shown note whose file is gone says so (AC12).
    func checkStillThere() {
        guard let url = shownURL, !FileManager.default.fileExists(atPath: url.path) else { return }
        if !editing { content = .gone; formatted = nil }
    }

    // MARK: Editing

    /// Edits the note as it is on disk now, not as it was when it was selected.
    func edit() {
        guard case var .shown(loaded) = content else { return }
        if let fresh = Self.read(loaded.url), fresh != loaded {
            loaded = fresh
            content = .shown(fresh)
            // Formatted off the main thread, for when the editor closes again (D-31).
            let current = generation
            Task.detached {
                let formatted = Unchecked(value: NoteRenderer.attributed(fresh.text))
                await MainActor.run { [weak self] in
                    guard let self, current == self.generation, self.content == .shown(fresh) else { return }
                    self.formatted = formatted.value
                }
            }
        }
        editSession += 1
        original = loaded.text
        draft = loaded.text
        saveError = nil
        editing = true
    }

    func newNote() {
        generation += 1
        editSession += 1
        content = .none
        formatted = nil
        original = ""
        endTitle()
        isNew = true
        draft = ""
        saveError = nil
        editing = true
    }

    /// Typing in the title field: the title is yours from then on; emptying it gives it back to the model.
    func typeTitle(_ text: String) {
        title = text
        titleTyped = !text.trimmingCharacters(in: .whitespaces).isEmpty
        if titleTyped { titleTask?.cancel(); writingTitle = false } else { scheduleTitle() }
    }

    /// The model titles the note once writing pauses, unless you typed a title (owner's decision on #147).
    private func scheduleTitle() {
        titleTask?.cancel()
        writingTitle = false
        guard isNew, !titleTyped, let writer = titleWriter, writer.isAvailable() else { return }
        let text = NoteMarkdown.plainText(draft)
        guard DictationStats.wordCount(of: text) >= 3 else { writingTitle = false; return }
        let pause = titlePause
        titleTask = Task { [weak self] in
            try? await Task.sleep(for: pause)
            guard !Task.isCancelled else { return }
            self?.writingTitle = true
            let written = await writer.write(text)
            guard let self, !Task.isCancelled, self.isNew, !self.titleTyped else { return }
            self.writingTitle = false
            if let written { self.title = written }
        }
    }

    private func endTitle() {
        titleTask?.cancel()
        titleTask = nil
        title = ""
        titleTyped = false
        writingTitle = false
    }

    /// Cancel: a new note leaves no file (AC3); an edit goes back to the formatted note.
    func cancelEditing() {
        guard !saving else { return }
        editSession += 1
        editing = false
        isNew = false
        endTitle()
        saveError = nil
        draft = original
    }

    // MARK: Saving

    private enum Prepared {
        case done(Bool)
        case write(@Sendable () throws -> URL)
    }

    /// The checks before a save, on the main thread; the write they return may run elsewhere.
    private func prepareSave() -> Prepared {
        saveError = nil
        if isNew {
            let text = draft
            guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                saveError = String(localized: "Write something before you save the note.")
                return .done(false)
            }
            let typed = title.trimmingCharacters(in: .whitespacesAndNewlines)
            let name = typed.isEmpty ? VoiceNote.titleForNewNote(text) : typed
            let body = VoiceNote.content(text)
            let folder = noteStore.folder, create = noteStore.usesDefaultFolder, date = Date()
            return .write { try NoteStore.write(body, title: name, date: date, to: folder, createFolder: create) }
        }
        guard case let .shown(loaded) = content else { return .done(false) }
        let url = loaded.url
        // A note deleted meanwhile is not made again under its old name (AC12).
        guard FileManager.default.fileExists(atPath: url.path) else {
            saveError = String(localized: "This note is gone. Copy your text before you leave the editor.")
            return .done(false)
        }
        // Changed by another app or synced from another Mac since it was opened (AC9).
        if Self.changed(since: loaded) {
            switch askAboutConflict() {
            case .cancel: return .done(false)
            case .keepTheirs:
                editing = false
                show([url])
                return .done(true)
            case .overwrite: break
            }
        }
        let text = VoiceNote.content(draft)
        return .write { try Self.write(text, to: url); return url }
    }

    private func finish(_ result: Result<URL, Error>, wasNew: Bool) -> Bool {
        switch result {
        case let .success(url):
            if wasNew { noteStore.saved(url) }
            isNew = false
            editing = false
            endTitle()
            onSaved(url)
            show([url])
            return true
        case .failure(NoteStore.SaveError.folderMissing):
            saveError = String(localized: "The notes folder is gone. Choose another folder in Settings → Dictation.")
        case let .failure(error):
            saveError = String(localized: "The note couldn't be saved: \(error.localizedDescription)")
        }
        return false
    }

    /// Saves at once, on the main thread: when you leave the note, close the window or quit (AC10). A new note
    /// without a typed title takes the model's title if it is there, else its first words. True when written; a
    /// failure keeps the editor open with its text (AC16).
    @discardableResult
    func save() -> Bool {
        // A save already writing finishes on its own; a second one would make a second file.
        guard !saving else { return false }
        titleTask?.cancel()
        let wasNew = isNew
        switch prepareSave() {
        case let .done(saved): return saved
        case let .write(job): return finish(Result { try job() }, wasNew: wasNew)
        }
    }

    /// Save in the toolbar (⌘S): a new note without a title waits for the model's title first; the file is written
    /// off the main thread (D-31).
    @discardableResult
    func saveInBackground() async -> Bool {
        guard !saving, editing else { return false }
        saving = true
        defer { saving = false }
        let session = editSession
        if isNew, title.trimmingCharacters(in: .whitespaces).isEmpty, let writer = titleWriter, writer.isAvailable(),
           !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            titleTask?.cancel()
            writingTitle = true
            let written = await writer.write(NoteMarkdown.plainText(draft))
            writingTitle = false
            // Cancel and leaving wait while saving, so this is still the note Save was pressed for.
            guard session == editSession, editing else { return false }
            if title.trimmingCharacters(in: .whitespaces).isEmpty, let written { title = written }
        }
        let wasNew = isNew
        switch prepareSave() {
        case let .done(saved): return saved
        case let .write(job):
            let result = await Task.detached { Result { try job() } }.value
            guard session == editSession else { return false }
            return finish(result, wasNew: wasNew)
        }
    }

    /// Before leaving a note with unsaved changes: save, discard or stay (AC10). True when it may be left.
    func mayLeave() -> Bool {
        // A save under way: stay until it is written (or failed), never ask or write twice.
        guard !saving else { return false }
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
        NSFileCoordinator().coordinate(writingItemAt: url, options: .forReplacing, error: &coordinationError) { target in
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
                // A line break inside a block stays a line break, not a new paragraph with its spacing.
                out.append(NSAttributedString(string: run.text.replacingOccurrences(of: "\n", with: "\u{2028}"),
                                              attributes: attributes))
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
                    if detail.isNew {
                        HStack(spacing: DesignScale.s) {
                            TextField("Title", text: Binding(get: { detail.title }, set: { detail.typeTitle($0) }),
                                      prompt: Text(detail.canWriteTitle ? "Title, written from your note" : "Title, from its first words"))
                                .textFieldStyle(.roundedBorder)
                                .disabled(detail.saving)
                                .uiProbe("notes.title")
                            if detail.writingTitle {
                                ProgressView().controlSize(.small)
                                    .help("Writing a title")
                            }
                        }
                    }
                    NoteTextView(text: $detail.draft, editable: true, formatted: nil, locked: detail.saving)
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
    /// The editor while its note is being saved.
    var locked = false

    func makeCoordinator() -> Coordinator { Coordinator(text: $text) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        let note = NoteTextViewWithCopy(frame: scroll.contentView.bounds)
        note.autoresizingMask = [.width]
        note.isVerticallyResizable = true
        note.textContainer?.widthTracksTextView = true
        note.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        scroll.documentView = note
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
            view.isEditable = !locked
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

/// The text view of a note: a line break inside a paragraph is shown as a line separator (U+2028); copied as plain
/// text it is a line break again, so a copied code block or address pastes as its lines.
final class NoteTextViewWithCopy: NSTextView {
    override func writeSelection(to pboard: NSPasteboard, types: [NSPasteboard.PasteboardType]) -> Bool {
        let written = super.writeSelection(to: pboard, types: types)
        if written, let text = pboard.string(forType: .string), text.contains("\u{2028}") {
            pboard.setString(text.replacingOccurrences(of: "\u{2028}", with: "\n"), forType: .string)
        }
        return written
    }
}
