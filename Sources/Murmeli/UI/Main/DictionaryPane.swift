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
                                isEditable: dictionaryStore.isEditable, save: save, delete: delete, restore: restore,
                                removeAdded: removeAdded, draftEnded: { addRequests = 0 })
                    .uiProbe("dictionary.table", item: kind.rawValue)
                    .uiProbeFrame("dictionary.table", item: "")
                    .opacity(isEmpty ? 0 : 1)
                if isEmpty {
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
        .sheet(item: $packToAdd) { pack in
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

    /// Import… and Export…, the vocabulary packs, Open dictionary file and Show in Finder.
    private var moreMenu: some View {
        let state = VocabularyPack.bundled
            .map { "\($0.id) \(dictionaryStore.dictionary.packs.contains($0.id) ? "on" : "off")" }
            .joined(separator: ",")
        return Menu {
            Button("Import…") { importDictionary() }
                .disabled(!dictionaryStore.isEditable)
            Button("Export…") { exportDictionary() }
                .disabled(!dictionaryStore.isReachable)
            Divider()
            Section("Vocabulary packs") {
                ForEach(VocabularyPack.bundled) { pack in
                    Toggle(isOn: Binding(
                        get: { dictionaryStore.dictionary.packs.contains(pack.id) },
                        set: { on in if on { packToAdd = pack } else { removePack(pack) } })) {
                        Text(Self.title(of: pack)) + Text(verbatim: " · ") + Text("\(pack.words.count) words")
                    }
                    .disabled(!dictionaryStore.isEditable)
                }
            }
            Divider()
            Button("Open dictionary file") { dictionaryStore.open() }
                .disabled(!dictionaryStore.isReachable)
            Button("Show in Finder") { dictionaryStore.revealInFinder() }
                .disabled(!dictionaryStore.isReachable)
        } label: {
            Label("More", systemImage: "ellipsis")
        }
        .lookMenu(.symbol)
        .help(Text("More"))
        .accessibilityLabel(Text("More"))
        .uiProbe("dictionary.pack", item: state)
        .uiProbe("dictionary.import", item: dictionaryStore.isEditable ? "enabled" : "disabled")
        .uiProbe("dictionary.export", item: dictionaryStore.isReachable ? "enabled" : "disabled")
        .uiProbeFrame("page.more", item: "menu")
        .id(state + kind.rawValue)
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
            return nil
        } catch {
            return Self.message(for: error)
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

    private func delete(_ entries: [DictionaryEntry]) -> DictionaryFile.Removal? {
        do {
            return try dictionaryStore.remove(entries)
        } catch {
            failure = Self.message(for: error)
            return nil
        }
    }

    private func restore(_ removal: DictionaryFile.Removal) {
        do {
            try dictionaryStore.restore(removal)
        } catch {
            failure = Self.message(for: error)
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

    /// A pack's name in the interface language (D-68).
    static func title(of pack: VocabularyPack) -> LocalizedStringKey {
        switch pack.id {
        case "developer": return "Developer terms"
        default: return LocalizedStringKey(pack.id)
        }
    }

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

    /// One click on an added entry's mark: removed, and not added again for 30 days (D-41).
    private func removeAdded(_ entry: DictionaryEntry) {
        do {
            try corrections.remove(entry)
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

struct SectionHeader<Accessory: View>: View {
    let title: LocalizedStringKey
    let count: Int
    var help: HelpTopic?
    /// A small control after the count, such as the vocabulary pack menu (D-68).
    @ViewBuilder var accessory: () -> Accessory

    var body: some View {
        HStack {
            Text(title)
            if let help { HelpButton(topic: help) }
            Spacer()
            Text(count, format: .number).foregroundStyle(.look(.textSecondary))
            accessory()
        }
    }
}

extension SectionHeader where Accessory == EmptyView {
    init(title: LocalizedStringKey, count: Int, help: HelpTopic? = nil) {
        self.init(title: title, count: count, help: help) { EmptyView() }
    }
}

extension View {
    /// A bordered list that scrolls inside the pane (`scrollsInForm`), so a long dictionary never grows
    /// the settings window past the screen.
    func dictionaryList(isEmpty: Bool, emptyText: LocalizedStringKey) -> some View {
        listStyle(.bordered(alternatesRowBackgrounds: true))
            .overlay {
                if isEmpty {
                    Text(emptyText).foregroundStyle(.look(.textSecondary))
                }
            }
    }

    /// A grouped form turns off scrolling for a list placed in it, so a list taller than 120 pt could not
    /// be scrolled (#14). A scroll view of the same height around it gives the list its own scrolling back;
    /// the outer one never scrolls itself, because its content is exactly as tall.
    func scrollsInForm(height: CGFloat = 120) -> some View {
        ScrollView {
            frame(height: height)
        }
        .scrollIndicators(.never)
        .frame(height: height)
    }
}

/// Keeps the list's scroll bar on screen while it has more entries than fit, so it is clear that there is
/// more (decision on #14). Overlay scroll bars only show while scrolling, and `scrollIndicators(.visible)`
/// does not change that on macOS, so a row sets its list's scroll view to the classic style; with
/// `autohidesScrollers` the bar is gone again when everything fits.
/// The table behind a SwiftUI `Table`, to scroll its selected row into view (#14).
final class TableHandle {
    weak var tableView: NSTableView?
}

struct PersistentScrollBar: NSViewRepresentable {
    /// Also hands the table a row sits in to this, so the pane can scroll to its selection (#109).
    var table: TableHandle?

    func makeNSView(context: Context) -> NSView {
        let probe = Probe()
        probe.table = table
        return probe
    }
    func updateNSView(_ nsView: NSView, context: Context) {
        guard let probe = nsView as? Probe else { return }
        probe.table = table
        // A row can reach its table after it reached the window; linked again once it is placed.
        DispatchQueue.main.async { probe.link() }
    }

    final class Probe: NSView {
        weak var table: TableHandle?

        func link() {
            if let table, table.tableView == nil, let tableView = enclosingScrollView?.documentView as? NSTableView {
                table.tableView = tableView
            }
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            link()
            guard let scrollView = enclosingScrollView, scrollView.scrollerStyle != .legacy else { return }
            scrollView.scrollerStyle = .legacy
            scrollView.autohidesScrollers = true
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
