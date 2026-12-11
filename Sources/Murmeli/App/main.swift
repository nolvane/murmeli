import AppKit

let arguments = Array(CommandLine.arguments.dropFirst())

if arguments.first == "render-previews" {
    MainActor.assumeIsolated {
        exit(PreviewRenderer.run(arguments))
    }
} else if arguments.first == "demo" {
    MainActor.assumeIsolated {
        DemoMode.run(arguments)
    }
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
