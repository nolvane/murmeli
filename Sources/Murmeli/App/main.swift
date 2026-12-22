import AppKit
import MurmeliKit

let arguments = Array(CommandLine.arguments.dropFirst())

#if MURMELI_TOOLS
Tools.run(arguments)
#endif
#if MURMELI_TEST_HOOKS
// Checks of the meeting's recording (`scripts/test-meeting.sh`), in the test build only (D-152).
if arguments.first == "meeting-microphone" || arguments.first == "meeting-tap" {
    Task { @MainActor in
        exit(arguments.first == "meeting-tap" ? await MeetingTapTool.run(arguments) : await MeetingMicrophoneTool.run(arguments))
    }
    RunLoop.main.run()
}
#endif

// The app takes no commands (D-154): a tool's name says so instead of starting a second Murmeli.
if LaunchArguments.nameCommand(arguments) {
    FileHandle.standardError.write(Data("This Murmeli has no commands. Its tools are in the tools build: TOOLS=1 scripts/build-app.sh\n".utf8))
    exit(64)
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    withExtendedLifetime(delegate) {
        app.run()
    }
}
