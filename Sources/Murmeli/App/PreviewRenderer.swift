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
            ("overlay-message", .message(String(localized: "Nothing to write"), symbol: "waveform.slash"), ""),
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
        let stats = StatsStore(defaults: defaults)
        var sample = DictationStats()
        for day in 0..<9 {
            let date = Date().addingTimeInterval(-Double(day) * 86_400)
            for _ in 0..<(6 + day % 3) {
                sample.record(text: Array(repeating: "Wort", count: 38 + day * 3).joined(separator: " "),
                              speakingSeconds: 17, at: date)
            }
        }
        stats.showForPreview(sample)
        let menuStats = StatsMenuView(stats: sample, typingWordsPerMinute: 40)
            .background(Color(nsColor: .windowBackgroundColor))
        render(menuStats, size: NSHostingView(rootView: menuStats).fittingSize,
               to: folder.appendingPathComponent("menu-stats.png"))
        let settings = SettingsView(
            settings: AppSettings(defaults: defaults), engine: engine,
            dictionaryStore: DictionaryStore(fileURL: dictionaryURL),
            permissions: Permissions(), hotkeys: HotkeyManager(), stats: stats)
        render(settings, size: NSSize(width: 540, height: 1800), to: folder.appendingPathComponent("settings.png"))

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
