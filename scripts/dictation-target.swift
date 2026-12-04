// The text field the end-to-end dictation test pastes into (#45, D-28): a window with one text field that
// writes its text to a file on every change, clears itself when that file is emptied by the harness, and
// quits after a time limit. Usage: dictation-target <text file> <seconds>
import AppKit

let arguments = Array(CommandLine.arguments.dropFirst())
guard arguments.count == 2, let limit = Double(arguments[1]) else {
    FileHandle.standardError.write(Data("usage: dictation-target <text file> <seconds>\n".utf8))
    exit(2)
}

final class Target: NSObject, NSApplicationDelegate, NSTextFieldDelegate {
    let output: URL
    let limit: Double
    let window = NSWindow(contentRect: NSRect(x: 300, y: 300, width: 520, height: 80),
                          styleMask: [.titled], backing: .buffered, defer: false)
    let field = NSTextField(string: "")

    init(output: URL, limit: Double) {
        self.output = output
        self.limit = limit
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        window.title = "Murmeli dictation test"
        field.frame = NSRect(x: 16, y: 24, width: 488, height: 28)
        field.delegate = self
        window.contentView?.addSubview(field)
        try? Data().write(to: output)
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(field)
        Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in self?.clearIfAsked() }
        DispatchQueue.main.asyncAfter(deadline: .now() + limit) { NSApp.terminate(nil) }
    }

    func controlTextDidChange(_ notification: Notification) {
        try? Data(field.stringValue.utf8).write(to: output)
    }

    /// The harness removes the file to clear the field between two cases.
    private func clearIfAsked() {
        guard !FileManager.default.fileExists(atPath: output.path) else { return }
        field.stringValue = ""
        try? Data().write(to: output)
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(field)
    }
}

let app = NSApplication.shared
let delegate = Target(output: URL(fileURLWithPath: arguments[0]), limit: limit)
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
