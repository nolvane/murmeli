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

        public init(source: Source, start: Double, text: String) {
            self.source = source
            self.start = start
            self.text = text
        }
    }

    /// The longest meeting (decision B on the issue): it stops and saves by itself after two hours.
    public static let maximumSeconds = 2 * 3600.0
    /// How long a piece is at most before it is transcribed while the meeting runs: short, so Stop is quick and a
    /// crash loses little; cut at a pause like a file (#117).
    public static let pieceSeconds = 30.0
    public static let searchSeconds = 6.0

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

    /// `h:mm:ss` from the start, or `m:ss` under an hour.
    public static func clock(_ seconds: Double) -> String {
        let total = max(0, Int(seconds.rounded(.down)))
        let hours = total / 3600, minutes = (total % 3600) / 60, rest = total % 60
        return hours > 0 ? String(format: "%d:%02d:%02d", hours, minutes, rest) : String(format: "%d:%02d", minutes, rest)
    }

    /// The Markdown file: a heading with the date, then one paragraph per turn. Consecutive pieces of one source
    /// make one turn, so a long answer cut at its pauses reads as one paragraph. `names` labels the sources in the
    /// app's language ("Me", "Others").
    public func markdown(names: [Source: String], heading: String) -> String {
        var lines = ["# \(heading)", ""]
        var current: (source: Source, start: Double, texts: [String])?
        func flush() {
            guard let turn = current else { return }
            lines.append("**\(names[turn.source] ?? turn.source.rawValue)** (\(Self.clock(turn.start))): "
                         + turn.texts.joined(separator: " "))
            lines.append("")
        }
        for piece in pieces {
            if current?.source == piece.source {
                current?.texts.append(piece.text)
            } else {
                flush()
                current = (piece.source, piece.start, [piece.text])
            }
        }
        flush()
        return lines.joined(separator: "\n")
    }
}
