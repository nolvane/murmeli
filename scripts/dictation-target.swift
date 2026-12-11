// The text field the end-to-end dictation test pastes into (#45, D-28): a window with one text field that
// writes its text to a file on every change, clears itself when that file is emptied by the harness, and
// quits after a time limit. For words from corrections (#77, D-41) it corrects a word by hand when the harness
// writes "<old> <new>" to "<text file>.correct", then hides itself, as leaving the app does. For rewriting (#95)
// it also has a web field, a contenteditable area in a WKWebView whose page is https://rewrite-test.example/ (loaded
// from a string, no network), like the fields of Slack or a browser; "web" or "plain" in "<text file>.focus" picks
// the field. Usage: dictation-target <text file> <seconds>
import AppKit
import WebKit

let arguments = Array(CommandLine.arguments.dropFirst())
guard arguments.count == 2, let limit = Double(arguments[1]) else {
    FileHandle.standardError.write(Data("usage: dictation-target <text file> <seconds>\n".utf8))
    exit(2)
}

final class Target: NSObject, NSApplicationDelegate, NSTextFieldDelegate, WKScriptMessageHandler, WKNavigationDelegate {
    let output: URL
    let limit: Double
    let window = NSWindow(contentRect: NSRect(x: 300, y: 300, width: 520, height: 200),
                          styleMask: [.titled], backing: .buffered, defer: false)
    let field = NSTextField(string: "")
    lazy var web: WKWebView = {
        let configuration = WKWebViewConfiguration()
        configuration.userContentController.add(self, name: "text")
        return WKWebView(frame: NSRect(x: 16, y: 16, width: 488, height: 120), configuration: configuration)
    }()
    /// Whether the web field has the focus: its text then comes from the page, not from the plain field.
    var webActive = false
    /// A focus request waits until the page has loaded.
    var pageLoaded = false

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        pageLoaded = true
    }
    static let page = """
        <html><body style="margin:0;font:14px -apple-system"><div id="t" contenteditable="true"
        style="min-height:110px;border:1px solid #999;padding:4px"></div><script>
        const t = document.getElementById("t");
        t.addEventListener("input", () => webkit.messageHandlers.text.postMessage(t.innerText));
        </script></body></html>
        """

    init(output: URL, limit: Double) {
        self.output = output
        self.limit = limit
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        window.title = "Murmeli dictation test"
        field.frame = NSRect(x: 16, y: 152, width: 488, height: 28)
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
        window.contentView?.addSubview(web)
        web.navigationDelegate = self
        web.loadHTMLString(Self.page, baseURL: URL(string: "https://rewrite-test.example/"))
        try? Data().write(to: output)
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(field)
        Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
            self?.clearIfAsked()
            self?.focusIfAsked()
            self?.correctIfAsked()
            self?.selectIfAsked()
            self?.writeIfChanged()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + limit) { NSApp.terminate(nil) }
    }

    func controlTextDidChange(_ notification: Notification) {
        written = field.stringValue
        try? Data(written.utf8).write(to: output)
    }

    /// The web field's text, on every change.
    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard webActive, let text = message.body as? String else { return }
        written = text.trimmingCharacters(in: .newlines)
        try? Data(written.utf8).write(to: output)
    }

    /// "web" or "plain" in `<text file>.focus` moves the focus there, once the page has loaded, and writes
    /// `<text file>.focused` when the field has it.
    private func focusIfAsked() {
        let request = output.appendingPathExtension("focus")
        guard pageLoaded, let text = try? String(contentsOf: request, encoding: .utf8) else { return }
        try? FileManager.default.removeItem(at: request)
        let done = output.appendingPathExtension("focused")
        webActive = text.trimmingCharacters(in: .whitespacesAndNewlines) == "web"
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        if webActive {
            window.makeFirstResponder(web)
            web.evaluateJavaScript("t.focus(); document.activeElement === t") { result, _ in
                if result as? Bool == true { try? Data().write(to: done) }
            }
        } else {
            window.makeFirstResponder(field)
            try? Data().write(to: done)
        }
    }

    /// Text that arrived without a change notification (set through Accessibility) is written too.
    private var written = ""
    private func writeIfChanged() {
        guard !webActive else { return }
        let text = (field.currentEditor()?.string) ?? field.stringValue
        guard text != written, FileManager.default.fileExists(atPath: output.path) else { return }
        written = text
        try? Data(text.utf8).write(to: output)
    }

    /// Replaces the first `<old>` in the field by `<new>`, as typing over it would, then leaves the app; clearing
    /// the field brings it back.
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
        NSApp.hide(nil)
    }

    /// `<text file>.select` puts its text into the plain field and selects all of it (#132), then writes
    /// `<text file>.selected`; an empty request leaves the field empty with nothing selected.
    private func selectIfAsked() {
        let request = output.appendingPathExtension("select")
        guard let text = try? String(contentsOf: request, encoding: .utf8) else { return }
        try? FileManager.default.removeItem(at: request)
        webActive = false
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        field.stringValue = text
        window.makeFirstResponder(field)
        if text.isEmpty {
            field.currentEditor()?.selectedRange = NSRange(location: 0, length: 0)
        } else {
            field.currentEditor()?.selectAll(nil)
        }
        written = field.stringValue
        try? Data(written.utf8).write(to: output)
        try? Data().write(to: output.appendingPathExtension("selected"))
    }

    /// The harness removes the file to clear the field between two cases.
    private func clearIfAsked() {
        guard !FileManager.default.fileExists(atPath: output.path) else { return }
        field.stringValue = ""
        web.evaluateJavaScript("t.innerText = ''")
        written = ""
        try? Data().write(to: output)
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        if webActive {
            window.makeFirstResponder(web)
            web.evaluateJavaScript("t.focus()")
        } else {
            window.makeFirstResponder(field)
        }
    }
}

let app = NSApplication.shared
let delegate = Target(output: URL(fileURLWithPath: arguments[0]), limit: limit)
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
