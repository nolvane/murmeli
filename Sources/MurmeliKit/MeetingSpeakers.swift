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
    /// segments joined across gaps of at most `joinGap` seconds, and cut so none is longer than `maxSeconds`, the
    /// most the speech model takes at once. Segments shorter than `minimumSeconds` are dropped: too short to say
    /// anything, and the model's most common mistake.
    public static func turns<ID: Hashable>(_ segments: [(id: ID, start: Double, end: Double)],
                                           joinGap: Double = 1.0, maxSeconds: Double = 30,
                                           minimumSeconds: Double = 0.3) -> [Turn] {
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
            if let last = joined.last, last.speaker == speaker, segment.start - last.end <= joinGap {
                joined[joined.count - 1].end = max(last.end, segment.end)
            } else {
                joined.append(Turn(speaker: speaker, start: segment.start, end: segment.end))
            }
        }
        var turns: [Turn] = []
        for turn in joined {
            var start = turn.start
            while turn.end - start > maxSeconds {
                turns.append(Turn(speaker: turn.speaker, start: start, end: start + maxSeconds))
                start += maxSeconds
            }
            turns.append(Turn(speaker: turn.speaker, start: start, end: turn.end))
        }
        return turns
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
