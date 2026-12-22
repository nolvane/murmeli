import AppKit
import MurmeliKit

let arguments = Array(CommandLine.arguments.dropFirst())

if arguments.first == "render-previews" {
    MainActor.assumeIsolated {
        exit(PreviewRenderer.run(arguments))
    }
} else if arguments.first == "demo" {
    MainActor.assumeIsolated {
        DemoMode.run(arguments)
    }
} else if arguments.first == "website-icon" {
    // Loads one website's icon as the app does, to try the loader on real sites (#237, D-123); never run by Local CI.
    guard arguments.count == 3 else {
        FileHandle.standardError.write(Data("usage: Murmeli website-icon <host> <file.png>\n".utf8))
        exit(2)
    }
    Task {
        guard let png = await WebsiteIconLoader.load(host: arguments[1]) else {
            print("No icon")
            exit(1)
        }
        do {
            try png.write(to: URL(fileURLWithPath: arguments[2]))
            print("Wrote \(png.count) bytes")
            exit(0)
        } catch {
            FileHandle.standardError.write(Data("\(error.localizedDescription)\n".utf8))
            exit(1)
        }
    }
    RunLoop.main.run()
} else if arguments.first == "sounds" {
    // Writes Murmeli's own sounds as WAV files to listen to them (#150, D-77).
    guard arguments.count == 2 else {
        FileHandle.standardError.write(Data("usage: Murmeli sounds <folder>\n".utf8))
        exit(2)
    }
    let folder = URL(fileURLWithPath: arguments[1], isDirectory: true)
    do {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for kind in MarmotSounds.Kind.allCases {
            try MarmotSounds.wav(kind).write(to: folder.appendingPathComponent("\(kind.rawValue).wav"))
        }
        print("Wrote start.wav, stop.wav and error.wav to \(folder.path)")
        exit(0)
    } catch {
        FileHandle.standardError.write(Data("\(error.localizedDescription)\n".utf8))
        exit(1)
    }
} else if arguments.first == "meeting-speakers" {
    Task { @MainActor in
        exit(await MeetingSpeakersTool.run(arguments))
    }
    RunLoop.main.run()
} else if arguments.first == "meeting-microphone" || arguments.first == "meeting-tap" {
    // Checks of the meeting's recording (`scripts/test-meeting.sh`), in the test build only (D-152).
    #if MURMELI_TEST_HOOKS
    Task { @MainActor in
        exit(arguments.first == "meeting-tap" ? await MeetingTapTool.run(arguments) : await MeetingMicrophoneTool.run(arguments))
    }
    RunLoop.main.run()
    #else
    FileHandle.standardError.write(Data("Only in the test build (TEST_HOOKS=1 scripts/build-app.sh)\n".utf8))
    exit(2)
    #endif
} else if arguments.first == "transcribe" {
    Task { @MainActor in
        exit(await CommandLineTool.run(arguments))
    }
    RunLoop.main.run()
} else if arguments.first == "transcribe-file" {
    Task { @MainActor in
        exit(await FileTool.run(arguments))
    }
    RunLoop.main.run()
} else if arguments.first == "translate" {
    Task { @MainActor in
        exit(await TranslateTool.run(arguments))
    }
    RunLoop.main.run()
} else if arguments.first == "rewrite" {
    Task { @MainActor in
        exit(await RewriteTool.run(arguments))
    }
    RunLoop.main.run()
} else {
    MainActor.assumeIsolated {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) {
            app.run()
        }
    }
}
