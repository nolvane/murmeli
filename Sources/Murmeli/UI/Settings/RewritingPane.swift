import AppKit
import MurmeliKit
import SwiftUI

/// Rewriting by app (#38, beta, off by default): the switch, the model and the apps with their style.
struct RewritingPane: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var model: RewriteModel
    /// Frees the model before its file is removed or the feature is turned off.
    let unloadModel: () -> Void

    @State private var confirmingDownload = false
    @State private var selection: String?
    @State private var refused: String?
    @State private var websiteSelection: String?
    /// The address typed into the new website row, or nil when there is none (#198: added in place, no sheet).
    @State private var newWebsite: String?
    @State private var websiteError: LocalizedStringKey?
    @FocusState private var newWebsiteFocused: Bool
    /// The rule to scroll into view once its row exists.
    @State private var revealApp: String?
    @State private var revealWebsite: String?
    /// The tables behind the two lists, to scroll a new row into view (as the Dictionary did, #109).
    @State private var appsTable = TableHandle()
    @State private var websitesTable = TableHandle()

    /// Six rows before a list scrolls (#198, AC21): a row is its style's pop-up menu with the list's room around it, plus
    /// the list's insets.
    static let listHeight: CGFloat = 6 * (DesignScale.controlHeight + 8) + 12

    var body: some View {
        SettingsPane(innerScrolling: true) {
            Section {
                Toggle(isOn: enabled) {
                    DetailLabel(title: "Rewrite by app",
                                detail: "Rewrites dictations in the apps and websites below before pasting.",
                                beta: true, help: .rewriting)
                }
                .settingsItem(.rewriteByApp)
                LabeledContent("Language model") { modelStatus }
                .settingsItem(.languageModel)
                Label("Rewriting uses about 3 GB of memory. The model is loaded when you press the shortcut in an app below or for a voice note, and freed after 10 minutes without a rewrite.",
                      systemImage: "memorychip")
                    .foregroundStyle(.look(.textSecondary))
                    .fixedSize(horizontal: false, vertical: true)
                // What the 10 minutes mean for the time until the text appears (#81).
                Label("A rewrite adds about a second after you let go. After 10 minutes without a rewrite the model loads again while you speak, so the first one can take a moment longer.",
                      systemImage: "timer")
                    .foregroundStyle(.look(.textSecondary))
                    .fixedSize(horizontal: false, vertical: true)
                if !model.hasComfortableMemory {
                    Label("This Mac has less than 16 GB of memory. Rewriting may slow it down.",
                          systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.look(.textSecondary))
                        .fixedSize(horizontal: false, vertical: true)
                }
            } footer: {
                Text("German, French, Italian and English are rewritten. Other languages and password fields are pasted as you dictated them, and so is a rewrite that changes a number or a name or takes too long.")
                    .settingsFootnote()
            }

            Section {
                VStack(alignment: .leading, spacing: DesignScale.s) {
                    List(selection: $selection) {
                        ForEach($settings.appTemplates) { $template in
                            StyleRow(icon: Image(nsImage: AppIcons.icon(for: template.bundleID)), name: template.appName,
                                     style: $template.style)
                                .tag(template.bundleID).background(PersistentScrollBar(table: appsTable))
                        }
                    }
                    .dictionaryList(isEmpty: settings.appTemplates.isEmpty, emptyText: "No apps yet")
                    .onDeleteCommand(perform: removeSelected)
                    .background(ListTableFinder(handle: appsTable))
                    .onChange(of: revealApp) { _, id in
                        guard let id else { return }
                        revealApp = nil
                        reveal(row: settings.appTemplates.firstIndex { $0.bundleID == id }, in: appsTable,
                               rows: settings.appTemplates.count)
                    }
                    .scrollsInForm(height: Self.listHeight)
                    .uiProbe("rewriting.apps")
                    HStack(spacing: DesignScale.xs) {
                        Menu {
                            ForEach(Self.runningApps(excluding: settings.appTemplates), id: \.bundleID) { app in
                                Button(app.name) { add(bundleID: app.bundleID, name: app.name) }
                            }
                            if !Self.runningApps(excluding: settings.appTemplates).isEmpty { Divider() }
                            Button("Other app…", action: chooseApp)
                        } label: {
                            Image(systemName: "plus")
                        }
                        .lookMenu(.symbol)
                        .accessibilityLabel(Text("Add"))
                        Button(action: removeSelected) { Image(systemName: "minus") }
                            .accessibilityLabel(Text("Remove"))
                            .disabled(selection == nil)
                        Spacer()
                    }
                    .buttonStyle(.look(.symbol))
                }
            } header: {
                SectionHeader(title: "Apps", count: settings.appTemplates.count)
                    .settingsItem(.appRules)
            } footer: {
                Text("Formal uses the polite form of address, informal the familiar one, short keeps only the facts, precise writes complete, unambiguous sentences (no legal review), developer writes terms and commands the way you type them. Password apps can't be added.")
                    .settingsFootnote()
            }

            // Website rules (#79, D-40): in a browser, the page's rule wins over the browser's.
            Section {
                VStack(alignment: .leading, spacing: DesignScale.s) {
                    List(selection: $websiteSelection) {
                        ForEach($settings.websiteTemplates) { $template in
                            StyleRow(icon: Image(systemName: "globe"), name: template.host, style: $template.style)
                                .tag(template.host).background(PersistentScrollBar(table: websitesTable))
                        }
                        if newWebsite != nil { newWebsiteRow.background(PersistentScrollBar(table: websitesTable)) }
                    }
                    .dictionaryList(isEmpty: settings.websiteTemplates.isEmpty && newWebsite == nil,
                                    emptyText: "No websites yet")
                    .onDeleteCommand(perform: removeSelectedWebsite)
                    .background(ListTableFinder(handle: websitesTable))
                    .onChange(of: revealWebsite) { _, id in
                        guard let id else { return }
                        revealWebsite = nil
                        let row = id == Self.newWebsiteID ? settings.websiteTemplates.count
                            : settings.websiteTemplates.firstIndex { $0.host == id }
                        reveal(row: row, in: websitesTable, focus: id == Self.newWebsiteID,
                               rows: settings.websiteTemplates.count + (newWebsite == nil ? 0 : 1))
                    }
                    .scrollsInForm(height: Self.listHeight)
                    .uiProbe("rewriting.websites")
                    if let websiteError {
                        Text(websiteError)
                            .font(.look(.help))
                            .foregroundStyle(.look(.danger))
                            .fixedSize(horizontal: false, vertical: true)
                            .uiProbe("rewriting.websiteError")
                    }
                    HStack(spacing: DesignScale.xs) {
                        Button(action: startAddingWebsite) { Image(systemName: "plus") }
                            .accessibilityLabel(Text("Add"))
                        Button(action: removeSelectedWebsite) { Image(systemName: "minus") }
                            .accessibilityLabel(Text("Remove"))
                            .disabled(websiteSelection == nil)
                        Spacer()
                    }
                    .buttonStyle(.look(.symbol))
                }
            } header: {
                SectionHeader(title: "Websites", count: settings.websiteTemplates.count)
                    .settingsItem(.websiteRules)
            } footer: {
                Text("In a browser, the rule for the website you are on wins over the rule for the browser, and covers its subdomains. Murmeli reads only the website's address to pick the rule and never keeps it.")
                    .settingsFootnote()
            }

            // Voice notes (#85, D-42): a style of their own, and the title written by the model.
            Section {
                HStack(spacing: DesignScale.s) {
                    Image(systemName: "note.text")
                        .frame(width: 18, height: 18)
                    Text("Voice notes").font(.look(.rowLabel))
                    Spacer(minLength: 4)
                    LookPopUp(String(localized: "Style"), selection: $settings.noteStyle, groups: [
                        [.init(String(localized: "As spoken"), RewriteStyle?.none)],
                        RewriteStyle.allCases.map { .init($0.title, RewriteStyle?.some($0)) },
                    ])
                    .fixedSize()
                    .uiProbe("rewriting.notes")
                }
                .settingsItem(.noteStyle)
            } footer: {
                Text("While rewriting is on, the model also writes a short title for each note, loaded while you speak it. Notes in other languages, and titles that fail the check, keep the first words.")
                    .settingsFootnote()
            }
        }
        .alert("Download the language model?", isPresented: $confirmingDownload) {
            Button("Download \(Self.size(model.file.size))") {
                settings.rewriteByApp = true
                model.download()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Rewriting needs a language model of \(Self.size(model.file.size)) from Hugging Face. It stays on your Mac and uses about 3 GB of memory while you dictate into an app below.")
        }
        .alert("This app can't be added", isPresented: Binding(get: { refused != nil }, set: { if !$0 { refused = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Murmeli never rewrites in itself or in password apps.")
        }
        .onAppear {
            model.checkFile()
            // The UI checks take the pane's own add steps (#198).
            if UIProbe.isRecording {
                RewritingPaneHooks.addApp = { add(bundleID: $0, name: $1) }
                RewritingPaneHooks.addWebsite = { startAddingWebsite() }
                RewritingPaneHooks.appsTable = appsTable
                RewritingPaneHooks.websitesTable = websitesTable
            }
        }
        // A website row left unsaved doesn't wait for you on the next visit.
        .onDisappear { dropNewWebsite() }
    }

    private static let newWebsiteID = "\u{0}new-website"

    /// The new website's row: its address field, focused; Return saves, Esc drops it (#198, AC23).
    private var newWebsiteRow: some View {
        HStack(spacing: DesignScale.s) {
            Image(systemName: "globe").resizable().scaledToFit().frame(width: 18, height: 18)
            TextField("Address", text: Binding(get: { newWebsite ?? "" }, set: { newWebsite = $0; websiteError = nil }),
                      prompt: Text(verbatim: "mail.google.com"))
                .labelsHidden()
                .lookField(inRow: true)
                .focused($newWebsiteFocused)
                .onSubmit(commitWebsite)
                .onExitCommand(perform: dropNewWebsite)
                .uiProbe("rewriting.newWebsite")
        }
    }

    /// Scrolls a row into view once the list has it, whole: the list's inset at the bottom would otherwise cover part
    /// of the last row. `focus` also puts the cursor into the row's text field, which SwiftUI's focus alone doesn't
    /// always do inside a list.
    private func reveal(row: Int?, in handle: TableHandle, focus: Bool = false, rows: Int, attempts: Int = 10) {
        guard let row else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            // The list shows a new row a moment after the change; tried again until it does, for at most a second.
            // Only once the table has exactly the rows of the new list: before its reload, the index still points at
            // another rule, which would be selected and could then be removed.
            guard let table = handle.tableView, table.numberOfRows == rows, row < rows else {
                if attempts > 1 { reveal(row: row, in: handle, focus: focus, rows: rows, attempts: attempts - 1) }
                return
            }
            table.scrollRowToVisible(row)
            let rect = table.rect(ofRow: row)
            if let scroll = table.enclosingScrollView {
                let clip = scroll.contentView
                let shown = clip.bounds.height - clip.contentInsets.top - clip.contentInsets.bottom
                let top = clip.bounds.minY + clip.contentInsets.top
                var y = clip.bounds.minY
                if rect.maxY > top + shown { y += rect.maxY - (top + shown) }
                if rect.minY < top { y -= top - rect.minY }
                if y != clip.bounds.minY {
                    clip.scroll(to: NSPoint(x: clip.bounds.minX, y: y))
                    scroll.reflectScrolledClipView(clip)
                }
            }
            // The saved row selected in the table too: the list takes the new selection only once it draws again.
            if !focus, !table.selectedRowIndexes.contains(row) {
                table.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
            }
            if focus, let rowView = table.rowView(atRow: row, makeIfNecessary: true),
               let field = Self.textFields(in: rowView).first(where: \.isEditable) {
                table.window?.makeFirstResponder(field)
            }
        }
    }

    private static func textFields(in view: NSView) -> [NSTextField] {
        view.subviews.flatMap { ($0 as? NSTextField).map { [$0] } ?? [] } + view.subviews.flatMap(textFields(in:))
    }

    private func startAddingWebsite() {
        websiteError = nil
        if newWebsite == nil { newWebsite = "" }
        websiteSelection = nil
        revealWebsite = Self.newWebsiteID
        DispatchQueue.main.async { newWebsiteFocused = true }
    }

    private func commitWebsite() {
        // Return in the empty field drops the row, as Esc does.
        if (newWebsite ?? "").trimmingCharacters(in: .whitespaces).isEmpty {
            dropNewWebsite()
            return
        }
        guard let host = WebsiteTemplates.host(fromInput: newWebsite ?? "") else {
            websiteError = "This isn't a website address. Type it as in the address bar, for example mail.google.com."
            newWebsiteFocused = true
            return
        }
        if settings.websiteTemplates.contains(where: { $0.host == host }) {
            websiteError = "This website already has a rule."
            newWebsiteFocused = true
            return
        }
        afterEditing {
            settings.websiteTemplates = WebsiteTemplates.adding(WebsiteTemplate(host: host, style: .formal),
                                                                to: settings.websiteTemplates)
            newWebsite = nil
            websiteError = nil
            DispatchQueue.main.async {
                websiteSelection = host
                revealWebsite = host
            }
        }
    }

    /// Changes the list only once its address field stopped editing: rows changed while the table's own field is
    /// being edited make AppKit warn about a reentrant table operation (#135).
    private func afterEditing(_ change: @escaping () -> Void) {
        newWebsiteFocused = false
        if let table = websitesTable.tableView, let editor = table.window?.firstResponder as? NSTextView,
           let field = editor.delegate as? NSView, field.isDescendant(of: table) {
            table.window?.makeFirstResponder(nil)
        }
        DispatchQueue.main.async(execute: change)
    }

    private func dropNewWebsite() {
        guard newWebsite != nil else { return }
        afterEditing {
            newWebsite = nil
            websiteError = nil
        }
    }

    /// Turning it on without the model asks before downloading it; turning it off frees the memory.
    private var enabled: Binding<Bool> {
        Binding {
            settings.rewriteByApp
        } set: { on in
            if on, model.state == .absent || model.state == .failed {
                confirmingDownload = true
            } else {
                settings.rewriteByApp = on
                if !on { unloadModel() }
            }
        }
    }

    @ViewBuilder
    private var modelStatus: some View {
        switch model.state {
        case .absent:
            HStack {
                Text("Not downloaded").foregroundStyle(.look(.textSecondary))
                Button("Download…") { confirmingDownload = true }
            }
            .uiProbe("rewriting.modelAbsent")
        case .downloading(let fraction):
            HStack {
                ProgressView(value: fraction).frame(width: 120)
                Text(fraction, format: .percent.precision(.fractionLength(0)))
                    .foregroundStyle(.look(.textSecondary)).monospacedDigit()
                Button("Cancel") { model.cancelDownload() }
            }
        case .verifying:
            HStack {
                ProgressView().controlSize(.small)
                Text("Checking…").foregroundStyle(.look(.textSecondary))
            }
        case .ready:
            HStack {
                Text("Qwen3.5 4B, \(Self.size(model.file.size))").foregroundStyle(.look(.textSecondary))
                Button("Remove") {
                    unloadModel()
                    settings.rewriteByApp = false
                    model.remove()
                }
            }
        case .failed:
            HStack {
                Text("Download failed").foregroundStyle(.look(.textSecondary))
                Button("Try again") { model.download() }
            }
        }
    }

    private func add(bundleID: String, name: String) {
        let template = AppTemplate(bundleID: bundleID, appName: name, style: .formal)
        guard let templates = AppTemplates.adding(template, to: settings.appTemplates,
                                                  ownBundleID: Bundle.main.bundleIdentifier) else {
            refused = name
            return
        }
        settings.appTemplates = templates
        // Selected once the list has the row: a row inserted and selected in one update makes AppKit warn about a
        // reentrant table operation (#135).
        DispatchQueue.main.async {
            selection = bundleID
            revealApp = bundleID
        }
    }

    private func removeSelectedWebsite() {
        guard let websiteSelection else { return }
        settings.websiteTemplates.removeAll { $0.host == websiteSelection }
        self.websiteSelection = nil
    }

    private func removeSelected() {
        guard let selection else { return }
        settings.appTemplates.removeAll { $0.bundleID == selection }
        self.selection = nil
    }

    private func chooseApp() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.canChooseDirectories = false
        panel.prompt = String(localized: "Add")
        guard panel.runModal() == .OK, let url = panel.url, let bundle = Bundle(url: url),
              let bundleID = bundle.bundleIdentifier else { return }
        let displayName = FileManager.default.displayName(atPath: url.path)
        let name = displayName.hasSuffix(".app") ? (displayName as NSString).deletingPathExtension : displayName
        add(bundleID: bundleID, name: name)
    }

    /// Apps with a window that are running now and could get a rule.
    private static func runningApps(excluding templates: [AppTemplate]) -> [(bundleID: String, name: String)] {
        let taken = Set(templates.map(\.bundleID))
        var seen = Set<String>()
        return NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular }
            .compactMap { app -> (bundleID: String, name: String)? in
                guard let id = app.bundleIdentifier, let name = app.localizedName, !taken.contains(id),
                      AppTemplates.mayRewrite(bundleID: id, ownBundleID: Bundle.main.bundleIdentifier),
                      seen.insert(id).inserted else { return nil }
                return (id, name)
            }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    static func size(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}

/// One app or website with its style.
private struct StyleRow: View {
    let icon: Image
    let name: String
    @Binding var style: RewriteStyle
    /// Increased on a selected row, whose full accent fill is the list's own until #215.
    @Environment(\.backgroundProminence) private var prominence

    var body: some View {
        let onFill = prominence == .increased
        HStack(spacing: DesignScale.s) {
            icon
                .resizable()
                .scaledToFit()
                .frame(width: 18, height: 18)
            Text(verbatim: name)
                .lineLimit(1)
                .truncationMode(.tail)
                .foregroundStyle(onFill ? Color(nsColor: .alternateSelectedControlTextColor) : .look(.textPrimary))
            Spacer(minLength: 4)
            LookPopUp(String(localized: "Style"), selection: $style, choices: RewriteStyle.allCases.map { .init($0.title, $0) },
                      width: Self.styleWidth)
                .background {
                    if onFill {
                        RoundedRectangle(cornerRadius: DesignScale.controlRadius, style: .continuous).fill(.look(.surfaceContent))
                    }
                }
        }
    }

    /// As wide as the longest style name needs, the same in every row, so they line up and none is cut (#55).
    private static let styleWidth = LookPopUpFace.width(for: RewriteStyle.allCases.map(\.title))
}

/// The pane's add steps for the UI checks, set only while a check records (#198).
@MainActor
enum RewritingPaneHooks {
    static var addApp: ((String, String) -> Void)?
    static var addWebsite: (() -> Void)?
    static var appsTable: TableHandle?
    static var websitesTable: TableHandle?
}

/// Finds the table behind the list it is the background of: the one whose scroll view covers the same place. A row's
/// own probe finds it only once that row is drawn, which an empty list never has (#198).
private struct ListTableFinder: NSViewRepresentable {
    let handle: TableHandle

    func makeNSView(context: Context) -> NSView { Finder(handle: handle) }
    func updateNSView(_ nsView: NSView, context: Context) {
        guard let finder = nsView as? Finder else { return }
        DispatchQueue.main.async { finder.link() }
    }

    final class Finder: NSView {
        let handle: TableHandle
        init(handle: TableHandle) {
            self.handle = handle
            super.init(frame: .zero)
        }
        required init?(coder: NSCoder) { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            DispatchQueue.main.async { [weak self] in self?.link() }
        }

        func link() {
            // Not before layout: with no size yet, every list would match.
            guard handle.tableView == nil, window != nil, bounds.width > 0, bounds.height > 0 else { return }
            let mine = convert(bounds, to: nil)
            var ancestor = superview
            for _ in 0..<4 {
                guard let view = ancestor else { return }
                if let table = Self.tables(in: view).first(where: { table in
                    guard let scroll = table.enclosingScrollView else { return false }
                    let frame = scroll.convert(scroll.bounds, to: nil)
                    return abs(frame.midX - mine.midX) < 4 && abs(frame.midY - mine.midY) < 4
                }) {
                    handle.tableView = table
                    return
                }
                ancestor = view.superview
            }
        }

        private static func tables(in view: NSView) -> [NSTableView] {
            view.subviews.compactMap { $0 as? NSTableView } + view.subviews.flatMap(tables(in:))
        }
    }
}
