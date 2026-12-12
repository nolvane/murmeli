import Foundation

/// Telling the others in a meeting apart (#112, part 3, D-83): the speaker model's segments become turns to
/// transcribe, numbered by who spoke first. Pure and unit tested.
public enum MeetingSpeakers {
    /// One stretch of one speaker, in seconds from the start of the others' sound.
    public struct Turn: Equatable, Sendable {
        public var speaker: Int
        public var start: Double
        public var end: Double

        public init(speaker: Int, start: Double, end: Double) {
            self.speaker = speaker
            self.start = start
            self.end = end
        }

        public var duration: Double { end - start }
    }

    /// Turns from the model's segments (any speaker IDs): sorted, numbered 1, 2, … by first appearance, a speaker's
    /// segments joined across gaps of at most `joinGap` seconds, and never overlapping: where two speakers overlap,
    /// the later one starts when the earlier one ends, so no speech is transcribed twice. Segments shorter than
    /// `minimumSeconds` are dropped: too short to say anything, and the model's most common mistake.
    public static func turns<ID: Hashable>(_ segments: [(id: ID, start: Double, end: Double)],
                                           joinGap: Double = 1.0, minimumSeconds: Double = 0.3) -> [Turn] {
        let sorted = segments.filter { $0.end - $0.start >= minimumSeconds }.sorted { $0.start < $1.start }
        var numbers: [ID: Int] = [:]
        var joined: [Turn] = []
        for segment in sorted {
            let speaker: Int
            if let known = numbers[segment.id] {
                speaker = known
            } else {
                speaker = numbers.count + 1
                numbers[segment.id] = speaker
            }
            var start = segment.start
            if let last = joined.last {
                if last.speaker == speaker, start - last.end <= joinGap {
                    joined[joined.count - 1].end = max(last.end, segment.end)
                    continue
                }
                // Overlap with another speaker's turn: this one begins where that one ends.
                start = max(start, last.end)
            }
            guard segment.end - start >= minimumSeconds else { continue }
            joined.append(Turn(speaker: speaker, start: start, end: segment.end))
        }
        return joined
    }

    /// The sound of one turn, padded by `pad` seconds at both ends (the model's boundaries can clip a word's first
    /// sound) but never into a neighbour's turn, and cut at pauses into pieces the speech model takes, like a file.
    /// Each piece with the second it starts at.
    public static func pieces(of turn: Turn, previousEnd: Double, nextStart: Double, in audio: [Float],
                              sampleRate: Double = 16_000, pad: Double = 0.15,
                              pieceSeconds: Double = 30, searchSeconds: Double = 6) -> [(start: Double, samples: [Float])] {
        let start = max(0, max(previousEnd, turn.start - pad))
        let end = min(Double(audio.count) / sampleRate, min(nextStart, turn.end + pad))
        let from = Int(start * sampleRate), to = Int(end * sampleRate)
        guard to > from else { return [] }
        var cutter = PieceCutter(pieceSeconds: pieceSeconds, searchSeconds: searchSeconds)
        var result: [(start: Double, samples: [Float])] = []
        var offset = start
        for piece in cutter.add(Array(audio[from..<to])) + [cutter.finish()].compactMap({ $0 }) {
            result.append((offset, piece))
            offset += Double(piece.count) / sampleRate
        }
        return result
    }

    /// Whether the separated transcript keeps the live one's words: the speaker model misses quiet or very short
    /// remarks, so with clearly fewer words the live "Others" stays.
    public static func keepsEnough(separated: [String], live: [String], ratio: Double = 0.85) -> Bool {
        func words(_ texts: [String]) -> Int {
            texts.reduce(0) { $0 + $1.split(whereSeparator: \.isWhitespace).count }
        }
        let liveWords = words(live)
        return liveWords == 0 || Double(words(separated)) >= ratio * Double(liveWords)
    }

    /// A name typed for a speaker, made safe for the transcript's bold label: one line, no Markdown signs, at most
    /// 40 characters; nil when nothing is left, so the speaker keeps its number.
    public static func cleanName(_ name: String) -> String? {
        let oneLine = name.components(separatedBy: .newlines).joined(separator: " ")
        let allowed = String(oneLine.filter { !"*_`#[]<>\\".contains($0) }).trimmingCharacters(in: .whitespaces)
        guard !allowed.isEmpty else { return nil }
        return String(allowed.prefix(40))
    }
}
