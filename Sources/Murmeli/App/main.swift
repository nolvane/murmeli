import AppKit

let arguments = Array(CommandLine.arguments.dropFirst())

if arguments.first == "transcribe" {
    Task { @MainActor in
        exit(await CommandLineTool.run(arguments))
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
