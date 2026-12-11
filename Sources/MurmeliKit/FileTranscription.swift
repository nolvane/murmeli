import Foundation

/// Transcribing an audio or video file (#117, D-78): the file is read in pieces of about a minute, each cut in the
/// quietest moment before its end so no word is cut in two, and transcribed one after another, so a dictation slips in
/// between two pieces instead of waiting for the whole file.
public enum FileTranscription {
    /// How long a piece is at most, and how far before its end the cut looks for a pause.
    public static let pieceSeconds = 60.0
    public static let searchSeconds = 8.0
    /// The longest file (decision B on the issue): four hours cover almost every recording.
    public static let maximumSeconds = 4 * 3600.0

    public static func fits(seconds: Double) -> Bool {
        seconds.isFinite && seconds <= maximumSeconds
    }

    /// A piece shorter than a second gets silence after it, since the model refuses very short audio; a file's
    /// short last piece would otherwise lose the whole file.
    public static func padded(_ samples: [Float], sampleRate: Double = 16_000) -> [Float] {
        let minimum = Int(sampleRate)
        return samples.count >= minimum ? samples : samples + [Float](repeating: 0, count: minimum - samples.count)
    }

    public static func progress(done: Double, of total: Double) -> Double {
        guard total > 0 else { return 0 }
        return min(1, max(0, done / total))
    }

    /// The pieces' texts in order, one space between them.
    public static func join(_ texts: [String]) -> String {
        texts.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }.joined(separator: " ")
    }

    /// The name a saved transcript gets by default: the audio file's name with `.md`.
    public static func markdownName(for audioName: String) -> String {
        var base = Substring(audioName)
        if let dot = base.lastIndex(of: ".") { base = base[..<dot] }
        return (base.isEmpty ? "Transcript" : String(base)) + ".md"
    }

    /// The Markdown file: the transcript as it is, like a voice note (D-42).
    public static func markdown(_ text: String) -> String {
        text.hasSuffix("\n") ? text : text + "\n"
    }
}

/// Cuts a stream of samples into pieces of at most `pieceSeconds`, each ending in the quietest tenth of a second of
/// its last `searchSeconds`. Holds at most one piece and the chunk being added, never the whole file.
public struct PieceCutter {
    private let pieceLength: Int
    private let searchLength: Int
    private let window: Int
    private var buffer: [Float] = []

    public init(pieceSeconds: Double = FileTranscription.pieceSeconds,
                searchSeconds: Double = FileTranscription.searchSeconds, sampleRate: Double = 16_000) {
        pieceLength = max(1, Int(pieceSeconds * sampleRate))
        searchLength = min(pieceLength, max(0, Int(searchSeconds * sampleRate)))
        window = max(1, Int(0.1 * sampleRate))
    }

    /// Adds samples and returns the pieces that are complete.
    public mutating func add(_ samples: [Float]) -> [[Float]] {
        buffer.append(contentsOf: samples)
        var pieces: [[Float]] = []
        while buffer.count > pieceLength {
            let cut = cutPoint()
            pieces.append(Array(buffer[..<cut]))
            buffer.removeFirst(cut)
        }
        return pieces
    }

    /// The rest after the last complete piece, or nil when nothing is left.
    public mutating func finish() -> [Float]? {
        defer { buffer = [] }
        return buffer.isEmpty ? nil : buffer
    }

    /// Where the buffer's first piece ends: the middle of the quietest window in the search range.
    private func cutPoint() -> Int {
        let start = pieceLength - searchLength
        guard searchLength >= window else { return pieceLength }
        let step = max(1, window / 10)
        var best = pieceLength
        var quietest = Double.infinity
        var position = start
        while position + window <= pieceLength {
            var energy = 0.0
            for index in position..<(position + window) {
                let sample = Double(buffer[index])
                energy += sample * sample
            }
            // A later window wins a tie, so a silent stretch is cut near its end and the piece stays long.
            if energy <= quietest {
                quietest = energy
                best = position + window / 2
            }
            position += step
        }
        return best
    }
}
