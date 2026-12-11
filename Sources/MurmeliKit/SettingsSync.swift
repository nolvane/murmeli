import Foundation

/// One Mac's synced settings (#121, D-80), written as its own file in the chosen folder, so two Macs never write the
/// same file and a sync tool never has to choose between them. Values are JSON text, kept as written, so a setting
/// or a rule this version doesn't know is passed on unchanged.
public struct SyncFile: Codable, Equatable, Sendable {
    public struct Stamped: Codable, Equatable, Sendable {
        /// The value as JSON text; nil for a removed entry.
        public var value: String?
        public var changed: Date
        public init(value: String?, changed: Date) {
            self.value = value
            self.changed = changed
        }
    }

    public var format = SettingsSync.format
    /// A random ID made on this Mac, never its name.
    public var device: String
    public var values: [String: Stamped] = [:]
    /// Lists merged entry by entry (rewriting rules by app and by website), by their ID.
    public var entries: [String: [String: Stamped]] = [:]

    public init(device: String) {
        self.device = device
    }

    public mutating func set(_ key: String, _ value: String, at date: Date) {
        values[key] = Stamped(value: value, changed: date)
    }

    public mutating func setEntry(_ list: String, id: String, _ value: String, at date: Date) {
        entries[list, default: [:]][id] = Stamped(value: value, changed: date)
    }

    public mutating func removeEntry(_ list: String, id: String, at date: Date) {
        entries[list, default: [:]][id] = Stamped(value: nil, changed: date)
    }

    /// The entries of a list that are there (not removed), by ID.
    public func liveEntries(_ list: String) -> [String: String] {
        (entries[list] ?? [:]).compactMapValues(\.value)
    }
}

public enum SettingsSync {
    public static let format = 1
    static let prefix = "Murmeli Settings "

    public static func fileName(device: String) -> String { "\(prefix)\(device).json" }

    /// The device ID of a settings file's name; nil for any other file, also a copy a sync tool made of one.
    public static func device(fromFileName name: String) -> String? {
        guard name.hasPrefix(prefix), name.hasSuffix(".json") else { return nil }
        let id = name.dropFirst(prefix.count).dropLast(5)
        guard !id.isEmpty, id.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" }) else { return nil }
        return String(id)
    }

    /// Times keep their fractions of a second: two changes in the same second must still have an order.
    nonisolated(unsafe) private static let fractional: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()
    nonisolated(unsafe) private static let whole = ISO8601DateFormatter()
    private static let lock = NSLock()

    public static func encode(_ file: SyncFile) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(lock.withLock { fractional.string(from: date) })
        }
        return try encoder.encode(file)
    }

    /// A file's settings, or nil when it can't be read: damaged, half written, or from a newer format.
    public static func decode(_ data: Data) -> SyncFile? {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let text = try decoder.singleValueContainer().decode(String.self)
            guard let date = lock.withLock({ fractional.date(from: text) ?? whole.date(from: text) }) else {
                throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "not a date"))
            }
            return date
        }
        guard let file = try? decoder.decode(SyncFile.self, from: data), file.format == format else { return nil }
        return file
    }

    /// Every file together: the newest change of each setting and of each entry wins; equal times go to the larger
    /// device ID, so every Mac picks the same.
    public static func merge(_ files: [SyncFile]) -> SyncFile {
        var merged = SyncFile(device: "")
        func newer(_ candidate: SyncFile.Stamped, _ device: String, than current: (SyncFile.Stamped, String)?) -> Bool {
            guard let (stamp, owner) = current else { return true }
            return candidate.changed > stamp.changed || (candidate.changed == stamp.changed && device > owner)
        }
        var valueOwners: [String: String] = [:]
        var entryOwners: [String: [String: String]] = [:]
        for file in files {
            for (key, stamped) in file.values {
                let current = merged.values[key].map { ($0, valueOwners[key] ?? "") }
                if newer(stamped, file.device, than: current) {
                    merged.values[key] = stamped
                    valueOwners[key] = file.device
                }
            }
            for (list, items) in file.entries {
                for (id, stamped) in items {
                    let current = merged.entries[list]?[id].map { ($0, entryOwners[list]?[id] ?? "") }
                    if newer(stamped, file.device, than: current) {
                        merged.entries[list, default: [:]][id] = stamped
                        entryOwners[list, default: [:]][id] = file.device
                    }
                }
            }
        }
        return merged
    }

    /// What this Mac should take from the others: values and entries changed later than its own.
    public static func incoming(mine: SyncFile, others: [SyncFile]) -> SyncFile {
        let merged = merge([mine] + others)
        var changes = SyncFile(device: mine.device)
        for (key, stamped) in merged.values where stamped != mine.values[key] {
            changes.values[key] = stamped
        }
        for (list, items) in merged.entries {
            for (id, stamped) in items where stamped != mine.entries[list]?[id] {
                changes.entries[list, default: [:]][id] = stamped
            }
        }
        return changes
    }

    /// Copies of the dictionary a sync tool kept next to it when two Macs changed it while apart: `Dictionary 2.txt`,
    /// `Dictionary (1).txt`, or a name that says it is a conflict (`Dictionary (Conflicted copy …).txt`,
    /// `Dictionary.sync-conflict-….txt`); never the dictionary itself, a file of yours such as `Dictionary Notes.txt`,
    /// or a placeholder of a file not downloaded yet.
    public static func dictionaryCopies(in names: [String], dictionary: String = DictionaryLocation.fileName) -> [String] {
        let base = (dictionary as NSString).deletingPathExtension
        let ext = (dictionary as NSString).pathExtension
        return names.filter { name in
            guard name != dictionary, name.hasPrefix(base), name.hasSuffix(".\(ext)") else { return false }
            let middle = String(name.dropFirst(base.count).dropLast(ext.count + 1))
            guard !middle.isEmpty else { return false }
            if middle.range(of: #"^ \d{1,3}$|^ \(\d{1,3}\)$"#, options: .regularExpression) != nil { return true }
            return middle.range(of: "conflict", options: .caseInsensitive) != nil
        }.sorted()
    }
}
