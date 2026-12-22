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
/// its last `searchSeconds`. With `earliestSeconds` (a meeting, #275, D-139), a piece already ends at the first pause
/// after that: 0.3 s of silence (-54 dBFS), or 0.3 s quieter than a quarter of the piece's speech so far that is also a
/// quarter of the sound right around it or a steady noise, so a quiet voice after a loud one is no pause (#282, D-144).
/// Holds at most one piece and the chunk being added, never the whole file.
public struct PieceCutter {
    private let pieceLength: Int
    private let searchLength: Int
    private let window: Int
    private var buffer: [Float] = []
    /// The early cut: its length, the pause's length and step, and how far the buffer was searched with its energy.
    private let earliestLength: Int?
    private let pauseLength: Int
    private let pauseStep: Int
    /// How far around a possible pause the sound is compared.
    private let around: Int
    private var searched = 0
    private var energySearched = 0.0
    /// About -54 dBFS, the meeting's silence gate (`MeetingSilence`), as a mean square.
    private static let silence = 0.002 * 0.002

    public init(pieceSeconds: Double = FileTranscription.pieceSeconds,
                searchSeconds: Double = FileTranscription.searchSeconds, earliestSeconds: Double? = nil,
                sampleRate: Double = 16_000) {
        let piece = max(1, Int(pieceSeconds * sampleRate))
        pieceLength = piece
        searchLength = min(piece, max(0, Int(searchSeconds * sampleRate)))
        window = max(1, Int(0.1 * sampleRate))
        earliestLength = earliestSeconds.map { min(piece, max(1, Int($0 * sampleRate))) }
        pauseLength = max(1, Int(0.3 * sampleRate))
        pauseStep = max(1, Int(0.05 * sampleRate))
        around = max(1, Int(sampleRate))
    }

    /// Samples added and not yet in a piece.
    public var waiting: Int { buffer.count }

    /// Adds samples and returns the pieces that are complete.
    public mutating func add(_ samples: [Float]) -> [[Float]] {
        buffer.append(contentsOf: samples)
        var pieces: [[Float]] = []
        while true {
            if let cut = earlyCut() {
                pieces.append(Array(buffer[..<cut]))
                buffer.removeFirst(cut)
                searched = 0
                energySearched = 0
            } else if buffer.count > pieceLength {
                let cut = cutPoint()
                pieces.append(Array(buffer[..<cut]))
                buffer.removeFirst(cut)
                searched = 0
                energySearched = 0
            } else {
                break
            }
        }
        return pieces
    }

    /// The middle of the first pause that ends after the earliest length, searching only samples not searched before.
    private mutating func earlyCut() -> Int? {
        guard let earliestLength else { return nil }
        // The pause may start a little before the earliest length, as long as the piece is that long at its middle.
        var position = max(searched, earliestLength - pauseLength / 2)
        // The speech before the pause, as a mean square, for a floor of noise that isn't silence.
        while searched < min(position, buffer.count) {
            let sample = Double(buffer[searched])
            energySearched += sample * sample
            searched += 1
        }
        while position + pauseLength <= min(buffer.count, pieceLength) {
            var energy = 0.0
            for index in position..<(position + pauseLength) {
                let sample = Double(buffer[index])
                energy += sample * sample
            }
            let speech = searched > 0 ? energySearched / Double(searched) : 0
            let level = energy / Double(pauseLength)
            if level < Self.silence { return position + pauseLength / 2 }
            if level < speech / 16 {
                // The second after it decides; wait for it, unless the piece is as long as it gets.
                if position + pauseLength + around > buffer.count, buffer.count < pieceLength { return nil }
                if isPause(at: position, level: level) { return position + pauseLength / 2 }
            }
            for index in position..<(position + pauseStep) {
                let sample = Double(buffer[index])
                energySearched += sample * sample
            }
            searched = position + pauseStep
            position += pauseStep
        }
        return nil
    }

    /// Whether the quiet window at `position` is a pause: clearly quieter than the second before and after it, or a noise as
    /// steady as only a room is (its loudest 50 ms at most 3 dB above its quietest). A voice, however quiet, rises and falls with every syllable.
    private func isPause(at position: Int, level: Double) -> Bool {
        let end = min(buffer.count, position + pauseLength + around)
        let before = meanSquare(max(0, position - around)..<position)
        let after = meanSquare(min(end, position + pauseLength)..<end)
        if level < before / 16, level < after / 16 { return true }
        var quietest = Double.infinity, loudest = 0.0
        for start in stride(from: position, to: end - pauseStep + 1, by: pauseStep) {
            let frame = meanSquare(start..<(start + pauseStep))
            quietest = min(quietest, frame)
            loudest = max(loudest, frame)
        }
        return loudest < quietest * 2
    }

    private func meanSquare(_ range: Range<Int>) -> Double {
        guard !range.isEmpty else { return 0 }
        var energy = 0.0
        for index in range { energy += Double(buffer[index]) * Double(buffer[index]) }
        return energy / Double(range.count)
    }

    /// The rest after the last complete piece, or nil when nothing is left.
    public mutating func finish() -> [Float]? {
        defer { buffer = []; searched = 0; energySearched = 0 }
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
