#if MURMELI_TOOLS
import AppKit
import MurmeliKit

/// Murmeli's command-line tools and UI checks, only in the tools build (`TOOLS=1 scripts/build-app.sh`, D-154): the app people
/// install takes no commands.
enum Tools {
    /// In the tools build's binary only; `scripts/build-app.sh` looks for it.
    static let marker = "MURMELI_TOOLS_ACTIVE"

    /// Runs the tool the arguments name and exits; returns when they name none.
    static func run(_ arguments: [String]) {
        switch arguments.first {
        case "render-previews":
            MainActor.assumeIsolated { exit(PreviewRenderer.run(arguments)) }
        case "readme-pictures":
            MainActor.assumeIsolated { exit(ReadmePictures.run(arguments)) }
        case "demo":
            MainActor.assumeIsolated { DemoMode.run(arguments) }
            exit(0)
        case "website-icon": websiteIcon(arguments)
        case "sounds": sounds(arguments)
        case "meeting-speakers": wait { await MeetingSpeakersTool.run(arguments) }
        case "transcribe": wait { await CommandLineTool.run(arguments) }
        case "transcribe-file": wait { await FileTool.run(arguments) }
        case "translate": wait { await TranslateTool.run(arguments) }
        case "rewrite": wait { await RewriteTool.run(arguments) }
        case "tools": print(marker); exit(0)
        default: return
        }
    }

    private static func wait(_ tool: @escaping @MainActor () async -> Int32) -> Never {
        Task { @MainActor in exit(await tool()) }
        RunLoop.main.run()
        exit(1)
    }

    /// Loads one website's icon as the app does, to try the loader on real sites (#237, D-123); never run by Local CI.
    private static func websiteIcon(_ arguments: [String]) -> Never {
        guard arguments.count == 3 else { fail("usage: Murmeli website-icon <host> <file.png>", 2) }
        wait {
            guard let png = await WebsiteIconLoader.load(host: arguments[1]) else {
                print("No icon")
                return 1
            }
            do {
                try png.write(to: URL(fileURLWithPath: arguments[2]))
                print("Wrote \(png.count) bytes")
                return 0
            } catch {
                fail(error.localizedDescription, 1)
            }
        }
    }

    /// Writes Murmeli's own sounds as WAV files to listen to them (#150, D-77).
    private static func sounds(_ arguments: [String]) -> Never {
        guard arguments.count == 2 else { fail("usage: Murmeli sounds <folder>", 2) }
        let folder = URL(fileURLWithPath: arguments[1], isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            for kind in MarmotSounds.Kind.allCases {
                try MarmotSounds.wav(kind).write(to: folder.appendingPathComponent("\(kind.rawValue).wav"))
            }
            print("Wrote start.wav, stop.wav and error.wav to \(folder.path)")
            exit(0)
        } catch {
            fail(error.localizedDescription, 1)
        }
    }

    private static func fail(_ message: String, _ status: Int32) -> Never {
        FileHandle.standardError.write(Data("\(message)\n".utf8))
        exit(status)
    }
}
#endif
