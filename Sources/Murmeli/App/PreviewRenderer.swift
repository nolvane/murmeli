import AppKit
import MurmeliKit
import SwiftUI

/// `Murmeli render-previews <folder>`
///
/// Renders the overlay states and the settings window to PNG files without touching the screen,
/// for checking the UI and for the README.
@MainActor
enum PreviewRenderer {

    static func run(_ arguments: [String]) -> Int32 {
        guard arguments.count >= 2 else {
            FileHandle.standardError.write(Data("Usage: Murmeli render-previews <folder>\n".utf8))
            return 2
        }
        let folder = URL(fileURLWithPath: arguments[1], isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)

        let overlayStates: [(String, OverlayModel.Phase, String)] = [
            ("overlay-listening", .listening, "Guten Morgen, ich möchte heute Nachmittag einen Termin vereinbaren"),
            ("overlay-transcribing", .transcribing, ""),
            ("overlay-done", .done, ""),
            ("overlay-message", .message("Copied. Press ⌘V to paste", symbol: "doc.on.clipboard"), ""),
        ]
        for (name, phase, text) in overlayStates {
            let model = OverlayModel()
            for step in 0..<40 {
                model.meter.push(Float(0.55 + 0.4 * sin(Double(step) * 0.8)))
            }
            model.phase = phase
            model.previewText = text
            let view = OverlayView(model: model)
                .background(LinearGradient(colors: [Color(red: 0.55, green: 0.62, blue: 0.75),
                                                    Color(red: 0.82, green: 0.78, blue: 0.86)],
                                           startPoint: .top, endPoint: .bottom))
            render(view, size: NSSize(width: 640, height: 180), to: folder.appendingPathComponent("\(name).png"))
        }

        let dictionaryURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("murmeli-preview-\(UUID().uuidString)")
            .appendingPathComponent("Dictionary.txt")
        try? FileManager.default.createDirectory(
            at: dictionaryURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? "Kubernetes\nZürichsee\nchat gpt -> ChatGPT\nneue Zeile -> \\n\n"
            .write(to: dictionaryURL, atomically: true, encoding: .utf8)

        let defaults = UserDefaults(suiteName: "murmeli.preview.\(UUID().uuidString)") ?? .standard
        let engine = TranscriptionEngine()
        engine.showStateForPreview(.ready)
        let settings = SettingsView(
            settings: AppSettings(defaults: defaults), engine: engine,
            dictionaryStore: DictionaryStore(fileURL: dictionaryURL),
            permissions: Permissions(), hotkeys: HotkeyManager())
        render(settings, size: NSSize(width: 540, height: 1500), to: folder.appendingPathComponent("settings.png"))

        print("Wrote previews to \(folder.path)")
        return 0
    }

    private static func render<V: View>(_ view: V, size: NSSize, to url: URL) {
        let host = NSHostingView(rootView: view)
        host.frame = NSRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        // Give SwiftUI a few run loop turns to lay out and draw.
        RunLoop.main.run(until: Date().addingTimeInterval(0.4))
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
        host.cacheDisplay(in: host.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }
}
