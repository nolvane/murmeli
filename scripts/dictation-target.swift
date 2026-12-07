// The text field the end-to-end dictation test pastes into (#45, D-28): a window with one text field that
// writes its text to a file on every change, clears itself when that file is emptied by the harness, and
// quits after a time limit. For words from corrections (#77, D-41) it corrects a word by hand when the harness
// writes "<old> <new>" to "<text file>.correct", then moves the focus to a second field, as leaving the field
// does. Usage: dictation-target <text file> <seconds>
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
    /// Where the focus goes after a correction, so the dictation's field is left.
    let other = NSTextField(string: "")

    init(output: URL, limit: Double) {
        self.output = output
        self.limit = limit
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        window.title = "Murmeli dictation test"
        window.setContentSize(NSSize(width: 520, height: 120))
        field.frame = NSRect(x: 16, y: 64, width: 488, height: 28)
        other.frame = NSRect(x: 16, y: 20, width: 488, height: 28)
        window.contentView?.addSubview(other)
        field.delegate = self
        // ⌘V reaches a text field through the Edit menu's key equivalent; without a menu it does nothing.
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        let editItem = NSMenuItem()
        editItem.submenu = edit
        let menu = NSMenu()
        menu.addItem(NSMenuItem())
        menu.addItem(editItem)
        NSApp.mainMenu = menu
        window.contentView?.addSubview(field)
        try? Data().write(to: output)
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(field)
        Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
            self?.clearIfAsked()
            self?.correctIfAsked()
            self?.writeIfChanged()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + limit) { NSApp.terminate(nil) }
    }

    func controlTextDidChange(_ notification: Notification) {
        written = field.stringValue
        try? Data(written.utf8).write(to: output)
    }

    /// Text that arrived without a change notification (set through Accessibility) is written too.
    private var written = ""
    private func writeIfChanged() {
        let text = (field.currentEditor()?.string) ?? field.stringValue
        guard text != written, FileManager.default.fileExists(atPath: output.path) else { return }
        written = text
        try? Data(text.utf8).write(to: output)
    }

    /// Replaces the first `<old>` in the field by `<new>`, as typing over it would, then leaves the field.
    private func correctIfAsked() {
        let request = output.appendingPathExtension("correct")
        guard let text = try? String(contentsOf: request, encoding: .utf8) else { return }
        try? FileManager.default.removeItem(at: request)
        let parts = text.split(separator: " ").map(String.init)
        guard parts.count == 2, let editor = field.currentEditor() else { return }
        let range = (editor.string as NSString).range(of: parts[0])
        guard range.location != NSNotFound else { return }
        editor.replaceCharacters(in: range, with: parts[1])
        field.stringValue = editor.string
        writeIfChanged()
        window.makeFirstResponder(other)
    }

    /// The harness removes the file to clear the field between two cases.
    private func clearIfAsked() {
        guard !FileManager.default.fileExists(atPath: output.path) else { return }
        field.stringValue = ""
        written = ""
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
