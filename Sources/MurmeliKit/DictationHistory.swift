import Foundation

/// How long dictations stay in the history.
public enum HistoryRetention: String, CaseIterable, Codable, Sendable {
    case off
    case day
    case week
    case month
    case forever

    public static let `default` = HistoryRetention.week

    /// The age at which an entry is removed, `nil` to keep entries forever.
    public var maximumAge: TimeInterval? {
        switch self {
        case .off: return 0
        case .day: return 86_400
        case .week: return 7 * 86_400
        case .month: return 30 * 86_400
        case .forever: return nil
        }
    }
}

/// Your recent dictations, newest first, so text that ended up in the wrong place can be copied again.
public struct DictationHistory: Codable, Equatable, Sendable {

    /// The languages of a translated dictation, as codes such as "de" and "en" (D-159).
    public struct Translation: Codable, Equatable, Sendable {
        public let from: String
        public let to: String

        public init(from: String, to: String) {
            self.from = from
            self.to = to
        }
    }

    public struct Entry: Codable, Equatable, Identifiable, Sendable {
        public let id: UUID
        public let date: Date
        public let text: String
        /// The app that was in front when the text was written, if known.
        public let appName: String?
        /// A snippet (#108, D-56): pasted again exactly as written. Absent in other entries and older files.
        public let verbatim: Bool?
        /// The app's bundle identifier, for its icon in the history (#162, D-85). Absent in older files and when the
        /// app isn't known; never searched or exported.
        public let appBundleID: String?
        /// Set when the text is a translation of what you said (D-159). Absent otherwise and in older files.
        public let translation: Translation?

        public init(id: UUID = UUID(), date: Date, text: String, appName: String?, verbatim: Bool = false,
                    appBundleID: String? = nil, translation: Translation? = nil) {
            self.id = id
            self.date = date
            self.text = text
            self.appName = appName
            self.verbatim = verbatim ? true : nil
            self.appBundleID = appBundleID
            self.translation = translation
        }

        /// The text on one line, shortened at a word boundary to about `maxLength` characters.
        public func preview(maxLength: Int) -> String {
            let line = text.split(whereSeparator: { $0.isWhitespace || $0.isNewline }).joined(separator: " ")
            guard line.count > maxLength else { return line }
            let cut = line.prefix(maxLength)
            let atWord = cut.lastIndex(of: " ").map { cut[..<$0] } ?? cut
            let shortened = atWord.count >= maxLength / 2 ? atWord : cut
            return shortened.trimmingCharacters(in: .punctuationCharacters.union(.whitespaces)) + "…"
        }
    }

    /// Newest first.
    public private(set) var entries: [Entry] = []

    public init(entries: [Entry] = []) {
        self.entries = entries.sorted { $0.date > $1.date }
    }

    /// Adds a dictation unless the history is off or the text is empty, then drops what is too old.
    /// Returns the new entry's ID, `nil` when nothing was added.
    @discardableResult
    public mutating func add(_ text: String, appName: String? = nil, appBundleID: String? = nil, verbatim: Bool = false,
                             translation: Translation? = nil, at date: Date = Date(), retention: HistoryRetention) -> Entry.ID? {
        var added: Entry.ID?
        if retention != .off, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let index = entries.firstIndex { $0.date <= date } ?? entries.count
            let entry = Entry(date: date, text: text, appName: appName, verbatim: verbatim, appBundleID: appBundleID,
                              translation: translation)
            entries.insert(entry, at: index)
            added = entry.id
        }
        prune(retention: retention, now: date)
        return added
    }

    /// How many of the entries kept now a new retention would delete (#290, D-152): entries whose time is up under the old
    /// one don't count, they go without a question.
    public func countLost(from old: HistoryRetention, to new: HistoryRetention, now: Date = Date()) -> Int {
        var kept = self
        kept.prune(retention: old, now: now)
        let count = kept.entries.count
        kept.prune(retention: new, now: now)
        return count - kept.entries.count
    }

    /// Removes entries older than the retention allows. Returns whether anything was removed.
    @discardableResult
    public mutating func prune(retention: HistoryRetention, now: Date = Date()) -> Bool {
        guard let maximumAge = retention.maximumAge else { return false }
        let count = entries.count
        entries.removeAll { now.timeIntervalSince($0.date) >= maximumAge }
        return entries.count != count
    }

    public mutating func remove(id: Entry.ID) {
        entries.removeAll { $0.id == id }
    }

    /// Puts a removed entry back in its place (#216, D-114): never twice, never with the history off, and not once its time
    /// is up. Returns whether it is back.
    @discardableResult
    public mutating func restore(_ entry: Entry, retention: HistoryRetention, now: Date = Date()) -> Bool {
        guard retention != .off, !entries.contains(where: { $0.id == entry.id }) else { return false }
        let index = entries.firstIndex { $0.date <= entry.date } ?? entries.count
        entries.insert(entry, at: index)
        prune(retention: retention, now: now)
        return entries.contains { $0.id == entry.id }
    }

    public mutating func removeAll() {
        entries.removeAll()
    }

    /// Entries whose text or app contains the query, ignoring case and accents.
    public func matching(_ query: String) -> [Entry] {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return entries }
        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
        return entries.filter {
            $0.text.range(of: query, options: options) != nil
                || $0.appName?.range(of: query, options: options) != nil
        }
    }
}
