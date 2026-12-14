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
            content
            RowDivider()

            // How long dictations are kept, here rather than in Settings (#182, D-90).
            HStack {
                Text("Keep dictations")
                LookPopUp(String(localized: "Keep dictations"), selection: $settings.historyRetention,
                          choices: HistoryRetention.allCases.map { .init($0.label, $0) })
                .fixedSize()
                .help("A shorter time deletes older dictations right away.")
                .uiProbe(Self.retentionIdentifier, item: settings.historyRetention.rawValue)
                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
        }
        .frame(minWidth: 460, minHeight: 360)
        .background(.look(.surfaceContent))
        .murmeliLook()
        .searchable(text: $query, placement: .toolbar, prompt: Text("Search"))
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                // Every kept dictation, also while a search is typed.
                Button {
                    export(history.history.entries)
                } label: {
                    Label("Export history…", systemImage: "square.and.arrow.up")
                }
                .help("Export history…")
                .disabled(history.history.entries.isEmpty)
                .uiProbe(Self.exportIdentifier, item: history.history.entries.isEmpty ? "disabled" : "enabled")
                .uiProbeFrame(Self.exportIdentifier, item: "button")
            }
            ToolbarItem(placement: .primaryAction) {
                Button {
                    confirmingClear = true
                } label: {
                    Label("Clear history…", systemImage: "trash")
                }
                .help("Clear history…")
                .disabled(history.history.entries.isEmpty)
            }
        }
        .confirmationDialog("Clear the history?", isPresented: $confirmingClear) {
            Button("Clear history", role: .destructive) { history.clear() }
        } message: {
            Text("All saved dictations are deleted from this Mac.")
        }
    }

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
                ContentUnavailableView {
                    Label("The history is off", systemImage: "clock.badge.xmark")
                } description: {
                    Text("Choose how long to keep your dictations below. They stay on this Mac and are left out of backups.")
                }
                .lookEmptyPage()
                .frame(maxHeight: .infinity)
                .uiProbe(Self.offIdentifier)
            } else {
                // The marmot's line mark in place of a symbol (#130, D-69, `docs/design.md` 8.4).
                ContentUnavailableView {
                    Label {
                        Text("No dictations yet")
                    } icon: {
                        MarmotLineMark().frame(width: 52, height: 56)
                    }
                } description: {
                    Text("What you dictate appears here, so you can copy it again.")
                }
                .lookEmptyPage()
                    .frame(maxHeight: .infinity)
                    .uiProbe(Self.emptyIdentifier)
            }
        } else if entries.isEmpty {
            ContentUnavailableView.search(text: query)
                .lookEmptyPage()
                .frame(maxHeight: .infinity)
                .uiProbe(Self.noMatchIdentifier)
        } else {
            // A lazy stack, not `List`: from about 400 rows SwiftUI's `List` makes AppKit warn about a reentrant
            // table operation, which a later macOS turns into an assert (#135, D-67). Same look as the inset list.
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0, pinnedViews: .sectionHeaders) {
                    let days = Self.days(of: entries)
                    ForEach(days, id: \.day) { group in
                        Section {
                            ForEach(group.entries) { entry in
                                row(entry)
                                // A line under every row but the very last, as the inset list drew them.
                                if entry.id != days.last?.entries.last?.id { RowDivider() }
                            }
                        } header: {
                            VStack(alignment: .leading, spacing: 6) {
                                Text(verbatim: Self.title(forDay: group.day))
                                    .font(.look(.section))
                                RowDivider()
                            }
                            .padding(.top, group.day == days.first?.day ? 10 : 24)
                            .background(.look(.surfaceContent))
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 10)
            }
            .background(.look(.surfaceContent))
            .animation(.snappy, value: entries.count)
        }
    }

    private func row(_ entry: DictationHistory.Entry) -> some View {
        HStack(alignment: .top, spacing: 10) {
            // The app's icon (#162, D-85), level with the first line; the generic app icon keeps rows aligned when
            // the app is unknown or gone. VoiceOver reads the app's name in the details line instead.
            Image(nsImage: AppIcons.icon(for: entry.appBundleID))
                .resizable()
                .interpolation(.high)
                .frame(width: 22, height: 22)
                .uiProbeFrame(Self.iconIdentifier, item: entry.id.uuidString)
                .padding(.top, -2)
                .accessibilityHidden(true)
                .uiProbe(Self.iconIdentifier, item: UIProbe.isRecording
                         ? (AppIcons.installedIcon(for: entry.appBundleID) == nil ? "placeholder:" : "icon:")
                             + entry.id.uuidString
                         : "")
                .padding(.trailing, 2)
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: entry.text)
                    .lineLimit(6)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .uiProbeFrame(Self.textIdentifier, item: entry.id.uuidString)
                Text(verbatim: Self.details(of: entry))
                    .font(.look(.help))
                    .foregroundStyle(.look(.textSecondary))
            }
            // The text takes all the row leaves it, before anything else: a text measured narrow was cut after its
            // first word (#181, AC11).
            .frame(maxWidth: .infinity, alignment: .leading)
            .layoutPriority(1)
            Button {
                copyEntry(entry)
            } label: {
                Image(systemName: copiedID == entry.id ? "checkmark" : "doc.on.doc")
                    .contentTransition(.symbolEffect(.replace))
            }
            .buttonStyle(.look(.symbol))
            .help("Copy")
        }
        .padding(.vertical, 8)
        .contentShape(Rectangle())
        .uiProbe(Self.rowIdentifier, item: entry.id.uuidString)
        .contextMenu {
            Button("Copy") { copyEntry(entry) }
            Button("Delete", role: .destructive) { history.remove(entry.id) }
        }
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
