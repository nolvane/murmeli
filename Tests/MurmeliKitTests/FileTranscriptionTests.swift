import Foundation
import MurmeliKit
import Testing

@Suite("Transcribing a file (#117, D-78)")
struct FileTranscriptionTests {
    private let rate = 1_000.0

    /// Sound everywhere except silent gaps of `gap` seconds starting at the given seconds.
    private func signal(seconds: Double, gaps: [Double], gap: Double = 0.3) -> [Float] {
        (0..<Int(seconds * rate)).map { index in
            let t = Double(index) / rate
            if gaps.contains(where: { t >= $0 && t < $0 + gap }) { return 0 }
            return Float(sin(Double(index) * 0.7)) * 0.5
        }
    }

    private func cut(_ samples: [Float], chunk: Int, piece: Double = 10, search: Double = 3) -> [[Float]] {
        var cutter = PieceCutter(pieceSeconds: piece, searchSeconds: search, sampleRate: rate)
        var pieces: [[Float]] = []
        var start = 0
        while start < samples.count {
            pieces += cutter.add(Array(samples[start..<min(start + chunk, samples.count)]))
            start += chunk
        }
        if let rest = cutter.finish() { pieces.append(rest) }
        return pieces
    }

    @Test("Pieces put back together are the file, without a sample lost or doubled (AC6)")
    func nothingLostOrDoubled() {
        let samples = signal(seconds: 47, gaps: [8.5, 17, 26.2, 35, 44])
        for chunk in [7, 100, 1_000, 4_096, 60_000] {
            let pieces = cut(samples, chunk: chunk)
            #expect(pieces.flatMap { $0 } == samples)
            #expect(pieces.allSatisfy { Double($0.count) / rate <= 10 })
            #expect(pieces.count == 6)
        }
    }

    @Test("A piece ends in the quietest moment before its length, between words, not inside one")
    func cutsInPauses() {
        let gaps = [8.5, 17, 26.2, 35]
        let pieces = cut(signal(seconds: 40, gaps: gaps), chunk: 512)
        var end = 0.0
        for piece in pieces.dropLast() {
            end += Double(piece.count) / rate
            #expect(gaps.contains { end >= $0 && end <= $0 + 0.3 }, "cut at \(end) s is not in a pause")
        }
    }

    @Test("Without any pause a piece is still cut within its search range, so it never grows")
    func noPause() {
        let pieces = cut(signal(seconds: 25, gaps: []), chunk: 333)
        #expect(pieces.reduce(0) { $0 + $1.count } == 25_000)
        #expect(pieces.dropLast().allSatisfy { (7_000...10_000).contains($0.count) })
    }

    @Test("A file shorter than one piece is one piece; an empty file none")
    func short() {
        #expect(cut(signal(seconds: 4, gaps: []), chunk: 100).map(\.count) == [4_000])
        var cutter = PieceCutter(pieceSeconds: 10, searchSeconds: 3, sampleRate: rate)
        #expect(cutter.add([]).isEmpty)
        #expect(cutter.finish() == nil)
    }

    @Test("The pieces' texts join with one space, empty pieces left out")
    func join() {
        #expect(FileTranscription.join([" Hello there.", "", "  ", "How are you? "]) == "Hello there. How are you?")
        #expect(FileTranscription.join(["", " "]).isEmpty)
    }

    @Test("Saved as Markdown named after the audio file by default (AC8)")
    func markdown() {
        #expect(FileTranscription.markdownName(for: "Interview 3.m4a") == "Interview 3.md")
        #expect(FileTranscription.markdownName(for: "talk.final.mov") == "talk.final.md")
        #expect(FileTranscription.markdownName(for: "notes") == "notes.md")
        #expect(FileTranscription.markdownName(for: ".m4a") == "Transcript.md")
        #expect(FileTranscription.markdown("Line one.\nLine two.") == "Line one.\nLine two.\n")
    }

    @Test("A file up to four hours is transcribed; a longer one is refused")
    func limit() {
        #expect(FileTranscription.fits(seconds: 4 * 3600))
        #expect(!FileTranscription.fits(seconds: 4 * 3600 + 1))
        #expect(!FileTranscription.fits(seconds: .nan))
    }

    @Test("A short last piece gets silence up to one second, a longer one stays as it is")
    func padding() {
        #expect(FileTranscription.padded([0.5, 0.5], sampleRate: 10) == [0.5, 0.5] + [Float](repeating: 0, count: 8))
        #expect(FileTranscription.padded([Float](repeating: 1, count: 12), sampleRate: 10).count == 12)
    }

    @Test("Progress is the share of the file done, never above one")
    func progress() {
        #expect(FileTranscription.progress(done: 30, of: 120) == 0.25)
        #expect(FileTranscription.progress(done: 130, of: 120) == 1)
        #expect(FileTranscription.progress(done: 5, of: 0) == 0)
    }
}
