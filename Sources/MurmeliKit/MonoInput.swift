import AVFoundation

/// The microphone turned into the 16 kHz mono the speech model takes (D-133).
public enum MonoInput {
    /// A converter from `input` to `output` (mono). One or two channels are mixed down. With more, as macOS hands over the
    /// microphone while echo cancellation is on (four channels, each the same processed voice), the first channel is
    /// taken: `AVAudioConverter`'s mix-down of more than two channels gives only silence (#262, D-133).
    public static func converter(from input: AVAudioFormat, to output: AVAudioFormat) -> AVAudioConverter? {
        guard let converter = AVAudioConverter(from: input, to: output) else { return nil }
        if input.channelCount > 2 {
            converter.channelMap = [0]
        } else {
            converter.downmix = true
        }
        return converter
    }
}
