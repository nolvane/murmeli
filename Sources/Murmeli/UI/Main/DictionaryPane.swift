import AppKit
import MurmeliKit
import SwiftUI
import UniformTypeIdentifiers

/// Your words, names and replacement rules, edited here or in the text file (D-18). The main window's Dictionary
/// section (#169, D-86); its switches are in Settings → Dictation, its folder in Settings → General.
struct DictionaryPane: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var dictionaryStore: DictionaryStore
    /// Words from corrections (#77, D-41): which entries Murmeli added, for their AI mark.
    @ObservedObject var corrections: CorrectionStore
    /// How often and when last each entry was used (#109, D-53).
    @ObservedObject var stats: StatsStore
    /// Which list the table shows, kept while Murmeli runs (#198, AC2); the main window keeps it across sections.
    @Binding var kind: DictionaryKind

    @State private var query = ""
    @State private var failure: String?
    /// Bumped by the header's and the empty state's Add button: the table adds a row.
    @State private var addRequests = 0
    /// An entry just added or changed, selected and scrolled to once the file is read back.
    @State private var changedEntry: DictionaryEntry?
    @StateObject private var undo = UndoMessages()
    /// The pack whose words are shown before it is added (#110, D-68).
    @State private var packToAdd: VocabularyPack?

    init(settings: AppSettings, dictionaryStore: DictionaryStore, corrections: CorrectionStore, stats: StatsStore,
         kind: Binding<DictionaryKind> = .constant(.words)) {
        self.settings = settings
        self.dictionaryStore = dictionaryStore
        self.corrections = corrections
        self.stats = stats
        _kind = kind
    }

    private var dictionary: UserDictionary { dictionaryStore.dictionary }

    /// Every entry of the shown list, in the file's order.
    private func allRows(_ kind: DictionaryKind) -> [DictionaryTableRow] {
        let usage = stats.dictionaryUsage
        switch kind {
        case .words:
            return dictionary.terms.map { term in
                let used = usage.entry(forTerm: term)
                return DictionaryTableRow(entry: .term(term), count: used?.count ?? 0, lastUsed: used?.lastUsed,
                                          added: corrections.isAdded(.term(term)))
            }
        case .replacements:
            return dictionary.replacements.map { rule in
                let used = usage.entry(for: rule)
                return DictionaryTableRow(entry: .replacement(rule), count: used?.count ?? 0, lastUsed: used?.lastUsed,
                                          added: corrections.isAdded(.replacement(rule)))
            }
        case .snippets:
            return dictionary.snippets.map {
                DictionaryTableRow(entry: .snippet($0), count: 0, lastUsed: nil, added: false)
            }
        }
    }

    var body: some View {
        let all = allRows(kind)
        let shown = all.filter { DictionarySearch.matches(query, in: $0.fields) }
        let isEmpty = all.isEmpty && addRequests == 0
        VStack(spacing: 0) {
            header(isEmpty: isEmpty)
            notices
            ZStack {
                DictionaryTable(kind: kind, rows: shown, addRequests: addRequests, reveal: changedEntry,
                                isEditable: dictionaryStore.isEditable, save: save, delete: delete, copy: copy, draftEnded: { addRequests = 0 })
                    .uiProbe("dictionary.table", item: kind.rawValue)
                    .uiProbeFrame("dictionary.table", item: "")
                    .opacity(isEmpty ? 0 : 1)
                if isEmpty, dictionaryStore.isUnreadable {
                    // Nothing was read yet: the notice above says why, not "No words yet" (#280).
                    EmptyView()
                } else if isEmpty {
                    emptyState
                } else if shown.isEmpty, !query.trimmingCharacters(in: .whitespaces).isEmpty {
                    NothingFound()
                        .uiProbe("dictionary.noResults")
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            // The table's text lines up with the page's name.
            .padding(.leading, DesignScale.pageMargin - DictionaryTable.textInset)
            .padding(.trailing, DesignScale.pageMargin - DictionaryTable.textInset)
            countLine(all: all)
        }
        .background(.look(.surfaceContent))
        .undoMessage(undo)
        .murmeliLook()
        .uiProbe("dictionary.snippets", item: dictionary.snippets.isEmpty ? "empty" : "\(dictionary.snippets.count)")
        .onChange(of: kind) { query = ""; changedEntry = nil; addRequests = 0 }
        // The folder watcher misses editors that save in place: look again when coming back.
        .onAppear {
            dictionaryStore.reload()
            // The menu's line about added words has been answered.
            corrections.markSeen()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
            dictionaryStore.reload()
        }
        // `demo check` reads which pack would ask instead of showing the sheet, which would take its window onto a display (D-98).
        .sheet(item: Binding(get: { UIProbe.isRecording ? nil : packToAdd }, set: { packToAdd = $0 })) { pack in
            PackSheet(pack: pack, title: Self.title(of: pack),
                      boostedAfter: Self.boostedCount(adding: pack, to: dictionaryStore.dictionary),
                      add: { addPack(pack) }, cancel: { packToAdd = nil })
        }
        .alert(String(localized: "Could not change the dictionary"), isPresented: Binding(
            get: { failure != nil }, set: { if !$0 { failure = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(failure ?? "")
        }
    }

    private var addTitle: LocalizedStringKey {
        switch kind {
        case .words: return "Add word"
        case .replacements: return "Add replacement"
        case .snippets: return "Add snippet"
        }
    }

    private var searchPrompt: LocalizedStringKey {
        switch kind {
        case .words: return "Search words"
        case .replacements: return "Search replacements"
        case .snippets: return "Search snippets"
        }
    }

    /// Add word: a new row at the top, with a search typed before cleared so it shows (AC6).
    private func add() {
        guard dictionaryStore.isEditable else { return }
        query = ""
        addRequests += 1
    }

    /// Another Mac's copy, the unreachable folder and the read-only file, above the table (decision on #198).
    @ViewBuilder private var notices: some View {
        if !dictionaryStore.copies.isEmpty || !dictionaryStore.isEditable {
            VStack(alignment: .leading, spacing: DesignScale.s) {
                ForEach(dictionaryStore.copies, id: \.self) { copy in
                    // A second copy from a sync tool (#121, AC15): nothing is lost without your click.
                    HStack(alignment: .firstTextBaseline) {
                        Label("Another Mac's changes were kept as a second file, \(copy). Merge adds its words, replacements and snippets that are missing here, then moves it to the Trash.",
                              systemImage: "doc.on.doc")
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer()
                        Button("Merge") { merge(copy) }
                        Button("Show in Finder") { dictionaryStore.revealCopy(copy) }
                    }
                    .uiProbe("dictionary.copy")
                }
                if !dictionaryStore.isReachable {
                    Label("This folder can't be reached. Murmeli keeps using the dictionary it loaded last.",
                          systemImage: "exclamationmark.triangle")
                        .fixedSize(horizontal: false, vertical: true)
                        .uiProbe("dictionary.unreachable")
                } else if dictionaryStore.isLinked {
                    Label("The dictionary file in this folder is a link to another file, which Murmeli doesn't follow. Put the file itself there; until then Murmeli keeps the words it has.",
                          systemImage: "exclamationmark.triangle")
                        .fixedSize(horizontal: false, vertical: true)
                        .uiProbe("dictionary.linked")
                } else if dictionaryStore.isUnreadable {
                    Label("The dictionary file can't be read. Murmeli keeps using the words it loaded last.",
                          systemImage: "exclamationmark.triangle")
                        .fixedSize(horizontal: false, vertical: true)
                        .uiProbe("dictionary.unreadable")
                } else if dictionaryStore.isReadOnly {
                    Label("The dictionary file is read-only, so it can't be changed here.", systemImage: "lock")
                        .fixedSize(horizontal: false, vertical: true)
                        .uiProbe("dictionary.readOnly")
                }
            }
            .foregroundStyle(.look(.textSecondary))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, DesignScale.l)
            .padding(.vertical, DesignScale.m)
            .background(.look(.fillRow), in: RoundedRectangle(cornerRadius: DesignScale.groupRadius, style: .continuous))
            .padding(.horizontal, DesignScale.pageMargin)
            .padding(.bottom, DesignScale.l)
        }
    }

    /// The design system's Empty state (AC12), with its own text and button per list.
    private var emptyState: some View {
        let title: LocalizedStringKey, text: LocalizedStringKey, symbol: String
        switch kind {
        case .words: (title, text, symbol) = ("No words yet", "Add names and terms Murmeli should know.", "character.book.closed")
        case .replacements:
            (title, text, symbol) = ("No replacements yet", "Add a word Murmeli should always write another way.", "arrow.left.arrow.right")
        case .snippets:
            (title, text, symbol) = ("No snippets yet", "Add a phrase that pastes text you use often.", "text.insert")
        }
        return EmptyPage(title, symbol: symbol, text: text) {
            Button(addTitle, action: add)
                .disabled(!dictionaryStore.isEditable)
        }
        .uiProbe("dictionary.empty", item: kind.rawValue)
    }

    /// The page's header: the search and Add word, and below Words, Replacements and Snippets, the info button and the menu
    /// with what concerns the whole list (#214, D-109).
    private func header(isEmpty: Bool) -> some View {
        PageHeader(String(localized: "Dictionary")) {
            LookSearchField(prompt: searchPrompt, text: $query).inHeader()
            Button(action: add) { Text(addTitle) }
                // An empty list has the button in its middle, which is then the main one.
                .buttonStyle(.look(isEmpty ? .normal : .main))
                .fixedSize()
                .disabled(!dictionaryStore.isEditable)
                .uiProbe("dictionary.add", item: dictionaryStore.isEditable ? "enabled" : "disabled")
                .uiProbeFrame("page.main", item: "add")
        } secondLine: {
            LookSegments("Show", selection: $kind, choices: DictionaryKind.allCases.map { (title: $0.title, value: $0) })
                .fixedSize()
                .uiProbe("dictionary.kind", item: kind.rawValue)
                .uiProbeFrame("page.segments", item: "kind")
            switch kind {
            case .words: HelpButton(topic: .wordsAndNames)
            case .snippets: HelpButton(topic: .snippets)
            case .replacements: HelpButton(topic: .replacements)
            }
            Spacer(minLength: 0)
            moreMenu
        }
    }

    /// Import… and Export…, the vocabulary packs, Open dictionary file and Show in Finder. A row menu of the app's own (#236): SwiftUI
    /// drew the pack's switch as a gray line and an empty row.
    private var moreMenu: some View {
        let state = VocabularyPack.bundled
            .map { "\($0.id) \(dictionaryStore.dictionary.packs.contains($0.id) ? "on" : "off")" }
            .joined(separator: ",")
        return RowMoreButton(label: Text("More")) { moreActions }
            .uiProbe("dictionary.pack", item: state)
            .uiProbe("dictionary.import", item: dictionaryStore.isEditable ? "enabled" : "disabled")
            .uiProbe("dictionary.export", item: dictionaryStore.isReachable ? "enabled" : "disabled")
            .uiProbeFrame("page.more", item: "menu")
            .uiProbeValue("dictionary.packToAdd", value: packToAdd?.id ?? "")
            .onAppear { if UIProbe.isRecording { RowMenuHooks.header["dictionary"] = { moreActions } } }
            .id(state + kind.rawValue)
    }

    private var moreActions: [[RowAction]] {
        let editable = dictionaryStore.isEditable, reachable = dictionaryStore.isReachable
        let packs = VocabularyPack.bundled.map { pack in
            let on = dictionaryStore.dictionary.packs.contains(pack.id)
            return RowAction(title: Self.menuTitle(of: pack), isOff: !editable, isChecked: on) {
                if on { removePack(pack) } else { packToAdd = pack }
            }
        }
        return [
            [RowAction(title: String(localized: "Import…"), isOff: !editable) { importDictionary() },
             RowAction(title: String(localized: "Export…"), isOff: !reachable) { exportDictionary() }],
            [.header(String(localized: "Vocabulary packs"))] + packs,
            [RowAction(title: String(localized: "Open dictionary file"), isOff: !reachable) { dictionaryStore.open() },
             RowAction(title: String(localized: "Show in Finder"), isOff: !reachable) { dictionaryStore.revealInFinder() }],
        ]
    }

    /// "Developer terms · 126 words": one line, one item.
    static func menuTitle(of pack: VocabularyPack) -> String {
        "\(name(of: pack)) · \(String(localized: "\(pack.words.count) words"))"
    }

    /// How many entries the list has, always in view under the table.
    private func countLine(all: [DictionaryTableRow]) -> some View {
        Text(verbatim: Self.countLine(kind: kind, count: all.count, added: all.filter(\.added).count))
            .font(.look(.help))
            .foregroundStyle(.look(.textSecondary))
            .monospacedDigit()
            .lineLimit(1)
            .uiProbe("dictionary.count", item: "\(all.count)")
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, DesignScale.pageMargin)
            .padding(.vertical, DesignScale.m)
    }

    /// "142 words · 23 added from your corrections".
    static func countLine(kind: DictionaryKind, count: Int, added: Int) -> String {
        let total: String
        switch kind {
        case .words: total = String(localized: "\(count) words")
        case .replacements: total = String(localized: "\(count) replacements")
        case .snippets: total = String(localized: "\(count) snippets")
        }
        guard added > 0 else { return total }
        return total + " · " + String(localized: "\(added) added from your corrections")
    }

    private func save(_ old: DictionaryEntry?, _ new: DictionaryEntry) -> String? {
        do {
            changedEntry = nil
            if let old {
                try dictionaryStore.replace(old, with: new)
            } else {
                try dictionaryStore.add(new)
            }
            // The entry as the file holds it (trimmed), to select it once it shows.
            changedEntry = Self.stored(new, in: dictionaryStore.dictionary)
            if new != old, case .term(let term)? = changedEntry { hintIfOrdinary(term) }
            return nil
        } catch {
            return Self.message(for: error)
        }
    }

    /// Says that a word just saved is also an ordinary one, which will always be written this way (#290, D-152). Looked up off the
    /// main thread, so the next word can be typed meanwhile.
    private func hintIfOrdinary(_ term: String) {
        guard let word = OrdinaryWord.lookUp(term) else { return }
        let isKnown = ScreenWords.knownWordCheck(spokenLanguages: settings.spokenLanguages)
        Task {
            let ordinary = await Task.detached { isKnown(word) }.value
            UIProbe.saw("dictionary.lookedUp", item: term)
            guard ordinary, dictionaryStore.dictionary.terms.contains(term) else { return }
            UIProbe.saw("dictionary.ordinary", item: term)
            undo.say(String(localized: "“\(term)” is also an ordinary word. Murmeli now always writes it this way."),
                     seconds: UndoMessageClock.withUndo)
        }
    }

    /// The entry the dictionary holds for `entry`, found as the file compares them (ignoring case).
    static func stored(_ entry: DictionaryEntry, in dictionary: UserDictionary) -> DictionaryEntry? {
        switch entry {
        case .term(let term):
            let key = term.trimmingCharacters(in: .whitespaces).lowercased()
            return dictionary.terms.first { $0.lowercased() == key }.map { .term($0) }
        case .replacement(let rule):
            let key = rule.pattern.trimmingCharacters(in: .whitespaces).lowercased()
            return dictionary.replacements.first { $0.pattern.lowercased() == key }.map { .replacement($0) }
        case .snippet(let snippet):
            let key = snippet.trigger.trimmingCharacters(in: .whitespaces).lowercased()
            return dictionary.snippets.first { $0.trigger.lowercased() == key }.map { .snippet($0) }
        }
    }

    /// A word itself, what a replacement writes, a snippet's text; one per line (#216, D-115).
    /// A replacement that removes words writes nothing: it adds no empty line, and alone it copies nothing.
    private func copy(_ entries: [DictionaryEntry]) {
        let written = entries.map(\.written).filter { !$0.isEmpty }
        guard !written.isEmpty else { return }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(written.joined(separator: "\n"), forType: .string)
        undo.say(String(localized: "Copied"))
    }

    /// Deletes at once, with Undo (#216, D-114): the entries come back to their place with their counts and their mark.
    private func delete(_ entries: [DictionaryEntry]) {
        let kept = stats.dictionaryUsage.counters(of: entries)
        do {
            let (removal, added) = try corrections.remove(entries)
            UIProbe.saw("dictionary.deleted", item: "\(entries.count)")
            undo.deleted(Self.deletedText(entries), undo: {
                do {
                    // An entry added again by hand meanwhile stays as it is, without the deleted one's counts and mark.
                    let returning = entries.filter { !dictionaryStore.dictionary.holds($0) }
                    let back = try dictionaryStore.restore(removal)
                    stats.restoreDictionaryUsage(kept.counters(of: returning))
                    corrections.restored(added.filter(returning.contains))
                    return back > 0
                } catch {
                    failure = Self.message(for: error)
                    return false
                }
            }, redo: { delete(entries) })
        } catch {
            failure = Self.message(for: error)
        }
    }

    /// "“Murmeltier” deleted", or how many of which kind.
    static func deletedText(_ entries: [DictionaryEntry]) -> String {
        guard entries.count != 1 else {
            return String(localized: "“\(DictionaryKind.fields(of: entries[0])[0])” deleted")
        }
        switch entries.first {
        case .replacement: return String(localized: "\(entries.count) replacements deleted")
        case .snippet: return String(localized: "\(entries.count) snippets deleted")
        default: return String(localized: "\(entries.count) words deleted")
        }
    }

    private func merge(_ copy: String) {
        Task {
            do {
                _ = try await dictionaryStore.mergeCopy(copy)
            } catch {
                failure = Self.message(for: error)
            }
        }
    }

    /// The folder with `~` for your home folder and iCloud Drive by its name.
    static func displayPath(of folder: URL) -> String {
        let path = (folder.path as NSString).abbreviatingWithTildeInPath
        let iCloud = "~/Library/Mobile Documents/com~apple~CloudDocs"
        if path == iCloud { return "iCloud Drive" }
        if path.hasPrefix(iCloud + "/") { return "iCloud Drive" + path.dropFirst(iCloud.count) }
        return path
    }

    /// Adds the entries of a file you pick that your dictionary doesn't have yet, and says how many (#110, D-57).
    private func importDictionary() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.text]
        panel.title = String(localized: "Import dictionary")
        panel.message = String(localized: "Murmeli adds the words, replacements and snippets from this file that your dictionary doesn't have yet.")
        panel.prompt = String(localized: "Import")
        let store = dictionaryStore
        FilePanels.begin(panel) { url in
            Task { @MainActor in
                do {
                    let preview = try await store.previewImport(from: url)
                    // Nothing new: say so. Otherwise show what it adds and add it only on "Add", so a wrong file
                    // never fills the dictionary.
                    guard preview.result.added > 0 || preview.result.packs > 0 else {
                        FilePanels.showAlert(String(localized: "Nothing to import"), Self.summary(of: preview.result),
                                             style: .informational)
                        return
                    }
                    let confirm = NSAlert()
                    confirm.messageText = String(localized: "Add the new entries to your dictionary?")
                    confirm.informativeText = Self.summary(of: preview.result, preview: true)
                    confirm.addButton(withTitle: String(localized: "Add"))
                    confirm.addButton(withTitle: String(localized: "Cancel"))
                    guard confirm.runModal() == .alertFirstButtonReturn else { return }
                    let result = try await store.importEntries(preview)
                    FilePanels.showAlert(String(localized: "Dictionary imported"), Self.summary(of: result),
                                         style: .informational)
                } catch {
                    FilePanels.showAlert(String(localized: "The dictionary could not be imported"), Self.message(for: error))
                }
            }
        }
    }

    /// Saves the dictionary file as it is, comments included, where you choose (#110, D-57).
    private func exportDictionary() {
        let panel = NSSavePanel()
        panel.title = String(localized: "Export dictionary")
        panel.message = String(localized: "A copy of your words, replacements and snippets, in the file format of the dictionary.")
        panel.nameFieldStringValue = String(localized: "Murmeli dictionary") + ".txt"
        panel.directoryURL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
        panel.allowedContentTypes = [.plainText]
        panel.canCreateDirectories = true
        let store = dictionaryStore
        FilePanels.begin(panel) { url in
            Task { @MainActor in
                do {
                    try await store.export(to: url)
                } catch {
                    // Errors of the place you chose are told as they are, not as a problem of the dictionary file.
                    let known = error is DictionaryLocation.Failure
                    FilePanels.showAlert(String(localized: "The dictionary could not be exported"),
                                         known ? Self.message(for: error) : error.localizedDescription)
                }
            }
        }
    }

    /// The counts of an import, or with `preview` of the one you are asked to confirm.
    static func summary(of result: DictionaryFile.ImportResult, preview: Bool = false) -> String {
        var lines = [preview ? String(localized: "New: \(result.added)") : String(localized: "Added: \(result.added)"),
                     String(localized: "Already in your dictionary: \(result.duplicates)")]
        if result.invalid > 0 { lines.append(String(localized: "Not valid: \(result.invalid)")) }
        if result.packs > 0 { lines.append(String(localized: "Vocabulary packs turned on: \(result.packs)")) }
        return lines.joined(separator: "\n")
    }

    /// A pack's name in the interface language (D-68), the one place that names it.
    static func name(of pack: VocabularyPack) -> String {
        switch pack.id {
        case "developer": String(localized: "Developer terms")
        default: pack.id
        }
    }

    static func title(of pack: VocabularyPack) -> LocalizedStringKey { LocalizedStringKey(name(of: pack)) }

    /// How many words would be boosted with `pack` on, counted as the engine counts them.
    static func boostedCount(adding pack: VocabularyPack, to dictionary: UserDictionary) -> Int {
        var withPack = dictionary
        if !withPack.packs.contains(pack.id) { withPack.packs.append(pack.id) }
        return withPack.boostTerms.count
    }

    private func addPack(_ pack: VocabularyPack) {
        packToAdd = nil
        do {
            try dictionaryStore.addPack(pack.id)
        } catch {
            failure = Self.message(for: error)
        }
    }

    private func removePack(_ pack: VocabularyPack) {
        do {
            try dictionaryStore.removePack(pack.id)
        } catch {
            failure = Self.message(for: error)
        }
    }

    static func message(for error: Error) -> String {
        switch error {
        case DictionaryFile.EditError.empty:
            return String(localized: "Enter a word or phrase.")
        case DictionaryFile.EditError.invalidCharacters:
            return String(localized: "It can't start with # or contain -> or →.")
        case DictionaryFile.EditError.duplicateTerm:
            return String(localized: "This word is already in the dictionary.")
        case DictionaryFile.EditError.duplicateRule:
            return String(localized: "There is already a replacement for this.")
        case DictionaryFile.EditError.duplicateSnippet:
            return String(localized: "There is already a snippet for this phrase.")
        case DictionaryFile.EditError.emptyText:
            return String(localized: "Write the text to paste.")
        case DictionaryFile.EditError.notFound:
            return String(localized: "The dictionary file changed in the meantime. Try again.")
        case DictionaryLocation.Failure.unreachable:
            return String(localized: "This folder can't be reached.")
        case DictionaryLocation.Failure.linked:
            return String(localized: "The dictionary file in this folder is a link to another file, which Murmeli doesn't follow. Put the file itself there.")
        case DictionaryLocation.Failure.notDownloaded:
            return String(localized: "The dictionary is still downloading from iCloud. Try again in a moment.")
        case DictionaryStore.EditFailure.notWritable:
            return String(localized: "The dictionary file is read-only.")
        case DictionaryStore.ImportFailure.notText:
            return String(localized: "This file isn't a text file.")
        case DictionaryStore.ImportFailure.noEntries:
            return String(localized: "This file has no words, replacements or snippets.")
        default:
            return String(localized: "The dictionary file could not be saved: \(error.localizedDescription)")
        }
    }
}

/// Every word of a vocabulary pack before it is added, with Cancel and Add (#110, D-68).
struct PackSheet: View {
    let pack: VocabularyPack
    let title: LocalizedStringKey
    let boostedAfter: Int
    let add: () -> Void
    let cancel: () -> Void

    /// Above this many boosted words a dictation may take longer to finish; the pack is added anyway (D-68).
    static let warningCount = 2_000

    var body: some View {
        VStack(alignment: .leading, spacing: DesignScale.m) {
            Text(title).font(.look(.section))
            Text("Murmeli listens for these \(pack.words.count) words and spells them as written. They are not added to your word list, and turning the pack off takes them all out again.")
                .fixedSize(horizontal: false, vertical: true)
            ScrollView {
                Text(verbatim: pack.words.joined(separator: ", "))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(DesignScale.s)
                    .uiProbe("pack.words", item: "\(pack.words.count)")
            }
            .frame(height: 180)
            .background(.look(.fillControl), in: RoundedRectangle(cornerRadius: DesignScale.controlRadius, style: .continuous))
            if boostedAfter > Self.warningCount {
                Label("Murmeli will boost \(boostedAfter) words. Dictation may take a little longer to finish.",
                      systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.look(.textSecondary))
                    .fixedSize(horizontal: false, vertical: true)
                    .uiProbe("pack.warning")
            }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel, action: cancel)
                    .keyboardShortcut(.cancelAction)
                Button("Add", action: add)
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.look(.main))
            }
        }
        .padding(DesignScale.xl)
        .frame(width: 440)
        .murmeliLook()
    }
}
