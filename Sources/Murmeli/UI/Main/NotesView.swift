import AppKit
import Combine
import MurmeliKit
import SwiftUI

/// The voice notes in the notes folder (#118, D-54), listed by file name only: no note's text is read.
@MainActor
final class NotesList: ObservableObject {
    enum State: Equatable {
        case loading
        /// No note shortcut is set.
        case off
        /// A chosen folder that is gone; it is not created.
        case missing
        case empty
        case notes([VoiceNote.Listed])
    }

    @Published private(set) var state: State = .loading

    private let settings: AppSettings
    private let noteStore: NoteStore
    private let open: (URL) -> Void
    private let reveal: (URL) -> Void
    private var cancellables: Set<AnyCancellable> = []
    private var generation = 0

    /// `open` and `reveal` are NSWorkspace's, replaced in `demo check`.
    init(settings: AppSettings, noteStore: NoteStore,
         open: @escaping (URL) -> Void = { NSWorkspace.shared.open($0) },
         reveal: @escaping (URL) -> Void = { NSWorkspace.shared.activateFileViewerSelecting([$0]) }) {
        self.settings = settings
        self.noteStore = noteStore
        self.open = open
        self.reveal = reveal
        // A note saved while the window is open, or another folder or shortcut, lists again.
        noteStore.$lastNote.dropFirst()
            .sink { [weak self] _ in self?.reload() }
            .store(in: &cancellables)
        settings.$note.combineLatest(settings.$notesFolder).dropFirst()
            .sink { [weak self] _ in DispatchQueue.main.async { self?.reload() } }
            .store(in: &cancellables)
    }

    var folder: URL { noteStore.folder }

    func url(of note: VoiceNote.Listed) -> URL { folder.appendingPathComponent(note.fileName) }

    func open(_ note: VoiceNote.Listed) { open(url(of: note)) }

    func reveal(_ note: VoiceNote.Listed) { reveal(url(of: note)) }

    func showFolder() { noteStore.showFolder() }

    /// Lists the folder off the main thread (D-31); names and creation dates only.
    func reload() {
        // A listing still running is dropped by every reload, also one that ends as off.
        generation += 1
        guard settings.note != nil else {
            state = .off
            return
        }
        let current = generation
        let folder = folder
        let chosen = !noteStore.usesDefaultFolder
        Task.detached {
            let state = Self.list(folder, chosen: chosen)
            await MainActor.run { [weak self] in
                guard let self, current == self.generation else { return }
                self.state = state
            }
        }
    }

    nonisolated private static func list(_ folder: URL, chosen: Bool) -> State {
        var isFolder: ObjCBool = false
        guard FileManager.default.fileExists(atPath: folder.path, isDirectory: &isFolder), isFolder.boolValue else {
            // The default folder is made with the first note; a chosen one that is gone is said so.
            return chosen ? .missing : .empty
        }
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: [.creationDateKey], options: [.skipsHiddenFiles])) ?? []
        let files = urls.map { url in
            (name: url.lastPathComponent,
             created: (try? url.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast)
        }
        let notes = VoiceNote.listed(files)
        return notes.isEmpty ? .empty : .notes(notes)
    }
}

struct NotesView: View {
    @ObservedObject var notes: NotesList
    let openSettings: () -> Void

    @State private var selection: Set<String> = []

    static let rowIdentifier = "notes.row"
    static let offIdentifier = "notes.off"
    static let missingIdentifier = "notes.missing"
    static let emptyIdentifier = "notes.empty"

    var body: some View {
        content
            .frame(minWidth: 460, minHeight: 360)
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        notes.showFolder()
                    } label: {
                        Label("Show notes folder", systemImage: "folder")
                    }
                    .help("Show notes folder")
                    .disabled(notes.state == .off || notes.state == .missing)
                }
            }
            .onAppear { notes.reload() }
            // Notes added in Finder appear when you come back to the main window (not to another window).
            .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { notification in
                if (notification.object as? NSWindow)?.contentViewController is NSHostingController<MainWindowView> {
                    notes.reload()
                }
            }
    }

    @ViewBuilder
    private var content: some View {
        switch notes.state {
        case .loading:
            ProgressView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .off:
            ContentUnavailableView {
                Label("Voice notes are off", systemImage: "note.text")
            } description: {
                Text("Set a shortcut for voice notes in Settings → Dictation. Each note is saved as a file you can open here.")
            } actions: {
                Button("Open Settings", action: openSettings)
            }
            .frame(maxHeight: .infinity)
            .uiProbe(Self.offIdentifier)
        case .missing:
            ContentUnavailableView {
                Label("The notes folder is gone", systemImage: "questionmark.folder")
            } description: {
                Text("Choose another folder for voice notes in Settings → Dictation.")
            } actions: {
                Button("Open Settings", action: openSettings)
            }
            .frame(maxHeight: .infinity)
            .uiProbe(Self.missingIdentifier)
        case .empty:
            ContentUnavailableView(
                "No notes yet", systemImage: "note.text",
                description: Text("Your voice notes appear here."))
                .frame(maxHeight: .infinity)
                .uiProbe(Self.emptyIdentifier)
        case .notes(let list):
            List(list, id: \.fileName, selection: $selection) { note in
                row(note)
            }
            .listStyle(.inset)
            .contextMenu(forSelectionType: String.self) { names in
                if let note = list.first(where: { names.first == $0.fileName }) {
                    Button("Open") { notes.open(note) }
                    Button("Show in Finder") { notes.reveal(note) }
                }
            } primaryAction: { names in
                // Double-click or Return opens the note in its default app.
                for note in list where names.contains(note.fileName) { notes.open(note) }
            }
        }
    }

    private func row(_ note: VoiceNote.Listed) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(verbatim: note.title)
                .lineLimit(2)
            Text(verbatim: note.date.formatted(date: .complete, time: .shortened))
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 3)
        .uiProbe(Self.rowIdentifier, item: note.fileName)
    }
}
