import Foundation
import MurmeliKit

/// `Murmeli meeting-tap <bundle ID or pid:N> <seconds> [--languages en] [--out <file>]`: records the sound an app plays for a few seconds
/// through the same process tap a meeting uses (#112, D-82), then prints what was heard as text. For checking the
/// tap on this Mac (`scripts/test-meeting.sh`); the sound stays in memory and is never written.
enum MeetingTapTool {
    @MainActor
    static func run(_ arguments: [String]) async -> Int32 {
        guard arguments.count >= 3, let seconds = Double(arguments[2]), seconds > 0 else {
            printError("Usage: Murmeli meeting-tap <bundle ID or pid:N> <seconds> [--languages en] [--out <file>]")
            return 2
        }
        let bundleID = arguments[1]
        out = arguments.firstIndex(of: "--out").flatMap { $0 + 1 < arguments.count ? URL(fileURLWithPath: arguments[$0 + 1]) : nil }
        let languages = (arguments.firstIndex(of: "--languages").flatMap { $0 + 1 < arguments.count ? arguments[$0 + 1] : nil } ?? "")
            .split(separator: ",").map(String.init).filter { SpeechLanguages.all.contains($0) }

        let engine = TranscriptionEngine()
        await engine.prepare()
        guard engine.isReady else {
            printError("Model failed to load: \(engine.state)")
            return 1
        }

        // The app may start playing after this starts: look for its processes for up to the whole time.
        let deadline = Date().addingTimeInterval(seconds)
        var tap: AppAudioTap?
        while tap == nil {
            do {
                // "pid:<n>" taps one command-line player, muted, as the check does with `afplay`: test builds only.
                #if MURMELI_TEST_HOOKS
                if bundleID.hasPrefix("pid:"), let pid = pid_t(bundleID.dropFirst(4)) {
                    tap = try AppAudioTap(pid: pid, muted: true)
                } else {
                    tap = try AppAudioTap(bundleID: bundleID)
                }
                #else
                tap = try AppAudioTap(bundleID: bundleID)
                #endif
            } catch AppAudioTapError.appNotPlaying where Date() < deadline {
                try? await Task.sleep(for: .milliseconds(200))
            } catch {
                printError("Tap failed: \(error.localizedDescription)")
                return 1
            }
        }
        guard let tap else { return 1 }
        do {
            try tap.start()
        } catch {
            printError("Tap failed: \(error.localizedDescription)")
            return 1
        }
        var samples: [Float] = []
        while Date() < deadline {
            try? await Task.sleep(for: .milliseconds(250))
            samples += tap.drain()
        }
        tap.stop()
        samples += tap.drain()
        let peak = samples.map(abs).max() ?? 0
        printError(String(format: "captured %.1f s from %d processes, peak %.3f, sound heard: %@",
                          Double(samples.count) / 16_000, tap.processes.count, peak, tap.hasHeardSound ? "yes" : "no"))
        guard samples.count >= 16_000 else {
            printError("Too little sound captured")
            return 1
        }
        do {
            let raw = try await engine.transcribe(FileTranscription.padded(samples), boost: false,
                                                  script: SpeechLanguages.commonScript(of: languages))
            let text = TextPostProcessor.process(raw, dictionary: .empty, swissSpelling: false)
            print(text)
            write("text: \(text)")
            return 0
        } catch {
            printError("Transcription failed: \(error.localizedDescription)")
            return 1
        }
    }

    /// `--out <file>`: the same lines in a file, for a run started with `open`, which has no terminal. The release
    /// check starts the test build that way so macOS asks the test build itself for the system audio permission.
    nonisolated(unsafe) private static var out: URL?

    private static func printError(_ message: String) {
        FileHandle.standardError.write(Data((message + "\n").utf8))
        write(message)
    }

    private static func write(_ line: String) {
        guard let out else { return }
        let data = Data((line + "\n").utf8)
        if let handle = try? FileHandle(forWritingTo: out) {
            handle.seekToEndOfFile()
            handle.write(data)
            try? handle.close()
        } else {
            try? data.write(to: out)
        }
    }
}
