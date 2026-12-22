import AppKit
import Combine
import MurmeliKit
import SwiftUI

/// The notes in the notes folder (#118, D-54), newest first. Each row shows the note's first line and the start of its
/// text, read from the first kilobyte of its file off the main thread and kept by modification date; a search reads
/// the notes' text off the main thread too (#199, D-106). Texts stay in memory on this Mac only. Notes and Meetings show
/// the same folder, each its own kind (#240, D-122), so one list and one editor serve both pages, never shown together.
@MainActor
final class NotesList: ObservableObject {
    /// The page shown: recorded meetings, or every other note (#240).
    enum Kind: Equatable {
        case notes, meetings

        func lists(isMeeting: Bool) -> Bool { isMeeting == (self == .meetings) }
    }

    enum State: Equatable {
        case loading
        /// A chosen folder that is gone; it is not created.
        case missing
        case empty
        case notes([VoiceNote.Listed])

        var isList: Bool { if case .notes = self { true } else { false } }
    }

    /// What a row shows of a note's text.
    struct Head: Equatable, Sendable {
        let title: String
        let preview: String
        let modified: Date?
        /// Read from the same kilobyte: the note is a recorded meeting (#240).
        var isMeeting = false
        /// In iCloud Drive and not on this Mac yet: the title is the file name's, and the row says so (#285, D-148).
        var isAway = false
    }

    /// The page's notes: the folder's notes of the shown kind.
    @Published private(set) var state: State = .loading
    @Published private(set) var kind: Kind = .notes
    /// A note to show selected once its page is shown: the meeting the bar's Open asked for (#240, AC10).
    @Published var requested: URL?
    /// The whole folder, every kind.
    private var listed: State = .loading
    @Published private(set) var heads: [String: Head] = [:]
    /// The file names a search matched, nil without a search.
    @Published private(set) var matches: Set<String>?
    /// The selected note, always editable (#199).
    let detail: NoteDetailModel
    let noteStore: NoteStore

    private let settings: AppSettings
    private let open: (URL) -> Void
    private let reveal: (URL) -> Void
    private let trash: (URL) throws -> URL?
    private var cancellables: Set<AnyCancellable> = []
    private var generation = 0
    private var lookAgain: Task<Void, Never>?
    var lookAgainPause: Duration = .seconds(4)
    /// Whether the notes are on screen; coming back to the window reads the folder again anyway.
    var isOnScreen: () -> Bool = {
        NSApp.windows.contains { $0.contentViewController is NSHostingController<MainWindowView> && $0.isVisible }
    }
    /// Whether a file is in iCloud Drive and not on this Mac yet, which also asks for it; a stand-in on `demo check`.
    var isAway: @Sendable (URL) -> Bool = { DictionaryLocation.startDownloadIfNeeded($0) } {
        didSet { detail.isAway = isAway }
    }
    private var searchGeneration = 0

    /// `open`, `reveal` and `trash` are NSWorkspace's and FileManager's, replaced in `demo check`.
    init(settings: AppSettings, noteStore: NoteStore,
         open: @escaping (URL) -> Void = { NSWorkspace.shared.open($0) },
         reveal: @escaping (URL) -> Void = { NSWorkspace.shared.activateFileViewerSelecting([$0]) },
         trash: @escaping (URL) throws -> URL? = NotesList.moveToTrash) {
        self.settings = settings
        self.noteStore = noteStore
        detail = NoteDetailModel(noteStore: noteStore)
        self.open = open
        self.reveal = reveal
        self.trash = trash
        // A note saved while the window is open, or another folder, lists again. The voice note shortcut doesn't
        // matter: notes are listed and written by hand without it (#185, D-92).
        noteStore.$lastNote.dropFirst()
            .sink { [weak self] _ in self?.reload() }
            .store(in: &cancellables)
        settings.$notesFolder.dropFirst()
            .sink { [weak self] _ in DispatchQueue.main.async { self?.reload() } }
            .store(in: &cancellables)
        // A meeting's file, made and growing while it records (#240, AC9).
        noteStore.changes
            .sink { [weak self] _ in self?.reload() }
            .store(in: &cancellables)
        detail.onFilesChanged = { [weak self] _ in self?.reload() }
    }

    var folder: URL { noteStore.folder }

    func url(of note: VoiceNote.Listed) -> URL { folder.appendingPathComponent(note.fileName) }

    /// Opens the note in its app. macOS opens a link as what it points to, an app included, so one put in the note's place since
    /// it was listed is not opened; the list then leaves it out (D-154).
    func open(_ note: VoiceNote.Listed) {
        let url = url(of: note)
        guard PlainFile.isRegular(url) else { return reload() }
        open(url)
    }

    func reveal(_ note: VoiceNote.Listed) { reveal(url(of: note)) }

    func showFolder() { noteStore.showFolder() }

    /// Lists the folder off the main thread (D-31), then reads the start of each note that changed since.
    func reload() {
        // A listing still running is dropped by every reload.
        generation += 1
        let current = generation
        let folder = folder
        let chosen = !noteStore.usesDefaultFolder
        let known = heads
        let isAway = isAway
        lookAgain?.cancel()
        Task.detached {
            let state = Self.list(folder, chosen: chosen)
            var heads: [String: Head] = [:]
            if case let .notes(notes) = state {
                for note in notes {
                    let url = folder.appendingPathComponent(note.fileName)
                    // Reading it would hold the whole list until iCloud Drive has loaded it.
                    if isAway(url) {
                        heads[note.fileName] = Head(title: note.title, preview: "", modified: nil, isAway: true)
                        continue
                    }
                    let modified = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
                    if let head = known[note.fileName], head.modified == modified, modified != nil {
                        heads[note.fileName] = head
                    } else if let head = Self.head(of: url, modified: modified) {
                        heads[note.fileName] = head
                    }
                }
            }
            let found = heads
            await MainActor.run { [weak self] in
                guard let self, current == self.generation else { return }
                self.listed = state
                self.heads = found
                self.state = Self.filtered(state, heads: found, kind: self.kind)
                self.detail.refreshFromDisk()
                if found.values.contains(where: \.isAway) { self.lookAgainSoon() }
            }
        }
    }

    /// While notes are being downloaded and the page is on screen, the folder is looked at again every few seconds.
    private func lookAgainSoon() {
        lookAgain?.cancel()
        lookAgain = Task { [weak self] in
            guard let pause = self?.lookAgainPause else { return }
            try? await Task.sleep(for: pause)
            guard !Task.isCancelled, let self, self.isOnScreen() else { return }
            self.reload()
        }
    }

    /// Shows the page of this kind: the note shown so far is let go (leaving was asked first) and the list filtered again.
    func show(_ kind: Kind) {
        guard kind != self.kind else { return }
        self.kind = kind
        matches = nil
        detail.show([])
        state = Self.filtered(listed, heads: heads, kind: kind)
    }

    /// The notes of one kind; a note whose start can't be read is a note, not a meeting.
    nonisolated static func filtered(_ state: State, heads: [String: Head], kind: Kind) -> State {
        guard case let .notes(all) = state else { return state }
        let kept = all.filter { kind.lists(isMeeting: heads[$0.fileName]?.isMeeting ?? false) }
        return kept.isEmpty ? .empty : .notes(kept)
    }

    /// Whether the file is a recorded meeting, from its first kilobyte, off the main thread (D-31).
    nonisolated static func isMeeting(_ url: URL) async -> Bool {
        await Task.detached { head(of: url, modified: nil)?.isMeeting ?? false }.value
    }

    nonisolated private static func list(_ folder: URL, chosen: Bool) -> State {
        var isFolder: ObjCBool = false
        guard FileManager.default.fileExists(atPath: folder.path, isDirectory: &isFolder), isFolder.boolValue else {
            // The default folder is made with the first note; a chosen one that is gone is said so.
            return chosen ? .missing : .empty
        }
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: [.creationDateKey], options: [.skipsHiddenFiles])) ?? []
        // A link or a folder with a note's name is none.
        let files = urls.filter { VoiceNote.isListed($0.lastPathComponent) && PlainFile.isRegular($0) }.map { url in
            (name: url.lastPathComponent,
             created: (try? url.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast)
        }
        let notes = VoiceNote.listed(files)
        return notes.isEmpty ? .empty : .notes(notes)
    }

    /// The first line and the start of the text, from the file's first kilobyte.
    nonisolated static func head(of url: URL, modified: Date?) -> Head? {
        guard let handle = try? PlainFile.open(url) else { return nil }
        defer { try? handle.close() }
        guard var data = try? handle.read(upToCount: 1024) else { return nil }
        // A character cut at the end of the kilobyte is dropped, not the whole start.
        var text = String(data: data, encoding: .utf8)
        while text == nil, !data.isEmpty {
            data.removeLast()
            text = String(data: data, encoding: .utf8)
        }
        guard let text else { return nil }
        return Head(title: VoiceNote.title(ofText: text), preview: VoiceNote.preview(ofText: text), modified: modified,
                    isMeeting: MeetingTranscript.isMeeting(text: text))
    }

    /// Filters the list by title and text (AC5); the texts are read off the main thread.
    func search(_ query: String) {
        searchGeneration += 1
        let current = searchGeneration
        let query = query.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty, case let .notes(notes) = state else {
            matches = nil
            return
        }
        let folder = folder
        let isAway = isAway
        Task.detached {
            let found = Set(notes.compactMap { note -> String? in
                let url = folder.appendingPathComponent(note.fileName)
                // One that isn't downloaded is found by its title only, without waiting for it.
                guard !isAway(url), let data = try? PlainFile.contents(of: url), let text = String(data: data, encoding: .utf8) else {
                    return note.title.localizedStandardContains(query) ? note.fileName : nil
                }
                return text.localizedStandardContains(query) || note.title.localizedStandardContains(query)
                    ? note.fileName : nil
            })
            await MainActor.run { [weak self] in
                guard let self, current == self.searchGeneration else { return }
                self.matches = found
            }
        }
    }

    /// Where a note moved to the Trash was and is, with what it held: macOS may refuse to take a file out of the Trash again, and
    /// then Undo writes it anew (#216, D-114). Only what is on this Mac is held: reading a note iCloud has not downloaded would
    /// wait for the download.
    struct Trashed {
        let url: URL
        let place: URL?
        let data: Data?
        let created: Date?
        let modified: Date?
    }

    /// The file's new place in the Trash.
    nonisolated static func moveToTrash(_ url: URL) throws -> URL? {
        var place: NSURL?
        try FileManager.default.trashItem(at: url, resultingItemURL: &place)
        return place as URL?
    }

    /// Moves notes to the Trash (#199, AC6): what was moved, and the file names that couldn't be.
    func moveToTrash(_ names: [String]) -> (trashed: [Trashed], failed: [String]) {
        let urls = names.map { folder.appendingPathComponent($0) }
        // What was typed less than a second ago goes into the file first, so Undo brings it back too.
        detail.saveBeforeTrash(urls)
        var trashed: [Trashed] = [], failed: [String] = []
        for url in urls {
            let values = try? url.resourceValues(forKeys: [.creationDateKey, .contentModificationDateKey, .isUbiquitousItemKey,
                                                           .ubiquitousItemDownloadingStatusKey])
            let onThisMac = values?.isUbiquitousItem != true || values?.ubiquitousItemDownloadingStatus == .current
            let data = onThisMac ? try? PlainFile.contents(of: url) : nil
            do {
                trashed.append(Trashed(url: url, place: try trash(url), data: data, created: values?.creationDate,
                                       modified: values?.contentModificationDate))
            } catch { failed.append(url.lastPathComponent) }
        }
        detail.forget(trashed.map(\.url))
        reload()
        return (trashed, failed)
    }

    /// Puts notes back into the folder they came from, never over a file: a taken name gets ` 2`. Returns where they are now
    /// and the names that couldn't be put back.
    func putBack(_ trashed: [Trashed]) -> (back: [URL], failed: [String]) {
        var back: [URL] = [], failed: [String] = []
        for note in trashed {
            if let url = Self.putBack(note) { back.append(url) } else { failed.append(note.url.lastPathComponent) }
        }
        reload()
        return (back, failed)
    }

    private static func putBack(_ note: Trashed) -> URL? {
        // Gone from the Trash (emptied, or put back in Finder): nothing is written anew, so a note deleted for good stays gone
        // and one put back is not there twice.
        if let place = note.place, !FileManager.default.fileExists(atPath: place.path) { return nil }
        for number in 1...200 {
            let target = VoiceNote.numbered(note.url, number)
            guard !FileManager.default.fileExists(atPath: target.path) else { continue }
            if let place = note.place, (try? NoteDetailModel.move(place, to: target)) != nil { return target }
            guard let data = note.data, (try? data.write(to: target, options: .withoutOverwriting)) != nil else { return nil }
            var dates: [FileAttributeKey: Any] = [:]
            if let created = note.created { dates[.creationDate] = created }
            if let modified = note.modified { dates[.modificationDate] = modified }
            try? FileManager.default.setAttributes(dates, ofItemAtPath: target.path)
            return target
        }
        return nil
    }
}

struct NotesView: View {
    @ObservedObject var notes: NotesList
    let openSettings: () -> Void

    @State private var selection: Set<String> = []
    @State private var query = ""
    @State private var trashFailed: [String] = []
    @State private var putBackFailed: [String] = []
    @StateObject private var undo = UndoMessages()
    /// Bumped after a delete: the list takes the keyboard, so ⌘Z reaches it and not the note's own typing.
    @State private var listFocus = 0
    /// Notes are beneath the list's header.
    @State private var scrolled = false
    /// The list's width while its edge is dragged; stored when the drag ends (#229).
    @State private var draggedWidth: CGFloat?
    @ObservedObject private var detail: NoteDetailModel
    @ObservedObject private var noteStore: NoteStore
    @ObservedObject private var settings: AppSettings
    /// Notes, or Meetings (#240, D-122): the same page for each kind of note in the folder.
    let kind: NotesList.Kind
    @ObservedObject private var meetingAction: MeetingAction

    init(notes: NotesList, settings: AppSettings, kind: NotesList.Kind = .notes, meetingAction: MeetingAction,
         openSettings: @escaping () -> Void) {
        self.notes = notes
        self.openSettings = openSettings
        self.kind = kind
        self.meetingAction = meetingAction
        detail = notes.detail
        noteStore = notes.noteStore
        self.settings = settings
    }

    private var title: String { kind == .meetings ? String(localized: "Meetings") : String(localized: "Notes") }

    /// The list is never narrower than its header needs, the page's name whole beside its button (#240): more than 200 pt
    /// for a long name such as Meetings in German.
    private var narrowestList: CGFloat {
        let name = (title as NSString).size(withAttributes: [.font: NSFont.look(.pageTitle)]).width.rounded(.up)
        return DesignScale.pageMargin + name + 2 * DesignScale.m + DesignScale.s + DesignScale.controlHeight + DesignScale.l
    }

    static let rowIdentifier = "notes.row"
    static let missingIdentifier = "notes.missing"
    static let emptyIdentifier = "notes.empty"
    static let meetingsMissingIdentifier = "meetings.missing"
    static let meetingsEmptyIdentifier = "meetings.empty"

    var body: some View {
        page
            .frame(minWidth: 460, minHeight: 360)
            .background(.look(.surfaceContent))
            .undoMessage(undo)
            .murmeliLook()
            .onChange(of: query) { _, new in notes.search(new) }
            .onAppear {
                notes.show(kind)
                notes.reload()
                detail.onFilesChanged = { [notes] url in
                    notes.reload()
                    if let url { selection = [url.lastPathComponent] }
                }
                takeRequest()
            }
            .onChange(of: notes.state) { _, _ in if !query.isEmpty { notes.search(query) } }
            // A voice note dictated while Notes is open is shown, selected, after the note you typed in is saved (AC8); a
            // meeting saved while Meetings is open likewise (#240), each only on its own page.
            .onReceive(noteStore.$lastNote.dropFirst()) { url in
                guard let url, url != detail.shownURL else { return }
                Task {
                    guard kind.lists(isMeeting: await NotesList.isMeeting(url)), notes.kind == kind,
                          url != detail.shownURL, detail.mayLeave() else { return }
                    query = ""
                    selection = [url.lastPathComponent]
                    detail.show([url])
                }
            }
            // Read after the change: a published value tells before it is set.
            .onReceive(notes.$requested) { _ in DispatchQueue.main.async { takeRequest() } }
            // Notes added in Finder appear when you come back to the main window (not to another window).
            .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { notification in
                if (notification.object as? NSWindow)?.contentViewController is NSHostingController<MainWindowView> {
                    notes.reload()
                }
            }
            .alert("These notes couldn't be moved to the Trash", isPresented: Binding(
                get: { !trashFailed.isEmpty }, set: { if !$0 { trashFailed = [] } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(verbatim: trashFailed.joined(separator: "\n"))
            }
            .alert("These notes couldn't be put back. They are in the Trash.", isPresented: Binding(
                get: { !putBackFailed.isEmpty }, set: { if !$0 { putBackFailed = [] } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(verbatim: putBackFailed.joined(separator: "\n"))
            }
    }

    @ViewBuilder
    private var page: some View {
        switch notes.state {
        case .loading:
            VStack(spacing: 0) {
                PageHeader(title) { headerButton }
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        case .missing:
            VStack(spacing: 0) {
                PageHeader(title) { headerButton }
                EmptyPage("The notes folder is gone", symbol: "questionmark.folder",
                          text: "Choose another Murmeli folder in Settings → General.") {
                    Button("Open Settings", action: openSettings)
                }
                .uiProbe(kind == .meetings ? Self.meetingsMissingIdentifier : Self.missingIdentifier)
            }
        case .empty where kind == .meetings:
            VStack(spacing: 0) {
                PageHeader(title) { headerButton }
                EmptyPage("No meetings yet", symbol: "person.2", text: "The meetings you record are listed here.") {
                    Button("Record meeting…") { meetingAction.toggle() }
                        .uiProbe("meetings.emptyRecord")
                }
                .uiProbe(Self.meetingsEmptyIdentifier)
            }
        case .empty where !detail.isNew:
            VStack(spacing: 0) {
                PageHeader(title) { headerButton }
                EmptyPage("No notes yet", symbol: "note.text", text: emptyText) {
                    Button("New note") { detail.newNote() }
                }
                .uiProbe(Self.emptyIdentifier)
            }
        case .empty, .notes:
            // The list as wide as you dragged its edge, within its limits and leaving the note its room (#229, D-120).
            GeometryReader { proxy in
                let page = proxy.size.width
                let listWidth = NotesListWidth.shown(stored: draggedWidth ?? CGFloat(settings.notesListWidth), page: page,
                                                     narrowest: narrowestList)
                HStack(spacing: 0) {
                    list
                        .frame(width: listWidth)
                        .uiProbeFrame("notes.list", item: "list")
                    Rectangle().fill(.look(.separator)).frame(width: NotesListWidth.separator).accessibilityHidden(true)
                        .overlay {
                            NotesSplitHandle(width: listWidth) { width in
                                draggedWidth = NotesListWidth.shown(stored: width, page: page, narrowest: narrowestList)
                            } commit: {
                                if let draggedWidth { settings.notesListWidth = Double(draggedWidth) }
                                draggedWidth = nil
                            }
                            .frame(width: 8)
                        }
                        .zIndex(1)
                    VStack(spacing: 0) {
                        noteActions
                        NoteDetailView(detail: detail, kind: kind)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
    }

    /// The page's name, New note and the search over the list (#214, D-109).
    private var list: some View {
        VStack(spacing: 0) {
            PageHeader(title, scrolled: scrolled, trailingMargin: DesignScale.l) {
                headerButton
            } secondLine: {
                LookSearchField(prompt: kind == .meetings ? "Search meetings" : "Search notes", text: $query)
                    .uiProbeFrame("page.search", item: "field")
            }
            Group {
                if !shown.isEmpty || query.isEmpty {
                    NotesTable(notes: shown, heads: notes.heads, selection: guardedSelection,
                               open: { for note in $0 { notes.open(note) } },
                               reveal: { notes.reveal($0) }, share: share,
                               delete: { delete($0.map(\.fileName)) }, focusRequests: listFocus,
                               scrolled: { scrolled = $0 })
                        .onDisappear { scrolled = false }
                } else {
                    NothingFound()
                        .uiProbe("notes.noResults")
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    /// New note on Notes; on Meetings, Record meeting… as the menu has it, Stop meeting while one records or saves (#240).
    @ViewBuilder
    private var headerButton: some View {
        if kind == .meetings { recordButton } else { newNoteButton }
    }

    private var recordButton: some View {
        Button { meetingAction.toggle() } label: {
            if meetingAction.busy {
                Label("Stop meeting", systemImage: "stop.circle")
            } else {
                Label("Record meeting…", systemImage: "record.circle")
            }
        }
        .buttonStyle(.look(.symbol))
        .help(meetingAction.busy ? "Stop meeting" : "Record meeting…")
        .uiProbeValue("meetings.record", value: meetingAction.busy ? "stop" : "record")
        .uiProbeFrame("page.action", item: "record")
    }

    private var newNoteButton: some View {
        Button {
            if detail.mayLeave() {
                selection = []
                detail.newNote()
            }
        } label: {
            Label("New note", systemImage: "square.and.pencil")
        }
        .buttonStyle(.look(.symbol))
        .help("New note")
        .disabled(!Self.canWrite(notes.state))
        .uiProbe("notes.new")
        .uiProbeFrame("page.action", item: "new")
    }

    /// What you do with the shown note, at its top right.
    private var noteActions: some View {
        HStack(spacing: DesignScale.s) {
            Spacer(minLength: 0)
            Button { detail.dictateHere() } label: {
                if detail.dictation == .intoNote {
                    Label("Stop dictating", systemImage: "mic.fill")
                        .foregroundStyle(.look(.accent))
                        .frame(width: DesignScale.controlHeight, height: DesignScale.controlHeight)
                        .background(.look(.accentSoft), in: RoundedRectangle(cornerRadius: DesignScale.controlRadius, style: .continuous))
                } else {
                    Label("Dictate into this note", systemImage: "mic")
                }
            }
            .help(detail.dictation == .intoNote ? "Stop dictating" : "Dictate into this note")
            .disabled(detail.dictate == nil || detail.dictation != .idle && !detail.canStopDictation
                      || detail.dictation == .idle && (detail.content != .note || !Self.canWrite(notes.state) || detail.isRecording))
            .uiProbe("notes.dictate")
            .uiProbeFrame("page.action", item: "dictate")
            ShareLink(item: detail.text) {
                Label("Share", systemImage: "square.and.arrow.up")
            }
            .help("Share")
            .disabled(detail.content != .note || detail.text.isEmpty)
            .uiProbeFrame("page.action", item: "share")
            Button { delete(Array(selection)) } label: {
                Label("Delete", systemImage: "trash")
            }
            .help("Move to Trash")
            .disabled(selection.isEmpty)
            .uiProbe("notes.delete")
            .uiProbeFrame("page.action", item: "delete")
        }
        .buttonStyle(.look(.symbol))
        .frame(height: DesignScale.controlHeight)
        .padding(.horizontal, DesignScale.l)
        .padding(.top, DesignScale.headerTop)
        .background(WindowDragArea())
    }

    private var all: [VoiceNote.Listed] {
        if case let .notes(list) = notes.state { return list }
        return []
    }

    /// The notes the search found, or all.
    private var shown: [VoiceNote.Listed] {
        guard !query.trimmingCharacters(in: .whitespaces).isEmpty, let matches = notes.matches else { return all }
        return all.filter { matches.contains($0.fileName) }
    }

    /// With the user's own note shortcut, without it when it is off (AC10).
    private var emptyText: LocalizedStringKey {
        if let shortcut = settings.note {
            return "Press \(KeyNames.display(shortcut)) to dictate one, or click New note to write one."
        }
        return "Click New note to write one."
    }

    /// New notes need a folder that is there, not the shortcut (#185); the default folder is made on save.
    static func canWrite(_ state: NotesList.State) -> Bool {
        switch state {
        case .notes, .empty: true
        default: false
        }
    }

    /// Notes go to the Trash, without a question and with Undo (AC6; #216, D-114): the selected ones from the Delete button, the
    /// key and the rows' menu, which chooses the clicked row first. When the shown note goes, the next one in the list is shown, else the
    /// previous, else none; a note that couldn't be moved stays selected. Another shown note stays as it is.
    private func delete(_ names: [String]) {
        // The list may still show the name a note had a moment ago (#285).
        let rename = detail.lastRename
        let names = names.map { name in
            name == rename?.from && !FileManager.default.fileExists(atPath: notes.folder.appendingPathComponent(name).path) ? rename?.to ?? name : name
        }
        let doomed = Set(names)
        guard !doomed.isEmpty else { return }
        let shownName = detail.shownURL?.lastPathComponent
        let showsDoomed = shownName.map(doomed.contains) ?? false
        let list = shown.contains(where: { doomed.contains($0.fileName) }) ? shown : all
        let first = list.firstIndex { doomed.contains($0.fileName) } ?? 0
        let rest = list.filter { !doomed.contains($0.fileName) }
        let (trashed, notMoved) = notes.moveToTrash(names)
        let failed = Set(notMoved)
        trashFailed = notMoved.sorted()
        if !trashed.isEmpty {
            // Redo deletes the notes where Undo put them, which may be under a new name (` 2`).
            let back = BackPlaces()
            undo.deleted(trashed.count == 1 ? String(localized: "Note moved to the Trash")
                             : String(localized: "\(trashed.count) notes moved to the Trash"),
                         undo: {
                             guard back.urls == nil else { return false }
                             back.urls = putBack(trashed)
                             return back.urls?.isEmpty == false
                         },
                         redo: { delete((back.urls ?? trashed.map(\.url)).map(\.lastPathComponent)) })
            listFocus += 1
        }
        if !failed.isEmpty {
            selection = failed
            return
        }
        guard showsDoomed || selection.isSubset(of: doomed) && !selection.isEmpty else {
            selection.subtract(doomed)
            return
        }
        let next = rest.isEmpty ? nil : rest[min(first, rest.count - 1)]
        selection = next.map { [$0.fileName] } ?? []
        detail.show(next.map { [notes.url(of: $0)] } ?? [])
    }

    /// The share picker for a note, also one that isn't shown: its text is read off the main thread.
    private func share(_ note: VoiceNote.Listed, in view: NSView, at rect: NSRect) {
        let url = notes.url(of: note)
        // The open note as typed, also the words not saved yet, as the Share button above shares it.
        if detail.shownURL == url, detail.content == .note {
            guard !detail.text.isEmpty else { return }
            NSSharingServicePicker(items: [detail.text]).show(relativeTo: rect, of: view, preferredEdge: .maxY)
            return
        }
        Task {
            let text = await Task.detached { try? PlainFile.text(of: url) }.value
            guard let text, !text.isEmpty, view.window != nil else { return }
            NSSharingServicePicker(items: [text]).show(relativeTo: rect, of: view, preferredEdge: .maxY)
        }
    }

    /// Undo: the notes are back in their folder, and selected.
    /// Returns where the notes are now.
    private func putBack(_ trashed: [NotesList.Trashed]) -> [URL] {
        // The note being typed is saved before another one is shown.
        let mayShow = detail.mayLeave()
        let (back, failed) = notes.putBack(trashed)
        putBackFailed = failed.sorted()
        if mayShow, !back.isEmpty {
            query = ""
            selection = Set(back.map(\.lastPathComponent))
            detail.show(back)
        }
        return back
    }

    /// The meeting the bar's Open asked for, shown selected once its page is shown (#240, AC10). Only Meetings takes it: Notes,
    /// still shown while the window switches, leaves it.
    private func takeRequest() {
        guard kind == .meetings, let url = notes.requested, notes.kind == kind else { return }
        notes.requested = nil
        guard url != detail.shownURL, detail.mayLeave() else { return }
        query = ""
        selection = [url.lastPathComponent]
        detail.show([url])
    }

    /// Another note is shown once the note shown so far is saved (AC2).
    private var guardedSelection: Binding<Set<String>> {
        Binding(
            get: { selection },
            set: { new in
                guard new != selection else { return }
                let left = detail.shownURL?.lastPathComponent
                guard detail.mayLeave() else {
                    // The table shows the old selection again.
                    let old = selection
                    selection = []
                    DispatchQueue.main.async { selection = old }
                    return
                }
                // Leaving may have given the note's file its new title: the selection goes on with that name (#285).
                var new = new
                if let left, let now = detail.shownURL?.lastPathComponent, now != left, new.remove(left) != nil { new.insert(now) }
                selection = new
                detail.show(new.sorted().map { notes.folder.appendingPathComponent($0) })
            })
    }
}

/// Where Undo put deleted notes back, once it did.
@MainActor
private final class BackPlaces {
    var urls: [URL]?
}

/// The Meetings page's button (#240, D-122): Record meeting… opens the same reminder as the menu, Stop meeting stops the
/// meeting under way. Made before the meeting controller, which `AppDelegate` connects to it afterwards.
@MainActor
final class MeetingAction: ObservableObject {
    /// A meeting records, is paused or saves its last pieces.
    @Published var busy = false
    var toggle: () -> Void = {}
}
