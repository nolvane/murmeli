import AppKit
import MurmeliKit
import SwiftUI

/// The note shown next to the list, always editable like a notebook (#199, D-106; it replaces D-79's edit mode). Typing
/// saves a moment after you stop and at once when you leave the note; the first line is the title, in the list and in
/// the file name, which follows it when you leave. A note's text is read only for the note you select and is never
/// logged.
@MainActor
final class NoteDetailModel: ObservableObject {
    enum Content: Equatable {
        case none
        case several(Int)
        case loading
        /// A note in the editor: one on disk, or a new one with no file yet.
        case note
        case unreadable
        /// In iCloud Drive and not on this Mac yet; it was asked for and shows once it is there (#285, D-148).
        case notDownloaded
        case gone
    }

    /// What the line under the text says.
    enum Status: Equatable {
        case none
        case saved
        /// The save failed; the text stays and the next pause tries again (AC9).
        case failed(String)
        /// The note changed elsewhere while you typed; your text was saved as a new note next to it (owner's decision).
        case savedAsCopy
        /// The file was deleted elsewhere; your text stays to copy and is not written again (AC12).
        case gone
    }

    struct Loaded: Equatable {
        let url: URL
        /// The file's text, as it is.
        let text: String
        let modified: Date?
        /// What the editor starts from: the file's text, a meeting recorded before #272 without its Markdown signs (D-155).
        /// The file itself changes only when you edit the note.
        var shown: String
    }

    @Published private(set) var content: Content = .none
    @Published private(set) var status: Status = .none
    @Published private(set) var isNew = false
    /// The editor's text. Changed by typing, it saves after a pause.
    @Published var text = "" {
        didSet {
            guard text != oldValue, !loadingText else { return }
            scheduleSave()
        }
    }
    /// Raised to put the cursor into the editor (a new note).
    @Published private(set) var focusRequest = 0

    /// How long typing pauses before the note is saved (AC2: within 2 s).
    var savePause: Duration = .seconds(1)
    /// A save that failed when you leave: whether to leave anyway; `demo check` answers without a dialog.
    var askToLeaveUnsaved: () -> Bool = NoteDetailModel.askToLeaveUnsavedWithAlert
    /// A note a running meeting still writes is never renamed under it (#112).
    var isBeingWritten: (URL) -> Bool = { _ in false }
    /// A note's file was made, renamed or copied: the list shows it, selected when it is the one shown.
    var onFilesChanged: (_ shown: URL?) -> Void = { _ in }
    /// Starts or ends a dictation into the shown note (#199, AC13); the app's dictation, nil where there is none.
    var dictate: ((@escaping (String) -> Void) -> Void)?
    /// Whether a dictation runs, and whether it is the one into a note; set by the app.
    @Published var dictation: Dictation = .idle
    /// Puts text at the editor's cursor; set by the editor while it is shown.
    var insertAtCursor: ((String) -> Void)?
    /// Which editor set `insertAtCursor`, so an editor going away never clears a newer one's.
    var insertHookID: UUID?
    /// Text dictated into a note that could not be written while no note was shown; kept until one is.
    @Published private(set) var lostDictation: String?

    /// The button ends a dictation into the note only while it records, not while it is transcribed.
    @Published var canStopDictation = false

    enum Dictation: Equatable {
        case idle
        case intoNote
        /// Another dictation, voice note or meeting: the button waits.
        case busy
    }

    private let noteStore: NoteStore
    /// The note as it was last read or written.
    private(set) var loaded: Loaded? {
        didSet { updateRecording() }
    }
    /// The shown note is a meeting still recording (#275, D-139): read-only until Stop, with one line saying why.
    @Published private(set) var isRecording = false

    /// Whether the shown note is being written by a meeting; called when the note or the meeting changes.
    func updateRecording() {
        let now = loaded.map { isBeingWritten($0.url) } ?? false
        if isRecording != now { isRecording = now }
    }
    private var loadingText = false
    /// Whether a file is in iCloud Drive and not on this Mac yet, which also asks for it; a stand-in on `demo check`.
    var isAway: @Sendable (URL) -> Bool = { DictionaryLocation.startDownloadIfNeeded($0) }
    /// The selected note that isn't downloaded yet.
    private var awaited: URL?
    /// The last file renamed after its first line, so a selection made with the old name still finds it (#285).
    private(set) var lastRename: (from: String, to: String)?
    private var generation = 0
    private var saveTask: Task<Void, Never>?
    /// You typed in the shown note: only then is its file renamed after its first line, so browsing older notes never
    /// renames them.
    private var typed = false
    /// The file each shown note had when it was left, so text dictated into it meanwhile still reaches it.
    private var leftAt: [Int: URL] = [:]

    init(noteStore: NoteStore) {
        self.noteStore = noteStore
    }

    var shownURL: URL? { loaded?.url }

    /// Typed text not written yet.
    var hasUnsavedChanges: Bool {
        if isNew { return !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        guard case .note = content, let loaded else { return false }
        return VoiceNote.content(text) != VoiceNote.content(loaded.shown)
    }

    var folder: URL { noteStore.folder }

    // MARK: Showing

    /// Shows what is selected: one note's text, a count, or nothing. Reads off the main thread (D-31). Call `mayLeave`
    /// first, so the note shown so far is saved.
    func show(_ urls: [URL]) {
        remember()
        generation += 1
        saveTask?.cancel()
        typed = false
        isNew = false
        status = .none
        loaded = nil
        setText("")
        switch urls.count {
        case 0: content = .none
        case 1: load(urls[0])
        default: content = .several(urls.count)
        }
    }

    private func load(_ url: URL) {
        let current = generation
        content = .loading
        awaited = nil
        let isAway = isAway
        Task.detached {
            // Reading it now would wait for the download, offline for good.
            if isAway(url) {
                await MainActor.run { [weak self] in
                    guard let self, current == self.generation else { return }
                    self.awaited = url
                    self.content = .notDownloaded
                }
                return
            }
            let result = Self.read(url)
            await MainActor.run { [weak self] in
                guard let self, current == self.generation else { return }
                switch result {
                case let .some(loaded):
                    self.loaded = loaded
                    self.setText(loaded.shown)
                    self.content = .note
                case .none:
                    self.content = FileManager.default.fileExists(atPath: url.path) ? .unreadable : .gone
                }
            }
        }
    }

    /// The text from the file, not counted as typing.
    private func setText(_ new: String) {
        loadingText = true
        text = new
        loadingText = false
    }

    /// The date is read before the text, so a change landing in between counts as a change (AC11).
    nonisolated private static func read(_ url: URL) -> Loaded? {
        var url = url
        url.removeAllCachedResourceValues()
        let modified = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        guard let data = try? PlainFile.contents(of: url), let text = String(data: data, encoding: .utf8) else { return nil }
        return Loaded(url: url, text: text, modified: modified, shown: MeetingTranscript.withoutSigns(text))
    }

    /// The note after a save: the editor shows exactly what was written, also a sign you typed yourself.
    private static func written(_ body: String, to url: URL) -> Loaded {
        // Other text there already: a change from elsewhere right after the save, which the next save must notice.
        guard var loaded = read(url), loaded.text == body else {
            return Loaded(url: url, text: body, modified: nil, shown: body)
        }
        loaded.shown = body
        return loaded
    }

    /// Changed since it was read: a newer date, or other text when two writes fall in the same second.
    nonisolated private static func changed(since loaded: Loaded) -> Bool {
        var url = loaded.url
        url.removeAllCachedResourceValues()
        let now = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        if let before = loaded.modified, let now, now != before { return true }
        guard let data = try? PlainFile.contents(of: url) else { return PlainFile.isLink(url) }
        return String(data: data, encoding: .utf8) != loaded.text
    }

    /// The list changed or the window came back: a note changed elsewhere and not being typed in shows its new text;
    /// one whose file is gone says so, or keeps your text when you typed (AC11, AC12).
    func refreshFromDisk() {
        updateRecording()
        if content == .notDownloaded, let awaited, !isAway(awaited) { return load(awaited) }
        guard case .note = content, !isNew, let loaded else { return }
        guard FileManager.default.fileExists(atPath: loaded.url.path) else {
            if hasUnsavedChanges { status = .gone } else { content = .gone; setText("") }
            return
        }
        // Taken off this Mac by iCloud since it was opened: reading it would wait for the download (D-148).
        guard !isAway(loaded.url) else { return }
        guard !hasUnsavedChanges, saveTask == nil, Self.changed(since: loaded), let fresh = Self.read(loaded.url) else { return }
        self.loaded = fresh
        setText(fresh.shown)
    }

    // MARK: Writing

    /// An empty note with the cursor in it; it gets a file with its first text (AC3).
    func newNote() {
        remember()
        generation += 1
        saveTask?.cancel()
        loaded = nil
        status = .none
        setText("")
        // Dictated text that found no file starts the new note.
        if let lost = lostDictation {
            lostDictation = nil
            text = lost
        }
        isNew = true
        content = .note
        focusRequest += 1
    }

    private func remember() {
        if let url = loaded?.url { leftAt[generation] = url }
    }

    // MARK: Dictating into the note (#199, AC13)

    /// Dictate into this note: the text goes to the cursor when it arrives, or, when you left the note meanwhile, to
    /// the end of its file. Pressed again, the dictation ends.
    func dictateHere() {
        guard let dictate, dictation != .busy else { return }
        guard dictation == .idle else { return dictate { _ in } }
        guard case .note = content else { return }
        let token = generation
        dictate { [weak self] text in self?.receive(text, for: token) }
    }

    func receive(_ dictated: String, for token: Int) {
        if token == generation, case .note = content {
            if let insertAtCursor {
                insertAtCursor(dictated)
            } else {
                text = VoiceNote.appending(dictated, to: text)
            }
            return
        }
        do {
            if let url = leftAt[token], !isBeingWritten(url), let current = Self.read(url) {
                try Self.write(VoiceNote.content(VoiceNote.appending(dictated, to: current.text)), to: url)
            } else {
                // A new note left empty, or one renamed, moved or being written meanwhile: a note of its own.
                let url = try NoteStore.write(VoiceNote.content(dictated), title: VoiceNote.title(ofText: dictated),
                                              date: Date(), to: noteStore.folder, createFolder: noteStore.usesDefaultFolder)
                noteStore.saved(url)
            }
            onFilesChanged(nil)
        } catch {
            // Never lost: the text goes to the note shown now, which saves it like typing, or says why it can't.
            if case .note = content {
                text = VoiceNote.appending(dictated, to: text)
            } else {
                status = .failed(Self.describe(error))
                lostDictation = dictated
            }
        }
    }

    private func scheduleSave() {
        guard case .note = content else { return }
        typed = true
        if status == .saved { status = .none }
        saveTask?.cancel()
        let pause = savePause
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: pause)
            guard !Task.isCancelled, let self else { return }
            self.saveTask = nil
            self.save()
        }
    }

    /// Writes the typed text now. A new note gets its file; a note changed elsewhere meanwhile keeps that version and
    /// yours becomes a new note next to it; a note deleted elsewhere is not written again. True when nothing is left
    /// unsaved.
    @discardableResult
    func save() -> Bool {
        saveTask?.cancel()
        saveTask = nil
        guard case .note = content, hasUnsavedChanges else { return true }
        let typed = text
        let body = VoiceNote.content(typed)
        if isNew || loaded == nil {
            return create(body, typed: typed, status: .saved)
        }
        guard let loaded else { return true }
        guard FileManager.default.fileExists(atPath: loaded.url.path) else {
            status = .gone
            return false
        }
        if Self.changed(since: loaded) {
            return create(body, typed: typed, status: .savedAsCopy)
        }
        do {
            try Self.write(body, to: loaded.url)
            self.loaded = Self.written(body, to: loaded.url)
            status = .saved
            return true
        } catch {
            status = .failed(Self.describe(error))
            return false
        }
    }

    /// A new file for the typed text, named after its first line, never over another file.
    private func create(_ body: String, typed: String, status newStatus: Status) -> Bool {
        do {
            let url = try NoteStore.write(body, title: VoiceNote.title(ofText: typed), date: Date(), to: noteStore.folder,
                                          createFolder: noteStore.usesDefaultFolder)
            loaded = Self.written(body, to: url)
            isNew = false
            status = newStatus
            noteStore.saved(url)
            onFilesChanged(url)
            return true
        } catch {
            status = .failed(Self.describe(error))
            return false
        }
    }

    /// Before another note, section, window close or quit: the note is saved without a question and its file named
    /// after its first line (AC2, owner's decision). Only a save that fails asks whether to leave anyway.
    func mayLeave() -> Bool {
        guard case .note = content else { return true }
        if hasUnsavedChanges, !save(), !askToLeaveUnsaved() { return false }
        renameIfNeeded()
        return true
    }

    /// Renames the shown note's file when its first line changed: date and time kept, ` 2` for a taken name.
    private func renameIfNeeded() {
        guard typed, let loaded, !isNew, !isBeingWritten(loaded.url),
              !VoiceNote.titleMatches(fileName: loaded.url.lastPathComponent, text: loaded.text),
              FileManager.default.fileExists(atPath: loaded.url.path) else { return }
        let folder = loaded.url.deletingLastPathComponent()
        for number in 1...200 {
            guard let name = VoiceNote.fileName(keepingDateOf: loaded.url.lastPathComponent, title: loaded.text,
                                                number: number) else { return }
            let target = folder.appendingPathComponent(name)
            // The note's own file under another spelling (upper and lower case) isn't taken (#285).
            guard !FileManager.default.fileExists(atPath: target.path) || NoteFile.isSame(target, loaded.url) else { continue }
            if (try? Self.move(loaded.url, to: target)) != nil {
                self.loaded = Loaded(url: target, text: loaded.text, modified: loaded.modified, shown: loaded.shown)
                lastRename = (loaded.url.lastPathComponent, name)
                onFilesChanged(target)
            }
            return
        }
    }

    /// The shown note is about to go to the Trash: the last words typed go into its file first. Not when the file changed
    /// elsewhere: saving would make a new note next to it, which the delete would leave behind.
    func saveBeforeTrash(_ urls: [URL]) {
        guard let loaded, urls.contains(loaded.url), hasUnsavedChanges, !Self.changed(since: loaded) else { return }
        _ = save()
    }

    /// The shown note goes to the Trash: nothing of it is written any more.
    func forget(_ urls: [URL]) {
        guard let shown = loaded?.url, urls.contains(shown) else { return }
        show([])
    }

    nonisolated static func write(_ text: String, to url: URL) throws {
        var coordinationError: NSError?
        var writeError: Error?
        NSFileCoordinator().coordinate(writingItemAt: url, options: .forReplacing, error: &coordinationError) { target in
            // Its tags, permissions and creation date stay (#216, D-114; #285, D-148).
            do { try NoteFile.replace(text, at: target) } catch { writeError = error }
        }
        if let error = coordinationError ?? writeError { throw error }
    }

    /// A coordinated move that never replaces a file.
    nonisolated static func move(_ url: URL, to target: URL) throws {
        var coordinationError: NSError?
        var moveError: Error?
        let coordinator = NSFileCoordinator()
        coordinator.coordinate(writingItemAt: url, options: .forMoving, writingItemAt: target, options: .forReplacing,
                               error: &coordinationError) { from, to in
            do {
                try FileManager.default.moveItem(at: from, to: to)
                coordinator.item(at: from, didMoveTo: to)
            } catch { moveError = error }
        }
        if let error = coordinationError ?? moveError { throw error }
    }

    private static func describe(_ error: Error) -> String {
        if case NoteStore.SaveError.folderMissing = error {
            return String(localized: "The notes folder is gone. Choose another Murmeli folder in Settings → General.")
        }
        return String(localized: "The note couldn't be saved: \(error.localizedDescription)")
    }

    private static func askToLeaveUnsavedWithAlert() -> Bool {
        let alert = NSAlert()
        alert.messageText = String(localized: "This note couldn't be saved")
        alert.informativeText = String(localized: "If you leave it, the text you typed since the last save is lost.")
        alert.addButton(withTitle: String(localized: "Stay"))
        alert.addButton(withTitle: String(localized: "Leave anyway"))
        return alert.runModal() == .alertSecondButtonReturn
    }
}

/// The right side of the Notes section: the note's text, always editable, and a line saying whether it is saved.
struct NoteDetailView: View {
    @ObservedObject var detail: NoteDetailModel
    /// On Meetings there is no New note (#240).
    var kind: NotesList.Kind = .notes

    static let editorIdentifier = "notes.editor"

    var body: some View {
        Group {
            switch detail.content {
            case .none where kind == .meetings:
                EmptyPage("Select a meeting", symbol: "person.2")
            case .none:
                EmptyPage("Select a note", symbol: "note.text", text: "Or click New note to write one.")
            case let .several(count) where kind == .meetings:
                EmptyPage("\(count) meetings selected", symbol: "person.2")
            case let .several(count):
                EmptyPage("\(count) notes selected", symbol: "note.text")
            case .loading:
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            case .note:
                VStack(alignment: .leading, spacing: DesignScale.s) {
                    if detail.isRecording {
                        Text("Recording. You can edit the transcript after the meeting.")
                            .font(.look(.help))
                            .foregroundStyle(.look(.textSecondary))
                            .padding(.horizontal, NoteTextViewWithCopy.side)
                            .uiProbe("notes.recording")
                    }
                    NoteTextView(text: $detail.text, focusRequest: detail.focusRequest, focusOnAppear: detail.isNew, model: detail,
                                 turnNames: kind == .meetings, editable: !detail.isRecording)
                        .uiProbe(Self.editorIdentifier)
                    statusLine
                        .padding(.horizontal, NoteTextViewWithCopy.side)
                        .padding(.bottom, DesignScale.m)
                }
                .padding(.top, DesignScale.m)
            case .unreadable:
                EmptyPage("This note can't be read", symbol: "exclamationmark.triangle", text: "Its file isn't plain text.")
                    .uiProbe("notes.unreadable")
            case .notDownloaded:
                EmptyPage("This note isn't downloaded yet", symbol: "icloud.and.arrow.down", text: "It appears here once iCloud Drive has loaded it.")
                    .uiProbe("notes.notDownloaded")
            case .gone:
                EmptyPage("This note is gone", symbol: "questionmark.folder", text: "Its file was moved or deleted.")
                    .uiProbe("notes.gone")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private var statusLine: some View {
        HStack(spacing: DesignScale.xs) {
            switch detail.status {
            case .failed(let reason):
                Label(reason, systemImage: "exclamationmark.triangle").foregroundStyle(.look(.danger))
                    .uiProbe("notes.saveError")
            case .savedAsCopy:
                Label("This note changed somewhere else. Your text was saved as a new note next to it.",
                      systemImage: "doc.on.doc")
                    .uiProbe("notes.savedAsCopy")
            case .gone:
                Label("This note was deleted somewhere else. Copy your text before you leave it.",
                      systemImage: "questionmark.folder")
                    .foregroundStyle(.look(.danger))
                    .uiProbe("notes.goneWhileTyping")
            case .saved, .none:
                if detail.status == .saved { Text("Saved").uiProbe("notes.saved") }
                if detail.status == .saved || !detail.isNew {
                    if detail.status == .saved { Text(verbatim: "·") }
                    Button {
                        NSWorkspace.shared.activateFileViewerSelecting([detail.shownURL ?? detail.folder])
                    } label: {
                        Text(verbatim: DictionaryPane.displayPath(of: detail.folder))
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    .buttonStyle(.look(.link))
                    .help("Show in Finder")
                }
            }
            Spacer(minLength: 0)
        }
        .font(.look(.help))
        .foregroundStyle(.look(.textSecondary))
        .lineLimit(2)
    }
}

/// A note's Markdown in AppKit's text view, which keeps long notes responsive (AC15), styled while you type: headings
/// larger, bold and italic, code monospaced, list markers and quotes; the Markdown signs stay, dimmed (owner's
/// decision on #199). Only the paragraphs an edit touched are styled again.
struct NoteTextView: NSViewRepresentable {
    @Binding var text: String
    var focusRequest = 0
    /// A new note shown in a fresh editor gets the cursor too (#199, AC3).
    var focusOnAppear = false
    /// The note's model, given the editor's way to put dictated text at the cursor (#199, AC13).
    var model: NoteDetailModel?
    /// On the Meetings page a turn's speaker name shows in bold (#272, D-138).
    var turnNames = false
    /// A meeting's note can't be edited while it records (#275, D-139).
    var editable = true

    func makeCoordinator() -> Coordinator { Coordinator(text: $text) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        let note = NoteTextViewWithCopy(frame: scroll.contentView.bounds)
        note.autoresizingMask = [.width]
        note.isVerticallyResizable = true
        // Lines as wide as the note, 40 pt from its sides (#229, D-120).
        note.textContainer?.widthTracksTextView = true
        note.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        scroll.documentView = note
        scroll.drawsBackground = false
        note.drawsBackground = false
        note.isEditable = true
        note.isSelectable = true
        note.allowsUndo = true
        note.isRichText = false
        note.font = NoteStyler.body
        note.typingAttributes = NoteStyler.baseAttributes
        note.textContainer?.lineFragmentPadding = 0
        note.textContainerInset = NSSize(width: NoteTextViewWithCopy.side, height: DesignScale.s)
        note.isAutomaticQuoteSubstitutionEnabled = false
        note.isAutomaticDashSubstitutionEnabled = false
        note.delegate = context.coordinator
        note.textStorage?.delegate = context.coordinator
        note.setAccessibilityLabel(String(localized: "Note text"))
        context.coordinator.view = note
        context.coordinator.set(text, in: note)
        context.coordinator.focusRequest = focusRequest
        context.coordinator.model = model
        context.coordinator.hook()
        if focusOnAppear { DispatchQueue.main.async { note.window?.makeFirstResponder(note) } }
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let view = scroll.documentView as? NSTextView else { return }
        context.coordinator.text = $text
        if view.isEditable != editable { view.isEditable = editable }
        if context.coordinator.turnNames != turnNames {
            context.coordinator.turnNames = turnNames
            if let storage = view.textStorage {
                NoteStyler.style(storage, in: NSRange(location: 0, length: storage.length), turnNames: turnNames)
            }
        }
        if context.coordinator.model !== model {
            context.coordinator.model = model
            context.coordinator.hook()
        }
        if view.string != text { context.coordinator.set(text, in: view) }
        if focusRequest != context.coordinator.focusRequest {
            context.coordinator.focusRequest = focusRequest
            DispatchQueue.main.async { view.window?.makeFirstResponder(view) }
        }
    }

    static func dismantleNSView(_ scroll: NSScrollView, coordinator: Coordinator) {
        coordinator.onDismantle()
    }

    /// Dictated text at the cursor, replacing a selection, spaced as if typed; one undo step, saved like typing.
    static func insert(_ dictated: String, into view: NSTextView) {
        let string = view.string as NSString
        let range = view.selectedRange()
        // A few characters on each side, as an app tells a paste (D-38), whole characters only.
        let start = string.rangeOfComposedCharacterSequence(at: max(range.location - 12, 0)).location
        let before = string.substring(with: NSRange(location: start, length: range.location - start))
        let end = range.location + range.length
        let stop = end < string.length ? NSMaxRange(string.rangeOfComposedCharacterSequence(at: min(end + 12, string.length - 1))) : end
        let after = string.substring(with: NSRange(location: end, length: stop - end))
        let text = VoiceNote.insertion(dictated, before: before, after: after)
        view.breakUndoCoalescing()
        guard !text.isEmpty, view.shouldChangeText(in: range, replacementString: text) else { return }
        view.replaceCharacters(in: range, with: text)
        view.didChangeText()
        view.setSelectedRange(NSRange(location: range.location + (text as NSString).length, length: 0))
        view.scrollRangeToVisible(view.selectedRange())
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate, NSTextStorageDelegate {
        var text: Binding<String>
        weak var view: NSTextView?
        var focusRequest = 0
        private var settingText = false
        /// The editor's own undo steps, dropped with each note shown, so ⌘Z never replays another note's typing.
        private let undo = UndoManager()

        func undoManager(for view: NSTextView) -> UndoManager? { undo }

        weak var model: NoteDetailModel?
        private var hookID = UUID()

        /// Gives the model this editor's way to put dictated text at the cursor.
        func hook() {
            hookID = UUID()
            let id = hookID
            model?.insertAtCursor = { [weak self] text in
                guard let self, let view = self.view else { return }
                NoteTextView.insert(text, into: view)
            }
            model?.insertHookID = id
        }

        /// The editor left: dictated text goes to the note's text from now on, unless a newer editor took over.
        func onDismantle() {
            guard let model, model.insertHookID == hookID else { return }
            model.insertAtCursor = nil
        }

        init(text: Binding<String>) { self.text = text }
        var turnNames = false

        /// How long the last `set` took, with its layout and scrolling, for `demo check` (#275, D-31).
        static var lastSetMilliseconds = 0.0

        /// Text from the file: styled whole, the undo steps of the note before dropped. A meeting's note that grew gets only
        /// the changed end replaced and styled, from the paragraph where it first differs (the same speaker's words join
        /// their paragraph, a piece may land before the last one), and follows it when its end was in view (#275, D-139).
        func set(_ new: String, in view: NSTextView) {
            let started = Date()
            settingText = true
            let old = view.string as NSString
            let fresh = new as NSString
            let atEnd = Self.showsEnd(view)
            // Only while a meeting records into this note (read-only then), never when another note is shown.
            if let storage = view.textStorage, !view.isEditable, old.length > 0,
               let from = Self.changedParagraph(old, fresh) {
                storage.replaceCharacters(in: NSRange(location: from, length: old.length - from),
                                          with: fresh.substring(from: from))
                NoteStyler.style(storage, in: NSRange(location: from, length: storage.length - from), turnNames: turnNames)
                if atEnd { view.scrollRangeToVisible(NSRange(location: storage.length, length: 0)) }
            } else {
                view.string = new
                if let storage = view.textStorage {
                    NoteStyler.style(storage, in: NSRange(location: 0, length: storage.length), turnNames: turnNames)
                }
            }
            undo.removeAllActions()
            settingText = false
            Self.lastSetMilliseconds = Date().timeIntervalSince(started) * 1_000
        }

        /// Where the paragraph starts in which `new` first differs from `old`, when that is in the last quarter of `old`
        /// (or its last 4,000 characters): a meeting's note that grew. Nil for any other change, which is set whole.
        static func changedParagraph(_ old: NSString, _ new: NSString) -> Int? {
            let count = min(old.length, new.length)
            var same = 0
            // Compared in blocks first: a two-hour transcript has some 100,000 characters (D-31: under 50 ms).
            let block = 1_024
            while same + block <= count,
                  old.substring(with: NSRange(location: same, length: block))
                      == new.substring(with: NSRange(location: same, length: block)) {
                same += block
            }
            while same < count, old.character(at: same) == new.character(at: same) { same += 1 }
            if same == old.length, same == new.length { return nil }
            let from = old.paragraphRange(for: NSRange(location: min(same, max(0, old.length - 1)), length: 0)).location
            guard old.length - from <= max(old.length / 4, 4_000) else { return nil }
            return from
        }

        /// Whether the note's last line is in view (within a line), so new text should scroll in.
        static func showsEnd(_ view: NSTextView) -> Bool {
            guard let scroll = view.enclosingScrollView else { return true }
            let visible = scroll.contentView.documentVisibleRect
            return visible.maxY >= view.bounds.maxY - (NoteStyler.body.boundingRectForFont.height * 1.5)
        }

        func textDidChange(_ notification: Notification) {
            guard !settingText, let view = notification.object as? NSTextView else { return }
            text.wrappedValue = view.string
        }

        nonisolated func textStorage(_ textStorage: NSTextStorage, didProcessEditing editedMask: NSTextStorageEditActions,
                                     range editedRange: NSRange, changeInLength delta: Int) {
            guard editedMask.contains(.editedCharacters) else { return }
            MainActor.assumeIsolated {
                guard !settingText else { return }
                // The paragraph after the edit too, and the first line: a line break typed at the start moves the
                // title's style to another line.
                let length = min(editedRange.length + 1, textStorage.length - editedRange.location)
                NoteStyler.style(textStorage, in: NSRange(location: editedRange.location, length: max(length, 0)), turnNames: turnNames)
                if editedRange.location > 0 { NoteStyler.style(textStorage, in: NSRange(location: 0, length: 0), turnNames: turnNames) }
            }
        }
    }
}

/// Markdown styles over the note's own text, signs kept and dimmed. Line by line, so an edit restyles only its
/// paragraphs.
enum NoteStyler {
    static let body = NSFont.look(.body)
    static var baseAttributes: [NSAttributedString.Key: Any] {
        let paragraph = NSMutableParagraphStyle()
        paragraph.minimumLineHeight = 22
        return [.font: body, .foregroundColor: NSColor.look(.textPrimary), .paragraphStyle: paragraph]
    }

    private static let heading = try! NSRegularExpression(pattern: #"^(#{1,6})\s"#)
    private static let listMarker = try! NSRegularExpression(pattern: #"^\s*([-*+]|\d+[.)])\s"#)
    private static let quote = try! NSRegularExpression(pattern: #"^>\s?"#)
    private static let bold = try! NSRegularExpression(pattern: #"(\*\*|__)(?=\S)(.+?)(?<=\S)\1"#)
    private static let italic = try! NSRegularExpression(pattern: #"(?<![*_])([*_])(?=\S)([^*_]+?)(?<=\S)\1(?![*_])"#)
    private static let code = try! NSRegularExpression(pattern: #"(`)([^`]+)(`)"#)
    private static let strike = try! NSRegularExpression(pattern: #"(~~)(?=\S)(.+?)(?<=\S)~~"#)

    /// Styles the whole paragraphs around `range`.
    static func style(_ storage: NSTextStorage, in range: NSRange, turnNames: Bool = false) {
        let string = storage.string as NSString
        guard string.length > 0 else { return }
        let lines = string.paragraphRange(for: NSRange(location: min(range.location, string.length - 1),
                                                       length: min(range.length, string.length - min(range.location, string.length - 1))))
        storage.beginEditing()
        storage.setAttributes(baseAttributes, range: lines)
        string.enumerateSubstrings(in: lines, options: [.byParagraphs]) { _, line, _, _ in
            styleLine(storage, string: string, line: line, turnNames: turnNames)
        }
        storage.endEditing()
    }

    /// Inline styles stop above this paragraph length, so a long transcript in one paragraph stays responsive.
    static let inlineLimit = 5_000

    private static func styleLine(_ storage: NSTextStorage, string: NSString, line: NSRange, turnNames: Bool) {
        guard line.length > 0 else { return }
        let text = string.substring(with: line)
        let local = NSRange(location: 0, length: (text as NSString).length)
        func global(_ range: NSRange) -> NSRange { NSRange(location: line.location + range.location, length: range.length) }
        func dim(_ range: NSRange) { storage.addAttribute(.foregroundColor, value: NSColor.look(.textSecondary), range: global(range)) }
        var base = body
        if let match = heading.firstMatch(in: text, range: local) {
            let level = match.range(at: 1).length
            base = .systemFont(ofSize: [20, 17, 16, 14, 14, 14][level - 1], weight: .semibold)
            storage.addAttribute(.font, value: base, range: line)
            dim(match.range)
        } else if let match = listMarker.firstMatch(in: text, range: local) {
            dim(match.range(at: 1))
        } else if let match = quote.firstMatch(in: text, range: local) {
            storage.addAttribute(.foregroundColor, value: NSColor.look(.textSecondary), range: line)
            dim(match.range)
        } else if line.location == 0 {
            // The first line is the note's title (#199), shown as one without a heading sign.
            base = .systemFont(ofSize: 20, weight: .semibold)
            storage.addAttribute(.font, value: base, range: line)
        }
        // On the Meetings page, a turn's speaker name in bold, without signs (#272, D-138); also in a very long turn.
        if turnNames, line.location > 0, let name = MeetingTranscript.turnNameLength(ofParagraph: text) {
            storage.addAttribute(.font, value: traits(.bold, of: base), range: NSRange(location: line.location, length: name))
        }
        guard line.length <= inlineLimit else { return }
        for match in bold.matches(in: text, range: local) {
            storage.addAttribute(.font, value: traits(.bold, of: base), range: global(match.range(at: 2)))
            dim(match.range(at: 1))
            dim(NSRange(location: NSMaxRange(match.range) - match.range(at: 1).length, length: match.range(at: 1).length))
        }
        for match in italic.matches(in: text, range: local) {
            storage.addAttribute(.font, value: traits(.italic, of: base), range: global(match.range(at: 2)))
            dim(match.range(at: 1))
            dim(NSRange(location: NSMaxRange(match.range) - 1, length: 1))
        }
        for match in strike.matches(in: text, range: local) {
            storage.addAttribute(.strikethroughStyle, value: NSUnderlineStyle.single.rawValue, range: global(match.range(at: 2)))
            dim(match.range(at: 1))
            dim(NSRange(location: NSMaxRange(match.range) - 2, length: 2))
        }
        for match in code.matches(in: text, range: local) {
            storage.addAttribute(.font, value: NSFont.monospacedSystemFont(ofSize: base.pointSize - 1, weight: .regular),
                                 range: global(match.range(at: 2)))
            dim(match.range(at: 1))
            dim(match.range(at: 3))
        }
    }

    private static func traits(_ trait: NSFontDescriptor.SymbolicTraits, of font: NSFont) -> NSFont {
        let descriptor = font.fontDescriptor.withSymbolicTraits(font.fontDescriptor.symbolicTraits.union(trait))
        return NSFont(descriptor: descriptor, size: font.pointSize) ?? font
    }
}

/// The text view of a note: a line separator (U+2028) copied as plain text is a line break again.
final class NoteTextViewWithCopy: NSTextView {
    /// 40 pt at the text's sides (#214, D-110); the lines take the rest of the note's width (#229, D-120).
    static let side: CGFloat = 40

    override func writeSelection(to pboard: NSPasteboard, types: [NSPasteboard.PasteboardType]) -> Bool {
        let written = super.writeSelection(to: pboard, types: types)
        if written, let text = pboard.string(forType: .string), text.contains("\u{2028}") {
            pboard.setString(text.replacingOccurrences(of: "\u{2028}", with: "\n"), forType: .string)
        }
        return written
    }
}
