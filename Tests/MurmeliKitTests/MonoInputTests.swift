import AVFoundation
import MurmeliKit
import Testing

@Suite("Microphone to mono (#262, D-133)")
struct MonoInputTests {
    private let mono = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1, interleaved: false)!

    /// A 0.1 s tone at 48 kHz on every channel, as the microphone hands it over.
    private func tone(channels: AVAudioChannelCount) -> AVAudioPCMBuffer {
        let format = channels <= 2
            ? AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 48_000, channels: channels, interleaved: false)!
            : AVAudioFormat(standardFormatWithSampleRate: 48_000,
                            channelLayout: AVAudioChannelLayout(layoutTag: kAudioChannelLayoutTag_DiscreteInOrder | channels)!)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4_800)!
        buffer.frameLength = 4_800
        for channel in 0..<Int(channels) {
            for index in 0..<4_800 { buffer.floatChannelData![channel][index] = 0.3 * sin(Float(index) * 0.05) }
        }
        return buffer
    }

    private func converted(_ buffer: AVAudioPCMBuffer) -> [Float] {
        let converter = MonoInput.converter(from: buffer.format, to: mono)!
        let output = AVAudioPCMBuffer(pcmFormat: mono, frameCapacity: 2_000)!
        var delivered = false
        _ = converter.convert(to: output, error: nil) { _, status in
            if delivered { status.pointee = .noDataNow; return nil }
            delivered = true
            status.pointee = .haveData
            return buffer
        }
        return Array(UnsafeBufferPointer(start: output.floatChannelData![0], count: Int(output.frameLength)))
    }

    @Test("Sound on one to five channels comes out as sound, not silence", arguments: [1, 2, 3, 4, 5] as [AVAudioChannelCount])
    func keepsSound(channels: AVAudioChannelCount) {
        let samples = converted(tone(channels: channels))
        #expect(samples.count > 1_000)
        let rms = (samples.reduce(0) { $0 + $1 * $1 } / Float(max(samples.count, 1))).squareRoot()
        // The tone is 0.3 high, about 0.21 RMS; a mix-down that gives silence comes out at 0.
        #expect(rms > 0.15, "\(channels) channels came out at RMS \(rms)")
    }
}
