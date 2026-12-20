import Foundation
import MurmeliKit
import Testing

@Suite("A meeting piece's silence (#262, D-133)")
struct MeetingSilenceTests {
    private let rate = 16_000

    /// Noise at `decibels` RMS, the same every run.
    private func noise(seconds: Double, decibels: Float) -> [Float] {
        var state: UInt32 = 12_345
        let amplitude = pow(10, decibels / 20) * 3.0.squareRoot().floatValue
        return (0..<Int(seconds * Double(rate))).map { _ in
            state = state &* 1_664_525 &+ 1_013_904_223
            return (Float(state) / Float(UInt32.max) * 2 - 1) * amplitude
        }
    }

    /// Speech-like sound: a tone in syllables of about 0.15 s with short gaps, at roughly `decibels` RMS while voiced.
    private func speech(seconds: Double, decibels: Float) -> [Float] {
        let amplitude = pow(10, decibels / 20) * 2.0.squareRoot().floatValue
        return (0..<Int(seconds * Double(rate))).map { index in
            let time = Float(index) / Float(rate)
            let syllable = max(0, sin(time * 2 * .pi * 3))
            return amplitude * syllable * sin(time * 2 * .pi * 180)
        }
    }

    private func mixed(_ base: [Float], _ insert: [Float], at seconds: Double) -> [Float] {
        var out = base
        let offset = Int(seconds * Double(rate))
        for (index, sample) in insert.enumerated() where offset + index < out.count { out[offset + index] += sample }
        return out
    }

    @Test("Four seconds of quiet speech in a 30 s piece of silence are kept (the piece's average dropped them)")
    func quietSparseSpeech() {
        let piece = mixed([Float](repeating: 0, count: 30 * rate), speech(seconds: 4, decibels: -46), at: 10)
        #expect(MeetingSilence.hasSpeech(piece))
    }

    @Test("Quiet speech over a quiet room is kept, also over the -51 dBFS room measured with echo cancellation")
    func speechOverRoom() {
        #expect(MeetingSilence.hasSpeech(mixed(noise(seconds: 30, decibels: -62), speech(seconds: 4, decibels: -44), at: 5)))
        #expect(MeetingSilence.hasSpeech(mixed(noise(seconds: 30, decibels: -51), speech(seconds: 3, decibels: -42), at: 12)))
    }

    @Test("A room's steady noise at -50 dBFS, as the microphone gives it with echo cancellation, is dropped")
    func roomNoise() {
        #expect(!MeetingSilence.hasSpeech(noise(seconds: 30, decibels: -50)))
        #expect(!MeetingSilence.hasSpeech(noise(seconds: 8, decibels: -45)))
    }

    @Test("The app's sound also counts when steady above the gate (a voice over music), as before; the room's never")
    func appSound() {
        let music = noise(seconds: 20, decibels: -45)
        #expect(MeetingSilence.hasSpeech(music, steadyCounts: true))
        #expect(!MeetingSilence.hasSpeech(music))
        #expect(!MeetingSilence.hasSpeech(noise(seconds: 20, decibels: -60), steadyCounts: true))
    }

    @Test("Exact silence and nothing are dropped")
    func silence() {
        #expect(!MeetingSilence.hasSpeech([Float](repeating: 0, count: 30 * rate)))
        #expect(!MeetingSilence.hasSpeech([]))
    }

    @Test("One click in silence is not speech")
    func click() {
        var piece = [Float](repeating: 0, count: 10 * rate)
        for index in 0..<800 { piece[5 * rate + index] = 0.5 }
        #expect(!MeetingSilence.hasSpeech(piece))
    }

    @Test("A short turn under half a second is kept when it is above the gate, and dropped when silent")
    func shortTurn() {
        #expect(MeetingSilence.hasSpeech(speech(seconds: 0.3, decibels: -45)))
        #expect(!MeetingSilence.hasSpeech([Float](repeating: 0, count: 4_000)))
        #expect(!MeetingSilence.hasSpeech(noise(seconds: 0.3, decibels: -60)))
    }

    @Test("Loud talking without pauses is kept")
    func loudTalking() {
        #expect(MeetingSilence.hasSpeech(speech(seconds: 30, decibels: -30)))
        #expect(MeetingSilence.hasSpeech(noise(seconds: 5, decibels: -30)))
    }
}

private extension Double {
    var floatValue: Float { Float(self) }
}

@Suite("An empty meeting's reason and its log line (#262, D-133)")
struct MeetingCountsTests {
    @Test("A microphone that sent only silence, with no app or a silent app, is named as the reason")
    func noMicrophoneSound() {
        let counts = MeetingCounts()
        #expect(MeetingEmptyReason.reason(microphoneHeard: false, appHeard: nil, counts: counts) == .noMicrophoneSound)
        #expect(MeetingEmptyReason.reason(microphoneHeard: false, appHeard: false, counts: counts) == .noMicrophoneSound)
        #expect(MeetingEmptyReason.reason(microphoneHeard: false, appHeard: true, counts: counts) == .nothingSaid)
    }

    @Test("Sound the model turned into no words is told apart from silence")
    func noWords() {
        var counts = MeetingCounts()
        counts.empty = 2
        #expect(MeetingEmptyReason.reason(microphoneHeard: true, appHeard: nil, counts: counts) == .noWords)
        counts.empty = 0
        counts.silent = 3
        #expect(MeetingEmptyReason.reason(microphoneHeard: true, appHeard: nil, counts: counts) == .nothingSaid)
    }

    @Test("The log line holds counts, channels and echo cancellation, nothing else")
    func logLine() {
        var counts = MeetingCounts()
        counts.secondsMe = 125.4
        counts.secondsOthers = 0
        counts.pieces = 6
        counts.silent = 2
        counts.empty = 1
        counts.failed = 0
        counts.microphoneChannels = 4
        counts.echoCancellation = true
        #expect(counts.logLine == "Meeting sound: me 125 s, others 0 s, 6 pieces, 2 silent, 1 empty, 0 failed, microphone 4 ch, echo cancellation on")
    }
}
