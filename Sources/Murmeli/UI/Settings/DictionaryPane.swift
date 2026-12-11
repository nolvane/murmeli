import AppKit
import MurmeliKit
import SwiftUI
import UniformTypeIdentifiers

/// Your words, names and replacement rules, edited here or in the text file (D-18).
struct DictionaryPane: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var engine: TranscriptionEngine
    @ObservedObject var dictionaryStore: DictionaryStore
    /// Words from corrections (#77, D-41): which entries Murmeli added, for their AI mark.
    @ObservedObject var corrections: CorrectionStore
    /// How often and when last each entry was used (#109, D-53).
    @ObservedObject var stats: StatsStore

    @State private var selectedTerm: Int?
    @State private var selectedRule: Int?
    @State private var selectedSnippet: Int?
    @State private var editing: DictionaryEditor.Target?
    @State private var failure: String?
    /// An entry just added or changed, to scroll to and select once the file is read back.
    @State private var changedEntry: DictionaryEntry?
    /// The column each list is sorted by; none keeps the file's order. Not stored, like the statistics period.
    @State private var termOrder: [KeyPathComparator<UsageRow>] = []
    @State private var ruleOrder: [KeyPathComparator<UsageRow>] = []
    /// The tables behind the two lists, to scroll a new or changed entry into view (#14).
    @State private var termTable = TableHandle()
    @State private var ruleTable = TableHandle()
    @State private var snippetTable = TableHandle()
    /// The pack whose words are shown before it is added (#110, D-68).
    @State private var packToAdd: VocabularyPack?

    /// The height of each of the three lists: the column titles and three rows, so the pane with words,
    /// replacements and snippets fits the screen in every language (#108, D-50). Longer lists scroll.
    static let listHeight: CGFloat = 96

    private var terms: [String] { dictionaryStore.dictionary.terms }
    private var rules: [DictionaryReplacement] { dictionaryStore.dictionary.replacements }
    private var snippets: [DictionarySnippet] { dictionaryStore.dictionary.snippets }
    private var snippetRows: [SnippetRow] {
        snippets.enumerated().map { SnippetRow(id: $0.offset, snippet: $0.element) }
    }

    private var termRows: [UsageRow] {
        let rows = terms.enumerated().map { index, term in
            UsageRow(id: index, text: term, usage: stats.dictionaryUsage.entry(forTerm: term))
        }
        return termOrder.isEmpty ? rows : rows.sorted(using: termOrder)
    }

    private var ruleRows: [UsageRow] {
        let rows = rules.enumerated().map { index, rule in
            UsageRow(id: index, text: rule.pattern, usage: stats.dictionaryUsage.entry(for: rule))
        }
        return ruleOrder.isEmpty ? rows : rows.sorted(using: ruleOrder)
    }

    var body: some View {
        SettingsPane(innerScrolling: true) {
            Section {
                VStack(alignment: .leading, spacing: DesignScale.s) {
                    Group {
                        Table(termRows, selection: $selectedTerm, sortOrder: $termOrder) {
                            TableColumn("Word or name", value: \.text) { row in
                                HStack {
                                    Text(row.text)
                                    if corrections.isAdded(.term(row.text)) {
                                        Spacer()
                                        AddedMark { removeAdded(.term(row.text)) }
                                    }
                                }
                                .background(PersistentScrollBar(table: termTable))
                            }
                            UsageRow.countColumn
                            UsageRow.lastUsedColumn
                        }
                        .dictionaryTable(isEmpty: terms.isEmpty, emptyText: "No words yet")
                        .contextMenu(forSelectionType: Int.self) { selection in
                            if let index = selection.first, terms.indices.contains(index) {
                                Button("Edit…") { editing = .term(terms[index]) }
                                Button("Remove") { remove(.term(terms[index])) }
                            }
                        } primaryAction: { selection in
                            if let index = selection.first, terms.indices.contains(index) { editing = .term(terms[index]) }
                        }
                        .onDeleteCommand { removeSelectedTerm() }
                        .scrollsInForm(height: Self.listHeight)
                        .onChange(of: selectedTerm) { _, index in
                            if index != nil { termTable.scrollToSelection() }
                        }
                    }
                    AddRemoveButtons(canRemove: selectedTerm != nil,
                                     add: { editing = .newTerm }, remove: removeSelectedTerm)
                        .disabled(!dictionaryStore.isReachable)
                }
            } header: {
                // The packs sit in the header, as import and export do, so they take no row (D-50, D-68).
                SectionHeader(title: "Words and names", count: terms.count, help: .wordsAndNames) { packMenu }
            } footer: {
                Text("Murmeli listens for these and spells them exactly as written. Double-click an entry to change it.")
                    .settingsFootnote()
            }

            Section {
                VStack(alignment: .leading, spacing: DesignScale.s) {
                    Group {
                        Table(ruleRows, selection: $selectedRule, sortOrder: $ruleOrder) {
                            TableColumn("Replacement", value: \.text) { row in
                                let rule = rules.indices.contains(row.id) ? rules[row.id] : nil
                                HStack {
                                    if let rule {
                                        ReplacementRow(rule: rule)
                                        if corrections.isAdded(.replacement(rule)) {
                                            Spacer()
                                            AddedMark { removeAdded(.replacement(rule)) }
                                        }
                                    }
                                }
                                .background(PersistentScrollBar(table: ruleTable))
                            }
                            UsageRow.countColumn
                            UsageRow.lastUsedColumn
                        }
                        .dictionaryTable(isEmpty: rules.isEmpty, emptyText: "No replacements yet")
                        .contextMenu(forSelectionType: Int.self) { selection in
                            if let index = selection.first, rules.indices.contains(index) {
                                Button("Edit…") { editing = .rule(rules[index]) }
                                Button("Remove") { remove(.replacement(rules[index])) }
                            }
                        } primaryAction: { selection in
                            if let index = selection.first, rules.indices.contains(index) { editing = .rule(rules[index]) }
                        }
                        .onDeleteCommand { removeSelectedRule() }
                        .scrollsInForm(height: Self.listHeight)
                        .onChange(of: selectedRule) { _, index in
                            if index != nil { ruleTable.scrollToSelection() }
                        }
                    }
                    AddRemoveButtons(canRemove: selectedRule != nil,
                                     add: { editing = .newRule }, remove: removeSelectedRule)
                        .disabled(!dictionaryStore.isReachable)
                }
            } header: {
                SectionHeader(title: "Replacements", count: rules.count)
            } footer: {
                Text("Applied to the text after you speak, as whole words. Write \\n for a line break and \\t for a tab. \u{201C}New line\u{201D}, \u{201C}new paragraph\u{201D} and spoken signs such as \u{201C}comma\u{201D} said on their own work without an entry.")
                    .settingsFootnote()
            }

            // Snippets (#108, D-56). Stays after the words, whose table the UI check finds first.
            Section {
                VStack(alignment: .leading, spacing: DesignScale.s) {
                    Group {
                        Table(snippetRows, selection: $selectedSnippet) {
                            TableColumn("When you say") { row in
                                Text(row.snippet.trigger)
                                    .lineLimit(1)
                                    .background(PersistentScrollBar(table: snippetTable))
                            }
                            .width(min: 90, ideal: 130, max: 200)
                            TableColumn("Murmeli pastes") { row in
                                Text(row.preview).lineLimit(1).foregroundStyle(.secondary)
                            }
                        }
                        .dictionaryTable(isEmpty: snippets.isEmpty, emptyText: "No snippets yet")
                        .uiProbe("dictionary.snippets", item: snippets.isEmpty ? "empty" : "\(snippets.count)")
                        .contextMenu(forSelectionType: Int.self) { selection in
                            if let index = selection.first, snippets.indices.contains(index) {
                                Button("Edit…") { editing = .snippet(snippets[index]) }
                                Button("Remove") { remove(.snippet(snippets[index])) }
                            }
                        } primaryAction: { selection in
                            if let index = selection.first, snippets.indices.contains(index) {
                                editing = .snippet(snippets[index])
                            }
                        }
                        .onDeleteCommand { removeSelectedSnippet() }
                        .scrollsInForm(height: Self.listHeight)
                        .onChange(of: selectedSnippet) { _, index in
                            if index != nil { snippetTable.scrollToSelection() }
                        }
                    }
                    AddRemoveButtons(canRemove: selectedSnippet != nil,
                                     add: { editing = .newSnippet }, remove: removeSelectedSnippet)
                        .disabled(!dictionaryStore.isReachable)
                }
            } header: {
                // The explanation sits behind the info button: the pane must keep fitting the screen (D-50).
                SectionHeader(title: "Snippets", count: snippets.count, help: .snippets)
            }

            Section {
                LabeledContent("Word boost") { Text(vocabularyStatus).foregroundStyle(.secondary) }
                Toggle(isOn: $settings.useScreenWords) {
                    DetailLabel(title: "Use words on screen",
                                detail: "Names in the windows on your screen. Never passwords, nothing saved.",
                                beta: true, help: .wordsOnScreen)
                }
                Toggle(isOn: $settings.learnFromCorrections) {
                    DetailLabel(title: "Add words from my corrections",
                                detail: "Words you correct twice right after dictating. Only the word pair is kept, for 30 days.",
                                help: .corrections)
                }
                .uiProbe("dictionary.corrections")
                LabeledContent("Folder") {
                    Text(verbatim: Self.displayPath(of: dictionaryStore.fileURL.deletingLastPathComponent()))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .help(Text(verbatim: dictionaryStore.fileURL.deletingLastPathComponent().path))
                }
                ForEach(dictionaryStore.copies, id: \.self) { copy in
                    // A second copy from a sync tool (#121, AC15): nothing is lost without your click.
                    VStack(alignment: .leading, spacing: DesignScale.s) {
                        Label("Another Mac's changes were kept as a second file, \(copy). Merge adds its words, replacements and snippets that are missing here, then moves it to the Trash.",
                              systemImage: "doc.on.doc")
                            .fixedSize(horizontal: false, vertical: true)
                        HStack {
                            Button("Merge") { merge(copy) }
                            Button("Show in Finder") { dictionaryStore.revealCopy(copy) }
                        }
                    }
                    .uiProbe("dictionary.copy")
                }
                if !dictionaryStore.isReachable {
                    Label("This folder can't be reached. Murmeli keeps using the dictionary it loaded last.",
                          systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                // One row where the buttons fit, so the pane with its three lists still fits the screen (#108, D-50);
                // two rows where they don't, as with "Use default folder" or a longer language. Import and export
                // share one small menu button, so they need no row of their own (#110).
                ViewThatFits(in: .horizontal) {
                    HStack {
                        fileButtons
                        Spacer(minLength: 12)
                        folderButtons
                    }
                    VStack(alignment: .leading, spacing: DesignScale.m) {
                        HStack { fileButtons; Spacer() }
                        HStack { folderButtons; Spacer() }
                    }
                }
            } header: {
                HStack {
                    Text("Dictionary file")
                    Spacer()
                    // In the header, so it takes no row of the pane, which must fit the screen (D-50).
                    transferMenu
                }
            } footer: {
                Text("Everything above is saved in one plain text file that any text editor can open. Changes you save there apply right away. Choose a folder in iCloud Drive to use the same dictionary on your other Macs.")
                    .settingsFootnote()
            }
        }
        // The folder watcher misses editors that save in place: look again when coming back.
        .onAppear {
            dictionaryStore.reload()
            // The menu's line about added words has been answered.
            corrections.markSeen()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
            dictionaryStore.reload()
        }
        .onChange(of: dictionaryStore.dictionary) {
            // A new or changed entry is selected, which scrolls it into view (#14); anything else clears the
            // selection, since the indexes may have moved.
            switch changedEntry {
            case .term(let term)?:
                selectedTerm = terms.firstIndex(of: term)
                selectedRule = nil
                selectedSnippet = nil
            case .replacement(let rule)?:
                selectedRule = rules.firstIndex(of: rule)
                selectedTerm = nil
                selectedSnippet = nil
            case .snippet(let snippet)?:
                selectedSnippet = snippets.firstIndex(of: snippet)
                selectedTerm = nil
                selectedRule = nil
            case nil:
                selectedTerm = nil
                selectedRule = nil
                selectedSnippet = nil
            }
            changedEntry = nil
        }
        .sheet(item: $packToAdd) { pack in
            PackSheet(pack: pack, title: Self.title(of: pack),
                      boostedAfter: Self.boostedCount(adding: pack, to: dictionaryStore.dictionary),
                      add: { addPack(pack) }, cancel: { packToAdd = nil })
        }
        .sheet(item: $editing) { target in
            DictionaryEditor(target: target) { old, new in
                do {
                    changedEntry = new
                    if let old {
                        try dictionaryStore.replace(old, with: new)
                    } else {
                        try dictionaryStore.add(new)
                    }
                    return nil
                } catch {
                    changedEntry = nil
                    return Self.message(for: error)
                }
            }
        }
        .alert(String(localized: "Could not change the dictionary"), isPresented: Binding(
            get: { failure != nil }, set: { if !$0 { failure = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(failure ?? "")
        }
    }

    /// D-25: the chosen folder's own dictionary counts; an empty folder gets a copy of this one.
    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = dictionaryStore.fileURL.deletingLastPathComponent()
        panel.prompt = String(localized: "Use this folder")
        panel.message = String(localized: "Murmeli uses the dictionary in this folder, or puts a copy of yours there.")
        guard panel.runModal() == .OK, let folder = panel.url else { return }
        let isDefault = dictionaryStore.isDefaultFolder(folder)
        do {
            try dictionaryStore.choose(folder, settings: settings)
        } catch {
            failure = isDefault
                ? String(localized: "The shared dictionary could not be copied back, so Murmeli uses this Mac's dictionary as it was.")
                : Self.message(for: error)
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

    private func useDefaultFolder() {
        defer { settings.dictionaryFolder = nil }
        do {
            try dictionaryStore.useDefaultFolder()
        } catch {
            failure = String(localized: "The shared dictionary could not be copied back, so Murmeli uses this Mac's dictionary as it was.")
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

    private func removeSelectedTerm() {
        guard let index = selectedTerm, terms.indices.contains(index) else { return }
        remove(.term(terms[index]))
    }

    private func removeSelectedRule() {
        guard let index = selectedRule, rules.indices.contains(index) else { return }
        remove(.replacement(rules[index]))
    }

    @ViewBuilder private var fileButtons: some View {
        Button("Open dictionary") { dictionaryStore.open() }
            .disabled(!dictionaryStore.isReachable)
        Button("Show in Finder") { dictionaryStore.revealInFinder() }
            .disabled(!dictionaryStore.isReachable)
    }

    /// Vocabulary packs (#110, D-68): each bundled pack with its word count, checked when on. Turning one on shows
    /// its words first; turning it off removes its line.
    private var packMenu: some View {
        let state = VocabularyPack.bundled
            .map { "\($0.id) \(dictionaryStore.dictionary.packs.contains($0.id) ? "on" : "off")" }
            .joined(separator: ",")
        return Menu {
            Section("Vocabulary packs") {
                ForEach(VocabularyPack.bundled) { pack in
                    Toggle(isOn: Binding(
                        get: { dictionaryStore.dictionary.packs.contains(pack.id) },
                        set: { on in if on { packToAdd = pack } else { removePack(pack) } })) {
                        Text(Self.title(of: pack)) + Text(verbatim: " · ") + Text("\(pack.words.count) words")
                    }
                }
            }
        } label: {
            Label("Vocabulary packs", systemImage: "shippingbox")
                .labelStyle(.iconOnly)
        }
        .menuStyle(.button)
        .menuIndicator(.visible)
        .fixedSize()
        .help(Text("Vocabulary packs"))
        .accessibilityLabel(Text("Vocabulary packs"))
        .disabled(!dictionaryStore.isReachable)
        .uiProbe("dictionary.pack", item: state)
        .id(state)
    }

    /// Import and export in the dictionary file's own format (#110, D-57), in one pull-down button.
    private var transferMenu: some View {
        Menu {
            Button("Import…") { importDictionary() }
            Button("Export…") { exportDictionary() }
        } label: {
            Label("Import or export", systemImage: "arrow.up.arrow.down")
                .labelStyle(.iconOnly)
        }
        .menuStyle(.button)
        .menuIndicator(.visible)
        .fixedSize()
        .help(Text("Import or export"))
        .accessibilityLabel(Text("Import or export"))
        .disabled(!dictionaryStore.isReachable)
        .uiProbe("dictionary.transfer")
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

    @ViewBuilder private var folderButtons: some View {
        Button("Choose folder…") { chooseFolder() }
        if dictionaryStore.usesCustomFolder {
            Button("Use default folder") { useDefaultFolder() }
        }
    }

    private func removeSelectedSnippet() {
        guard let index = selectedSnippet, snippets.indices.contains(index) else { return }
        remove(.snippet(snippets[index]))
    }

    /// One click on an added entry's mark: removed, and not added again for 30 days (D-41).
    private func removeAdded(_ entry: DictionaryEntry) {
        do {
            try corrections.remove(entry)
        } catch {
            failure = Self.message(for: error)
        }
    }

    private func remove(_ entry: DictionaryEntry) {
        do {
            try dictionaryStore.remove(entry)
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

    private var vocabularyStatus: String {
        switch engine.vocabularyState {
        case .off:
            guard settings.useScreenWords else { return String(localized: "Add words to turn it on") }
            return engine.keywordModelReady ? String(localized: "On for words on screen") : String(localized: "Preparing…")
        case .loading: return String(localized: "Preparing…")
        case .active(let count):
            // The list shows only your own words, so say when pack words are in the count (D-68).
            return dictionaryStore.dictionary.packWords.isEmpty
                ? String(localized: "On for \(count) words")
                : String(localized: "On for \(count) words, packs included")
        case .failed: return String(localized: "Unavailable, replacements still work")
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
            Text(count, format: .number).foregroundStyle(.secondary)
            accessory()
        }
    }
}

extension SectionHeader where Accessory == EmptyView {
    init(title: LocalizedStringKey, count: Int, help: HelpTopic? = nil) {
        self.init(title: title, count: count, help: help) { EmptyView() }
    }
}

/// Marks an entry Murmeli added from your corrections, with a button that removes it (D-41).
private struct AddedMark: View {
    let remove: () -> Void

    var body: some View {
        HStack(spacing: DesignScale.xs) {
            Image(systemName: "sparkles")
                .foregroundStyle(.secondary)
                .help(Text("Added from your corrections"))
                .accessibilityLabel(Text("Added from your corrections"))
            Button(action: remove) {
                Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
            }
            .buttonStyle(.borderless)
            .help(Text("Remove"))
            .accessibilityLabel(Text("Remove"))
            .uiProbe("dictionary.removeAdded")
        }
    }
}

private struct ReplacementRow: View {
    let rule: DictionaryReplacement

    var body: some View {
        HStack(spacing: DesignScale.s) {
            Text(rule.pattern)
            Image(systemName: "arrow.right")
                .imageScale(.small)
                .foregroundStyle(.secondary)
                .accessibilityLabel(Text("becomes"))
            if rule.replacement.isEmpty {
                Text("removes the words").foregroundStyle(.secondary)
            } else if rule.isCommand {
                // Line breaks and tabs as symbols: ↵ for each line break, ⇥ for each tab.
                Text(rule.replacement.map { $0 == "\t" ? "⇥" : "↵" }.joined())
                    .accessibilityLabel(Text(rule.replacement.contains("\t") ? "Tab" : "Line break"))
            } else {
                Text(UserDictionary.escape(rule.replacement))
            }
        }
        .lineLimit(1)
    }
}

/// A snippet in its table: the phrase, and the text's first line (#108).
struct SnippetRow: Identifiable {
    let id: Int
    let snippet: DictionarySnippet

    var preview: String {
        let lines = snippet.text.split(whereSeparator: \.isNewline)
        let first = lines.first.map(String.init) ?? ""
        return lines.count > 1 ? first + " …" : first
    }
}

struct AddRemoveButtons: View {
    let canRemove: Bool
    let add: () -> Void
    let remove: () -> Void

    var body: some View {
        HStack(spacing: DesignScale.xs) {
            Button(action: add) { Image(systemName: "plus").frame(width: 16, height: 16) }
                .accessibilityLabel(Text("Add"))
            Button(action: remove) { Image(systemName: "minus").frame(width: 16, height: 16) }
                .accessibilityLabel(Text("Remove"))
                .disabled(!canRemove)
            Spacer()
        }
        .buttonStyle(.borderless)
    }
}

/// The table behind a SwiftUI `Table`, to scroll its selected row into view (#14): `ScrollViewReader` does not reach
/// the rows of a macOS table.
final class TableHandle {
    weak var tableView: NSTableView?

    /// After SwiftUI has set the selection on the table.
    func scrollToSelection() {
        DispatchQueue.main.async { [weak self] in
            guard let tableView = self?.tableView, tableView.selectedRow >= 0 else { return }
            tableView.scrollRowToVisible(tableView.selectedRow)
        }
    }
}

/// One entry of a dictionary list with how often and when last it was used (#109). Its id is the entry's place
/// in the file, so selection, editing and removing work the same in any sort order.
struct UsageRow: Identifiable {
    let id: Int
    let text: String
    let usage: DictionaryUsage.Entry?

    var count: Int { usage?.count ?? 0 }
    /// Never used sorts as the oldest.
    var lastUsedOrder: Date { usage?.lastUsed ?? .distantPast }

    static var countColumn: TableColumn<UsageRow, KeyPathComparator<UsageRow>, some View, Text> {
        TableColumn("Used", value: \.count) { row in
            Text(row.count, format: .number)
                .monospacedDigit()
                .foregroundStyle(row.count == 0 ? .secondary : .primary)
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .width(min: 40, ideal: 48, max: 70)
    }

    static var lastUsedColumn: TableColumn<UsageRow, KeyPathComparator<UsageRow>, some View, Text> {
        TableColumn("Last used", value: \.lastUsedOrder) { row in
            if let date = row.usage?.lastUsed {
                Text(date, format: .dateTime.day().month(.abbreviated).year())
            } else {
                Text("Never").foregroundStyle(.secondary)
            }
        }
        .width(min: 70, ideal: 96, max: 130)
    }
}

extension View {
    /// A bordered table that scrolls inside the pane (`scrollsInForm`), as `dictionaryList` does for a list.
    func dictionaryTable(isEmpty: Bool, emptyText: LocalizedStringKey) -> some View {
        tableStyle(.bordered(alternatesRowBackgrounds: true))
            .overlay {
                if isEmpty {
                    Text(emptyText).foregroundStyle(.secondary)
                }
            }
    }

    /// A bordered list that scrolls inside the pane (`scrollsInForm`), so a long dictionary never grows
    /// the settings window past the screen.
    func dictionaryList(isEmpty: Bool, emptyText: LocalizedStringKey) -> some View {
        listStyle(.bordered(alternatesRowBackgrounds: true))
            .overlay {
                if isEmpty {
                    Text(emptyText).foregroundStyle(.secondary)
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

/// The sheet that adds or changes a word or a replacement rule.
struct DictionaryEditor: View {
    enum Target: Identifiable {
        case newTerm
        case newRule
        case newSnippet
        case term(String)
        case rule(DictionaryReplacement)
        case snippet(DictionarySnippet)

        var id: String {
            switch self {
            case .newTerm: return "new-term"
            case .newRule: return "new-rule"
            case .newSnippet: return "new-snippet"
            case .term(let term): return "term-\(term)"
            case .rule(let rule): return "rule-\(rule.pattern)-\(rule.replacement)"
            case .snippet(let snippet): return "snippet-\(snippet.trigger)-\(snippet.text)"
            }
        }

        var isRule: Bool {
            switch self {
            case .newRule, .rule: return true
            case .newTerm, .term, .newSnippet, .snippet: return false
            }
        }

        var isSnippet: Bool {
            switch self {
            case .newSnippet, .snippet: return true
            case .newTerm, .term, .newRule, .rule: return false
            }
        }

        var existing: DictionaryEntry? {
            switch self {
            case .newTerm, .newRule, .newSnippet: return nil
            case .term(let term): return .term(term)
            case .rule(let rule): return .replacement(rule)
            case .snippet(let snippet): return .snippet(snippet)
            }
        }
    }

    let target: Target
    /// Saves the change and returns nil, or the reason it failed.
    let save: (_ old: DictionaryEntry?, _ new: DictionaryEntry) -> String?

    @Environment(\.dismiss) private var dismiss
    @State private var left = ""
    @State private var right = ""
    @State private var error: String?

    private var title: LocalizedStringKey {
        switch target {
        case .newTerm: return "Add a word"
        case .term: return "Change a word"
        case .newRule: return "Add a replacement"
        case .rule: return "Change a replacement"
        case .newSnippet: return "Add a snippet"
        case .snippet: return "Change a snippet"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: DesignScale.l) {
            Text(title).font(.headline)
            Form {
                if target.isSnippet {
                    TextField("When you say", text: $left, prompt: Text(verbatim: "my email"))
                    LabeledContent("Murmeli pastes") {
                        TextEditor(text: $right)
                            .font(.body)
                            .frame(height: 96)
                            .scrollContentBackground(.hidden)
                            .padding(DesignScale.xs)
                            .background(Color(nsColor: .textBackgroundColor))
                            .overlay(RoundedRectangle(cornerRadius: DesignScale.controlRadius).stroke(Color.secondary.opacity(0.35)))
                            .uiProbe("dictionary.snippetText")
                    }
                } else if target.isRule {
                    TextField("When the model writes", text: $left, prompt: Text(verbatim: "mac book"))
                    TextField("Write instead", text: $right, prompt: Text(verbatim: "MacBook"))
                } else {
                    TextField("Word or name", text: $left, prompt: Text(verbatim: "Zürichsee"))
                }
            }
            .formStyle(.columns)
            if target.isSnippet {
                Text("Several lines are fine. {date} and {time} become today\u{2019}s date and the time when it is pasted.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if target.isRule {
                Text("Leave it empty to remove the words. Write \\n for a line break and \\t for a tab.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let error {
                Text(error)
                    .font(.callout)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                // In a snippet's text Return starts a new line, so the button has no Return key there.
                Button(target.existing == nil ? "Add" : "Save") { submit() }
                    .keyboardShortcut(target.isSnippet ? nil : .defaultAction)
                    .disabled(left.trimmingCharacters(in: .whitespaces).isEmpty
                              || (target.isSnippet && right.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty))
            }
        }
        .padding(DesignScale.xl)
        .frame(width: 380)
        .onAppear {
            switch target {
            case .term(let term): left = term
            case .rule(let rule):
                left = rule.pattern
                right = UserDictionary.escape(rule.replacement)
            case .snippet(let snippet):
                left = snippet.trigger
                right = snippet.text
            case .newTerm, .newRule, .newSnippet: break
            }
        }
    }

    private func submit() {
        let entry: DictionaryEntry
        if target.isSnippet {
            entry = .snippet(DictionarySnippet(trigger: left, text: right))
        } else if target.isRule {
            entry = .replacement(DictionaryReplacement(pattern: left, replacement: UserDictionary.unescape(right)))
        } else {
            entry = .term(left)
        }
        if let failure = save(target.existing, entry) {
            error = failure
        } else {
            dismiss()
        }
    }
}

/// Keeps the list's scroll bar on screen while it has more entries than fit, so it is clear that there is
/// more (decision on #14). Overlay scroll bars only show while scrolling, and `scrollIndicators(.visible)`
/// does not change that on macOS, so a row sets its list's scroll view to the classic style; with
/// `autohidesScrollers` the bar is gone again when everything fits.
struct PersistentScrollBar: NSViewRepresentable {
    /// Also hands the table a row sits in to this, so the pane can scroll to its selection (#109).
    var table: TableHandle?

    func makeNSView(context: Context) -> NSView {
        let probe = Probe()
        probe.table = table
        return probe
    }
    func updateNSView(_ nsView: NSView, context: Context) { (nsView as? Probe)?.table = table }

    final class Probe: NSView {
        weak var table: TableHandle?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let table, let tableView = enclosingScrollView?.documentView as? NSTableView {
                table.tableView = tableView
            }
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
            Text(title).font(.headline)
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
            .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: DesignScale.controlRadius))
            if boostedAfter > Self.warningCount {
                Label("Murmeli will boost \(boostedAfter) words. Dictation may take a little longer to finish.",
                      systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .uiProbe("pack.warning")
            }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel, action: cancel)
                    .keyboardShortcut(.cancelAction)
                Button("Add", action: add)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(DesignScale.xl)
        .frame(width: 440)
    }
}
