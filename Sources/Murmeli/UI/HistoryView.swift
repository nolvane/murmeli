import AppKit
import MurmeliKit
import SwiftUI

/// The history window: your recent dictations, searchable, to copy again or delete.
struct HistoryView: View {
    @ObservedObject var history: HistoryStore
    @ObservedObject var settings: AppSettings
    let copy: (String) -> Void
    let openSettings: () -> Void

    @State private var query = ""
    @State private var copiedID: DictationHistory.Entry.ID?
    @State private var confirmingClear = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("Search", text: $query)
                        .textFieldStyle(.plain)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(RoundedRectangle(cornerRadius: 7).fill(Color(nsColor: .textBackgroundColor)))
                .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Color(nsColor: .separatorColor)))
                Button("Clear history…") { confirmingClear = true }
                    .disabled(history.history.entries.isEmpty)
            }
            .padding(12)

            Divider()
            content
            Divider()

            HStack {
                Text(retentionSummary)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Change…", action: openSettings)
                    .buttonStyle(.link)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
        }
        .frame(minWidth: 460, minHeight: 360)
        .confirmationDialog("Clear the history?", isPresented: $confirmingClear) {
            Button("Clear history", role: .destructive) { history.clear() }
        } message: {
            Text("All saved dictations are deleted from this Mac.")
        }
    }

    // MARK: - List

    @ViewBuilder
    private var content: some View {
        let entries = history.history.matching(query)
        if history.history.entries.isEmpty {
            if settings.historyRetention == .off {
                ContentUnavailableView {
                    Label("The history is off", systemImage: "clock.badge.xmark")
                } description: {
                    Text("Turn it on in Settings to keep your recent dictations.")
                } actions: {
                    Button("Open Settings", action: openSettings)
                }
                .frame(maxHeight: .infinity)
            } else {
                ContentUnavailableView(
                    "No dictations yet", systemImage: "clock",
                    description: Text("What you dictate appears here, so you can copy it again."))
                    .frame(maxHeight: .infinity)
            }
        } else if entries.isEmpty {
            ContentUnavailableView.search(text: query)
                .frame(maxHeight: .infinity)
        } else {
            List {
                ForEach(Self.days(of: entries), id: \.day) { group in
                    Section {
                        ForEach(group.entries) { entry in
                            row(entry)
                        }
                    } header: {
                        Text(verbatim: Self.title(forDay: group.day))
                            .font(.headline)
                            .foregroundStyle(.primary)
                    }
                }
            }
            .listStyle(.inset)
        }
    }

    private func row(_ entry: DictationHistory.Entry) -> some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: entry.text)
                    .lineLimit(6)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                Text(verbatim: Self.details(of: entry))
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            Button {
                copyEntry(entry)
            } label: {
                Image(systemName: copiedID == entry.id ? "checkmark" : "doc.on.doc")
                    .frame(width: 18, height: 18)
            }
            .buttonStyle(.borderless)
            .help("Copy")
        }
        .padding(.vertical, 4)
        .contextMenu {
            Button("Copy") { copyEntry(entry) }
            Button("Delete", role: .destructive) { history.remove(entry.id) }
        }
    }

    private func copyEntry(_ entry: DictationHistory.Entry) {
        copy(entry.text)
        copiedID = entry.id
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            if copiedID == entry.id { copiedID = nil }
        }
    }

    private var retentionSummary: String {
        switch settings.historyRetention {
        case .off: return String(localized: "The history is off.")
        case .forever: return String(localized: "Dictations are kept until you delete them.")
        default: return String(localized: "Dictations are kept for \(settings.historyRetention.label).")
        }
    }

    // MARK: - Formatting

    struct Day {
        let day: Date
        let entries: [DictationHistory.Entry]
    }

    static func days(of entries: [DictationHistory.Entry], calendar: Calendar = .current) -> [Day] {
        var days: [Day] = []
        for entry in entries {
            let day = calendar.startOfDay(for: entry.date)
            if days.last?.day == day {
                days[days.count - 1] = Day(day: day, entries: days[days.count - 1].entries + [entry])
            } else {
                days.append(Day(day: day, entries: [entry]))
            }
        }
        return days
    }

    static func title(forDay day: Date, calendar: Calendar = .current) -> String {
        if calendar.isDateInToday(day) { return String(localized: "Today") }
        if calendar.isDateInYesterday(day) { return String(localized: "Yesterday") }
        let sameYear = calendar.isDate(day, equalTo: Date(), toGranularity: .year)
        return sameYear
            ? day.formatted(.dateTime.weekday(.wide).day().month(.wide))
            : day.formatted(.dateTime.day().month(.wide).year())
    }

    /// "14:05 · Mail"
    static func details(of entry: DictationHistory.Entry) -> String {
        let time = entry.date.formatted(date: .omitted, time: .shortened)
        guard let app = entry.appName else { return time }
        return "\(time) · \(app)"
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
