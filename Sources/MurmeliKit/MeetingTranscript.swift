import Foundation

/// A meeting's transcript (#112, D-82): what you said ("Me", the microphone) and what the others said ("Others", the
/// meeting app's sound), in pieces with the time they started. Pure and unit tested; the app writes it as Markdown
/// into the notes folder while the meeting runs, so a crash loses at most the piece being transcribed. Never audio.
public struct MeetingTranscript: Equatable, Sendable {
    public enum Source: String, Sendable, CaseIterable {
        case me, others
    }

    public struct Piece: Equatable, Sendable {
        public var source: Source
        /// Seconds from the start of the recording, pauses left out.
        public var start: Double
        public var text: String
        /// Which of the others spoke, from 1, once speaker separation ran at Stop (#112, part 3); nil before.
        public var speaker: Int?

        public init(source: Source, start: Double, text: String, speaker: Int? = nil) {
            self.source = source
            self.start = start
            self.text = text
            self.speaker = speaker
        }
    }

    /// The longest meeting (decision B on the issue): it stops and saves by itself after two hours.
    public static let maximumSeconds = 2 * 3600.0
    /// How long a piece is at most before it is transcribed while the meeting runs: short, so Stop is quick and a
    /// crash loses little; cut at a pause like a file (#117).
    public static let pieceSeconds = 30.0
    public static let searchSeconds = 6.0
    /// A piece ends at the first pause after this, so the note grows soon after each pause (#275, D-139). 15 s was more
    /// accurate than 30 s in all five languages of the meeting test; 8 s and 12 s were less accurate in some.
    public static let earliestSeconds = 15.0

    public let started: Date
    /// The meeting app's name as macOS shows it, or nil when only the microphone is recorded.
    public var appName: String?
    public private(set) var pieces: [Piece] = []

    public init(started: Date, appName: String?) {
        self.started = started
        self.appName = appName
    }

    /// Adds a piece in time order; an empty one is dropped. Pieces of the two sources arrive out of order, since
    /// each is cut at its own pauses.
    public mutating func add(_ piece: Piece) {
        let text = piece.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        var piece = piece
        piece.text = text
        let index = pieces.firstIndex { $0.start > piece.start } ?? pieces.count
        pieces.insert(piece, at: index)
    }

    public var isEmpty: Bool { pieces.isEmpty }

    /// Replaces what the others said with the pieces transcribed per speaker after the meeting (#112, part 3).
    public mutating func replaceOthers(with others: [Piece]) {
        pieces.removeAll { $0.source == .others }
        for piece in others { add(piece) }
    }

    /// The speakers found among the others, in order.
    public var speakers: [Int] {
        Array(Set(pieces.compactMap(\.speaker))).sorted()
    }

    /// `h:mm:ss` from the start, or `m:ss` under an hour.
    public static func clock(_ seconds: Double) -> String {
        let total = max(0, Int(seconds.rounded(.down)))
        let hours = total / 3600, minutes = (total % 3600) / 60, rest = total % 60
        return hours > 0 ? String(format: "%d:%02d:%02d", hours, minutes, rest) : String(format: "%d:%02d", minutes, rest)
    }

    /// The Markdown file: a heading with the date, then one paragraph per turn. Consecutive pieces of one source
    /// make one turn, so a long answer cut at its pauses reads as one paragraph. `names` labels the sources in the
    /// app's language ("Me", "Others").
    /// `speakerName` labels each of the others once they were told apart (#112, part 3).
    public func markdown(names: [Source: String], heading: String,
                         speakerName: (Int) -> String = { "Speaker \($0)" }) -> String {
        // Without Markdown signs, so a meeting reads like a note (#272, D-138): the title as the first line, plain turns.
        var lines = [heading, ""]
        var current: (source: Source, speaker: Int?, start: Double, texts: [String])?
        func flush() {
            guard let turn = current else { return }
            let name = turn.speaker.map(speakerName) ?? names[turn.source] ?? turn.source.rawValue
            lines.append("\(name) (\(Self.clock(turn.start))): " + turn.texts.joined(separator: " "))
            lines.append("")
        }
        for piece in pieces {
            if current?.source == piece.source, current?.speaker == piece.speaker {
                current?.texts.append(piece.text)
            } else {
                flush()
                current = (piece.source, piece.speaker, piece.start, [piece.text])
            }
        }
        flush()
        return lines.joined(separator: "\n")
    }

    /// Whether a note is a recorded meeting (#240, D-122): after its first line, whatever that says, the first paragraph is
    /// a turn as `markdown` writes it, `name (m:ss): ` or `(h:mm:ss)`, or as meetings recorded before #272 have it,
    /// `**name** (m:ss): ` (D-138). The structure is the same in every language, and it stays after the heading is edited
    /// or the file renamed; a note whose turn-like line is further down isn't one.
    public static func isMeeting(text: String) -> Bool {
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false).dropFirst()
        guard let first = lines.first(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }) else { return false }
        return first.range(of: #"^\*\*[^*\n]+\*\* \((\d+:)?\d{1,2}:\d{2}\): "#, options: .regularExpression) != nil
            || turnNameLength(ofParagraph: String(first)) != nil
    }

    private static let signedTurn = try! NSRegularExpression(pattern: #"^\*\*([^*\n]+)\*\*( \((?:\d+:)?\d{1,2}:\d{2}\): )"#)

    /// A meeting recorded before #272 as today's are written, for showing it (D-155): the title without its heading sign and
    /// each turn's name without its bold signs. Every other sign stays, and so does any other text, unchanged.
    public static func withoutSigns(_ text: String) -> String {
        guard isMeeting(text: text) else { return text }
        var lines = text.components(separatedBy: "\n")
        // Its first turn tells an older meeting from a newer one, in which a sign is one you typed yourself.
        guard lines.dropFirst().first(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty })?.hasPrefix("**") == true
        else { return text }
        for index in lines.indices.dropFirst() where lines[index].hasPrefix("**") {
            let line = lines[index]
            // Only the line's start is searched: a turn can be thousands of characters long.
            let start = String(line.prefix(200))
            let range = NSRange(location: 0, length: (start as NSString).length)
            guard signedTurn.firstMatch(in: start, range: range) != nil else { continue }
            lines[index] = signedTurn.stringByReplacingMatches(in: start, range: range, withTemplate: "$1$2")
                + line.dropFirst(200)
        }
        lines[0] = lines[0].replacingOccurrences(of: #"^#{1,6}\s+"#, with: "", options: .regularExpression)
        return lines.joined(separator: "\n")
    }

    private static let turn = try! NSRegularExpression(pattern: #"^([^*\s][^\n]{0,79}?) \((?:\d+:)?\d{1,2}:\d{2}\): "#)

    /// The length (UTF-16) of a turn's name at the start of a paragraph as `markdown` writes it (#272, D-138), for the
    /// Meetings page to show it in bold; nil for any other paragraph and for an older turn with its own bold signs.
    public static func turnNameLength(ofParagraph paragraph: String) -> Int? {
        let prefix = String(paragraph.prefix(120))
        let range = NSRange(location: 0, length: (prefix as NSString).length)
        guard let match = turn.firstMatch(in: prefix, range: range) else { return nil }
        return match.range(at: 1).length
    }
}
