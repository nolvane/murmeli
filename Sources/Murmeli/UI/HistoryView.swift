import AppKit
import MurmeliKit
import SwiftUI

/// The history: your recent dictations, searchable, to copy again or delete; the main window's History section (D-54).
struct HistoryView: View {
    @ObservedObject var history: HistoryStore
    @ObservedObject var settings: AppSettings
    let copy: (String) -> Void
    /// "Export history…" (#113, D-55); replaced in `demo check`.
    let export: @MainActor ([DictationHistory.Entry]) -> Void

    @State private var query: String
    @State private var copiedID: DictationHistory.Entry.ID?
    @State private var confirmingClear = false
    /// A shorter time that would delete dictations, waiting for your answer (#290, D-152).
    @State private var asked: ShorterTime?
    /// Dictations are beneath the header.
    @State private var scrolled = false
    @StateObject private var undo = UndoMessages()
    /// The chosen dictation, for the arrow keys, Delete and ⌘C (#216, D-115).
    @State private var chosen: DictationHistory.Entry.ID?
    @FocusState private var listFocused: Bool
    @ObservedObject private var input = LastInput.shared

    init(history: HistoryStore, settings: AppSettings, copy: @escaping (String) -> Void, initialQuery: String = "",
         export: @escaping @MainActor ([DictationHistory.Entry]) -> Void = { HistoryExporter.export($0) }) {
        self.history = history
        self.settings = settings
        self.copy = copy
        self.export = export
        _query = State(initialValue: initialQuery)
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(minWidth: 460, minHeight: 360)
        .background(.look(.surfaceContent))
        .undoMessage(undo)
        .murmeliLook()
        // What "Don't keep" deletes is gone for good, also what you deleted before.
        .onChange(of: settings.historyRetention) { _, now in if now == .off { undo.clear() } }
        .onAppear {
            // The UI checks can't open a menu unseen (D-98), so they take its Export… here.
            if UIProbe.isRecording {
                HistoryViewHooks.export = { export(history.history.entries) }
                HistoryViewHooks.keep = { keep($0) }
                HistoryViewHooks.answer = { answer(delete: $0) }
            }
        }
        .confirmationDialog("Clear the history?", isPresented: $confirmingClear) {
            Button("Clear history", role: .destructive) {
                undo.clear()
                history.clear()
            }
        } message: {
            Text("All saved dictations are deleted from this Mac.")
        }
    }

    private struct ShorterTime: Equatable {
        let retention: HistoryRetention
        let count: Int
    }

    /// The chosen time: set at once when it deletes nothing, else after your yes. The setting stays until then, so Cancel has
    /// nothing to undo.
    private func keep(_ retention: HistoryRetention) {
        let count = history.history.countLost(from: settings.historyRetention, to: retention)
        guard count > 0 else {
            settings.historyRetention = retention
            return
        }
        asked = ShorterTime(retention: retention, count: count)
        UIProbe.saw("history.asked", item: "\(count)")
    }

    private func answer(delete: Bool) {
        if delete, let asked { settings.historyRetention = asked.retention }
        asked = nil
    }

    private var header: some View {
        PageHeader(String(localized: "History"), scrolled: scrolled) {
            LookSearchField(prompt: "Search", text: $query).inHeader()
        } secondLine: {
            // How long dictations are kept, here rather than in Settings (#182, D-90).
            Text("Keep dictations")
            LookPopUp(String(localized: "Keep dictations"), selection: Binding(get: { settings.historyRetention }, set: { keep($0) }),
                      choices: HistoryRetention.allCases.map { .init($0.label, $0) })
                .fixedSize()
                // `demo check` reads the question and answers it: macOS shows the dialog on a display, never on the unseen stage.
                .uiProbeValue("history.question", value: asked.map { String(localized: "Delete \($0.count) dictations?") } ?? "")
                .help("A shorter time deletes older dictations, after asking you.")
                .confirmationDialog(Text("Delete \(asked?.count ?? 0) dictations?"),
                                    isPresented: Binding(get: { asked != nil && !UIProbe.isRecording }, set: { if !$0 { asked = nil } })) {
                    Button("Delete", role: .destructive) { answer(delete: true) }
                } message: {
                    if asked?.retention == .off {
                        Text("Murmeli stops keeping dictations, and the saved ones are deleted from this Mac for good.")
                    } else {
                        Text("They are older than the time you chose and are deleted from this Mac for good.")
                    }
                }
                .uiProbe(Self.retentionIdentifier, item: settings.historyRetention.rawValue)
            Spacer(minLength: 0)
            moreMenu
        }
    }

    /// What concerns the whole history.
    private var moreMenu: some View {
        let isEmpty = history.history.entries.isEmpty
        // Murmeli's own menu (#248, D-128). Export takes every kept dictation, also while a search is typed.
        return RowMoreButton(label: Text("More"), hook: "history") {
            let isEmpty = history.history.entries.isEmpty
            return [[RowAction(title: String(localized: "Export history…"), isOff: isEmpty) { export(history.history.entries) }],
                    [RowAction(title: String(localized: "Clear history…"), isOff: isEmpty, isDestructive: true) { confirmingClear = true }]]
        }
        .uiProbe(Self.exportIdentifier, item: isEmpty ? "disabled" : "enabled")
        .uiProbeFrame("page.more", item: "menu")
    }

    /// What a row has beside its text: the margins, the icon and the copy button, each with the space to the text, and the …
    /// button, whose place is always there.
    static let besideText = 2 * DesignScale.pageMargin + HistoryRow.icon + 2 * DesignScale.m + DesignScale.controlHeight
        + (DesignScale.m - DesignScale.s) + DesignScale.controlHeight

    /// What the history reports to `demo check` (#44).
    static let rowIdentifier = "history.row"
    /// Each row's icon (#162): "icon" or "placeholder", for the UI checks.
    static let iconIdentifier = "history.icon"
    static let textIdentifier = "history.text"
    static let emptyIdentifier = "history.empty"
    static let offIdentifier = "history.off"
    static let noMatchIdentifier = "history.noMatch"
    static let exportIdentifier = "history.export"
    static let retentionIdentifier = "history.retention"

    // MARK: - List

    @ViewBuilder
    private var content: some View {
        let entries = history.history.matching(query)
        if history.history.entries.isEmpty {
            if settings.historyRetention == .off {
                EmptyPage("The history is off", symbol: "clock.badge.xmark",
                          text: "Choose how long to keep your dictations above. They stay on this Mac and are left out of backups.")
                    .uiProbe(Self.offIdentifier)
            } else {
                // The marmot's line mark in place of a symbol, here only (#130, D-69, `docs/design.md` 8.4).
                EmptyPage("No dictations yet", text: "What you dictate appears here, so you can copy it again.") {
                    MarmotLineMark().frame(width: 60, height: 64)
                }
                .uiProbe(Self.emptyIdentifier)
            }
        } else if entries.isEmpty {
            NothingFound()
                .uiProbe(Self.noMatchIdentifier)
        } else {
            // A lazy stack, not `List`: from about 400 rows SwiftUI's `List` makes AppKit warn about a reentrant
            // table operation, which a later macOS turns into an assert (#135, D-67).
            ScrollViewReader { scroller in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0, pinnedViews: .sectionHeaders) {
                    let days = Self.days(of: entries)
                    ForEach(days, id: \.day) { group in
                        Section {
                            ForEach(group.entries) { entry in
                                HistoryRow(entry: entry, copied: copiedID == entry.id, chosen: chosen == entry.id,
                                           keyboard: listFocused && input.isKeyboard, copy: { copyEntry(entry) },
                                           delete: { delete(entry) }, choose: { click in
                                    switch click {
                                    case .click:
                                        chosen = entry.id
                                        listFocused = true
                                    // Marked text keeps ⌘C and Delete from the list, also after an earlier click.
                                    case .marked:
                                        listFocused = false
                                    // The menu acts on its row; the keyboard stays in the search, say.
                                    case .menu:
                                        chosen = entry.id
                                    }
                                })
                                .id(entry.id)
                                // A line under every row but a day's last, from the text's edge.
                                if entry.id != group.entries.last?.id {
                                    RowDivider()
                                        .padding(.leading, HistoryRow.textEdge)
                                        .padding(.trailing, DesignScale.m)
                                }
                            }
                        } header: {
                            Text(verbatim: Self.title(forDay: group.day))
                                .font(.look(.help).weight(.semibold))
                                .foregroundStyle(.look(.textSecondary))
                                .accessibilityAddTraits(.isHeader)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, DesignScale.m)
                                .padding(.top, group.day == days.first?.day ? DesignScale.xs : DesignScale.xl)
                                .padding(.bottom, DesignScale.xs)
                                .background(.look(.surfaceContent))
                        }
                    }
                }
                // The rows' ground under the pointer reaches 12 pt past their text.
                .padding(.horizontal, DesignScale.pageMargin - DesignScale.m)
                .padding(.bottom, DesignScale.m)
                .background(ScrollWatch(scrolled: $scrolled))
            }
            .onDisappear { scrolled = false }
            .background(.look(.surfaceContent))
            .animation(.snappy, value: entries.count)
            .focusable()
            .focused($listFocused)
            .focusEffectDisabled()
            .onKeyPress(.downArrow) { step(1, in: entries, scroller) }
            .onKeyPress(.upArrow) { step(-1, in: entries, scroller) }
            .onDeleteCommand { if let entry = entries.first(where: { $0.id == chosen }) { delete(entry) } }
            .onCopyCommand {
                guard let entry = entries.first(where: { $0.id == chosen }) else { return [] }
                copyEntry(entry)
                return [NSItemProvider(object: entry.text as NSString)]
            }
            }
        }
    }

    /// The dictation above or below the chosen one; the first one when none is.
    private func step(_ offset: Int, in entries: [DictationHistory.Entry], _ scroller: ScrollViewProxy) -> KeyPress.Result {
        guard let next = HistorySelection.next(after: chosen, by: offset, in: entries.map(\.id)) else { return .handled }
        chosen = next
        scroller.scrollTo(next)
        return .handled
    }

    /// Deletes a dictation and, when it was the chosen one, chooses the next.
    private func delete(_ entry: DictationHistory.Entry) {
        if chosen == entry.id {
            chosen = HistorySelection.afterRemoving(entry.id, from: history.history.matching(query).map(\.id))
        }
        Self.delete(entry, from: history, undo: undo)
    }

    /// Deletes at once, with Undo (#216, D-114).
    static func delete(_ entry: DictationHistory.Entry, from history: HistoryStore, undo: UndoMessages) {
        history.remove(entry.id)
        undo.deleted(String(localized: "Dictation deleted"),
                     undo: { [weak history] in history?.restore(entry) ?? false },
                     redo: { [weak history, weak undo] in
                         if let history, let undo { delete(entry, from: history, undo: undo) }
                     })
    }

    private func copyEntry(_ entry: DictationHistory.Entry) {
        copy(entry.text)
        withAnimation(.snappy) { copiedID = entry.id }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            if copiedID == entry.id { withAnimation(.snappy) { copiedID = nil } }
        }
    }

    // MARK: - Formatting

    static func days(of entries: [DictationHistory.Entry], calendar: Calendar = .current) -> [HistoryExport.Day] {
        HistoryExport.days(of: entries, calendar: calendar)
    }

    static func title(forDay day: Date, calendar: Calendar = .current) -> String {
        if calendar.isDateInToday(day) { return String(localized: "Today") }
        if calendar.isDateInYesterday(day) { return String(localized: "Yesterday") }
        let sameYear = calendar.isDate(day, equalTo: Date(), toGranularity: .year)
        return sameYear
            ? day.formatted(.dateTime.weekday(.wide).day().month(.wide))
            : day.formatted(.dateTime.day().month(.wide).year())
    }

    /// "14:05 · Mail", as the export writes it (D-55).
    static func details(of entry: DictationHistory.Entry) -> String {
        HistoryExport.details(of: entry)
    }
}

extension HistoryRetention {
    /// "7 days", "Forever" in the interface language.
    var label: String {
        switch self {
        case .off: return String(localized: "Don't keep")
        case .day: return String(localized: "1 day")
        case .week: return String(localized: "7 days")
        case .month: return String(localized: "30 days")
        case .forever: return String(localized: "Until deleted")
        }
    }
}

/// One dictation: the app it went into, the text, and when (#214, D-110).
private struct HistoryRow: View {
    let entry: DictationHistory.Entry
    let copied: Bool
    let chosen: Bool
    /// The list has the keyboard, and it was used last.
    let keyboard: Bool
    let copy: () -> Void
    let delete: () -> Void
    /// A click on the row; true when it marked text by dragging.
    let choose: (RowClick) -> Void
    @State private var hovered = false

    static let icon: CGFloat = 24
    /// Where the text starts, from the row's edge.
    static let textEdge = DesignScale.m + icon + DesignScale.m

    var body: some View {
        HStack(alignment: .top, spacing: DesignScale.m) {
            // The app's icon (#162, D-85), level with the first line; the generic app icon keeps rows aligned when
            // the app is unknown or gone. VoiceOver reads the app's name in the details line instead.
            Image(nsImage: AppIcons.icon(for: entry.appBundleID))
                .resizable()
                .interpolation(.high)
                .frame(width: Self.icon, height: Self.icon)
                .uiProbeFrame(HistoryView.iconIdentifier, item: entry.id.uuidString)
                .padding(.top, -3)
                .accessibilityHidden(true)
                .uiProbe(HistoryView.iconIdentifier, item: UIProbe.isRecording
                         ? (AppIcons.installedIcon(for: entry.appBundleID) == nil ? "placeholder:" : "icon:")
                             + entry.id.uuidString
                         : "")
            VStack(alignment: .leading, spacing: DesignScale.xs) {
                Text(verbatim: entry.text)
                    .lineLimit(6)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .uiProbeFrame(HistoryView.textIdentifier, item: entry.id.uuidString)
                Text(verbatim: HistoryView.details(of: entry))
                    .font(.look(.help))
                    .foregroundStyle(.look(.textSecondary))
            }
            // The text takes all the row leaves it, before anything else: a text measured narrow was cut after its
            // first word (#181, AC11).
            .frame(maxWidth: .infinity, alignment: .leading)
            .layoutPriority(1)
            Button(action: copy) {
                Image(systemName: copied ? "checkmark" : "doc.on.doc")
                    .contentTransition(.symbolEffect(.replace))
            }
            .buttonStyle(.look(.symbol))
            .help("Copy")
            .accessibilityLabel(Text("Copy"))
            .padding(.top, -5)
            // Its place is always there, so the text never moves.
            RowMoreButton(label: Text("More"), groups: actions)
                .padding(.top, -5)
                .padding(.leading, -DesignScale.s)
                .opacity(hovered || chosen ? 1 : 0)
                // Unseen, it is no Tab stop either.
                .disabled(!(hovered || chosen))
                .accessibilityHidden(true)
        }
        .padding(DesignScale.m)
        .background {
            if let ground = RowGround.color(selected: chosen, hovered: hovered, keyboard: keyboard) {
                RoundedRectangle(cornerRadius: DesignScale.controlRadius, style: .continuous).fill(.look(ground))
            }
        }
        .contentShape(Rectangle())
        .onHover { hovered = $0 }
        .uiProbe(HistoryView.rowIdentifier, item: entry.id.uuidString)
        .rowMenu(clicked: choose, actions)
        // One element VoiceOver calls chosen, with the menu's actions; the text and Copy stay inside it.
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(chosen ? .isSelected : [])
        .rowActions(actions)
    }

    private func actions() -> [[RowAction]] {
        [[RowAction(title: String(localized: "Copy"), key: .copy, run: copy)],
         [RowAction(title: String(localized: "Delete"), key: .delete, isDestructive: true, run: delete)]]
    }
}

/// The menu's Export… for the UI checks, set only while a check records (#214).
@MainActor
enum HistoryViewHooks {
    static var export: (() -> Void)?
    /// A choice in "Keep dictations", and the answer to its question (#290).
    static var keep: ((HistoryRetention) -> Void)?
    static var answer: ((Bool) -> Void)?
}
