import Foundation
import MurmeliKit
import Testing

@Suite("Murmeli's own sounds (#150, D-77)")
struct MarmotSoundsTests {
    /// The dominant frequency of a stretch of samples, from its zero crossings.
    private func frequency(_ samples: ArraySlice<Float>) -> Double {
        var crossings = 0
        var previous = samples.first ?? 0
        for sample in samples.dropFirst() {
            if (previous < 0) != (sample < 0) { crossings += 1 }
            previous = sample
        }
        return Double(crossings) / 2 / (Double(samples.count) / MarmotSounds.sampleRate)
    }

    @Test("Every sound is under half a second and no louder than the system sounds it replaces")
    func shortAndQuiet() {
        for kind in MarmotSounds.Kind.allCases {
            let samples = MarmotSounds.samples(kind)
            #expect(Double(samples.count) / MarmotSounds.sampleRate < 0.5)
            #expect(MarmotSounds.duration(kind) < 0.5)
            let peak = Double(samples.map { abs($0) }.max() ?? 0)
            // Played at its volume, never above Morse at 0.25 (0.374 × 0.25 = 0.094), the loudest of today's three.
            #expect(peak * Double(MarmotSounds.volume) <= 0.094)
            #expect(peak > 0.25)
        }
    }

    @Test("Start is a bright click, stop a lower one, and the error two clicks far below both (#13)")
    func shapes() {
        func pitch(_ kind: MarmotSounds.Kind, click: Int = 0) -> Double {
            let voice = MarmotSounds.voice(kind)
            let samples = MarmotSounds.samples(kind)
            let offset = voice.clicks.prefix(click).map { Int($0.duration * MarmotSounds.sampleRate) + Int(voice.gap * MarmotSounds.sampleRate) }.reduce(0, +)
            let length = Int(voice.clicks[click].duration * MarmotSounds.sampleRate)
            return frequency(samples[offset..<(offset + length / 2)])
        }
        #expect(abs(pitch(.start) - 1_200) < 150)
        #expect(abs(pitch(.stop) - 800) < 150)
        #expect(pitch(.start) > pitch(.stop) * 1.3)
        #expect(MarmotSounds.voice(.error).clicks.count == 2)
        #expect(pitch(.error) < 600 && pitch(.error, click: 1) < 600)
        #expect(pitch(.stop) > pitch(.error) * 1.3)
    }

    @Test("Start and stop are clicks, at most a tenth of a second, so they go unnoticed in everyday use")
    func short() {
        #expect(MarmotSounds.duration(.start) <= 0.1)
        #expect(MarmotSounds.duration(.stop) <= 0.1)
        #expect(abs(Double(MarmotSounds.samples(.error).count) / MarmotSounds.sampleRate - MarmotSounds.duration(.error)) < 0.001)
    }

    @Test("Each sound fades in and out, so it starts and ends without a pop")
    func noClicks() {
        for kind in MarmotSounds.Kind.allCases {
            let samples = MarmotSounds.samples(kind)
            #expect(abs(samples.first ?? 1) < 0.01)
            #expect(abs(samples.last ?? 1) < 0.01)
        }
    }

    @Test("The WAV file holds the samples as 16-bit mono at 44.1 kHz")
    func wav() {
        let data = MarmotSounds.wav(.start)
        #expect(data.count == 44 + MarmotSounds.samples(.start).count * 2)
        #expect(String(data: data.prefix(4), encoding: .ascii) == "RIFF")
        #expect(String(data: data[8..<16], encoding: .ascii) == "WAVEfmt ")
        let rate = data[24..<28].enumerated().reduce(0) { $0 | (Int($1.element) << (8 * $1.offset)) }
        #expect(rate == 44_100)
    }
}
