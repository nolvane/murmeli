#if MURMELI_TEST_HOOKS
import Foundation
import MurmeliKit

/// `Murmeli meeting-microphone <seconds> [--no-echo]`: records the default microphone for a few seconds as a meeting does, with echo
/// cancellation on (#112, D-82), and prints its channels and how loud it came out after the conversion to mono
/// (#262, D-133). Fails when only exact silence came out, as every meeting did before D-133. The sound stays in memory
/// and is never written. Used by `scripts/test-meeting.sh`, in the test build only; `--no-echo` records without echo cancellation, to compare.
enum MeetingMicrophoneTool {
    @MainActor
    static func run(_ arguments: [String]) async -> Int32 {
        guard arguments.count >= 2, let seconds = Double(arguments[1]), seconds > 0 else {
            printError("Usage: Murmeli meeting-microphone <seconds> [--no-echo]")
            return 2
        }
        let microphone = MeetingMicrophone(deviceUID: nil, cancelsEcho: !arguments.contains("--no-echo"))
        do {
            try microphone.start()
        } catch {
            printError("Microphone failed: \(error.localizedDescription)")
            return 1
        }
        var samples: [Float] = []
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline {
            try? await Task.sleep(for: .milliseconds(250))
            samples += microphone.drain()
        }
        let channels = microphone.inputChannels
        let echo = microphone.cancelsEcho
        microphone.stop()
        samples += microphone.drain()
        let rms = (samples.reduce(0) { $0 + $1 * $1 } / Float(max(samples.count, 1))).squareRoot()
        // "speech": whether a meeting would send this to the model; a quiet room says no.
        print(String(format: "channels %d, echo cancellation %@, captured %.1f s, level %.1f dBFS, sound heard: %@, speech: %@",
                     channels, echo ? "on" : "off", Double(samples.count) / 16_000, 20 * log10(max(rms, 1e-9)),
                     microphone.hasHeardSound ? "yes" : "no", MeetingSilence.hasSpeech(samples) ? "yes" : "no"))
        guard samples.count >= 8_000 else {
            printError("Too little sound captured")
            return 1
        }
        guard microphone.hasHeardSound else {
            printError("The microphone gave only silence")
            return 1
        }
        return 0
    }

    private static func printError(_ message: String) {
        FileHandle.standardError.write(Data((message + "\n").utf8))
    }
}
#endif
