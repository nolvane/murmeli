import AppKit
import MurmeliKit
import SwiftUI
import UniformTypeIdentifiers

/// The result windows of transcribed files (#117, D-78): one per file, the files one after another. Opened from the
/// menu's "Transcribe file…", a drop on the menu bar icon, Finder's "Transcribe with Murmeli" and Open With.
@MainActor
final class FileTranscriptWindows {
    private struct Open {
        let transcriber: FileTranscriber
        let controller: HostingWindowController<FileTranscriptView>
        let observer: NSObjectProtocol
    }

    private let engine: TranscriptionEngine
    private let cleanup: () -> FileTranscriber.Cleanup
    private var open: [ObjectIdentifier: Open] = [:]
    private var tail: Task<Void, Never>?

    init(engine: TranscriptionEngine, cleanup: @escaping () -> FileTranscriber.Cleanup) {
        self.engine = engine
        self.cleanup = cleanup
    }

    /// Audio and video files; anything else is refused without a window (AC4).
    nonisolated static func accepts(_ url: URL) -> Bool {
        guard url.isFileURL else { return false }
        let type = (try? url.resourceValues(forKeys: [.contentTypeKey]))?.contentType
            ?? UTType(filenameExtension: url.pathExtension)
        return type?.conforms(to: .audiovisualContent) == true
    }

    var transcribers: [FileTranscriber] { open.values.map(\.transcriber) }

    /// Opens a window for each audio or video file and transcribes them one after another.
    @discardableResult
    func transcribe(_ urls: [URL], activating: Bool = true) -> [FileTranscriber] {
        var started: [FileTranscriber] = []
        for url in urls where Self.accepts(url) {
            let transcriber = FileTranscriber(url: url, engine: engine, cleanup: cleanup)
            var window: NSWindow?
            let controller = HostingWindowController(
                title: url.lastPathComponent, size: NSSize(width: 560, height: 440), minimumSize: NSSize(width: 420, height: 260),
                followsActiveSpace: true
            ) { [unowned self] in
                FileTranscriptView(
                    transcriber: transcriber,
                    copy: { text in
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(text, forType: .string)
                    },
                    save: { text in Self.save(text, for: url, from: window) },
                    retry: { [unowned self] in tail = transcriber.start(after: tail) })
            }
            controller.show(activating: activating)
            window = controller.window
            guard let shown = controller.window else { continue }
            let key = ObjectIdentifier(shown)
            // Closing a window stops its file (AC5) and closes nothing else.
            let observer = NotificationCenter.default.addObserver(
                forName: NSWindow.willCloseNotification, object: shown, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, let closed = self.open.removeValue(forKey: key) else { return }
                    closed.transcriber.cancel()
                    NotificationCenter.default.removeObserver(closed.observer)
                }
            }
            open[key] = Open(transcriber: transcriber, controller: controller, observer: observer)
            tail = transcriber.start(after: tail)
            started.append(transcriber)
        }
        return started
    }

    /// "Transcribe file…": a file picker for audio and video files, several at once (AC1, AC13).
    func choose() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.audiovisualContent]
        panel.message = String(localized: "Choose audio or video files to transcribe.")
        panel.prompt = String(localized: "Transcribe")
        WindowStage.activate()
        guard panel.runModal() == .OK else { return }
        transcribe(panel.urls)
    }

    func closeAll() {
        for item in open.values { item.controller.close() }
    }

    /// "Save as Markdown…": a `.md` file named after the audio file, where you choose (AC8).
    private static func save(_ text: String, for audio: URL, from window: NSWindow?) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = FileTranscription.markdownName(for: audio.lastPathComponent)
        panel.allowedContentTypes = [UTType(filenameExtension: "md") ?? .plainText]
        panel.directoryURL = audio.deletingLastPathComponent()
        let write: (NSApplication.ModalResponse) -> Void = { response in
            guard response == .OK, let url = panel.url else { return }
            let data = Data(FileTranscription.markdown(text).utf8)
            Task.detached {
                do {
                    try data.write(to: url, options: .atomic)
                } catch {
                    await MainActor.run {
                        let alert = NSAlert()
                        alert.messageText = String(localized: "The transcript couldn't be saved.")
                        alert.informativeText = error.localizedDescription
                        alert.runModal()
                    }
                }
            }
        }
        if let window { panel.beginSheetModal(for: window, completionHandler: write) } else { write(panel.runModal()) }
    }
}

/// One file's window: progress with Cancel, then the transcript with Copy and Save as Markdown, or what went wrong.
struct FileTranscriptView: View {
    @ObservedObject var transcriber: FileTranscriber
    let copy: (String) -> Void
    let save: (String) -> Void
    let retry: () -> Void
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: DesignScale.l) {
            switch transcriber.phase {
            case .queued:
                waiting("Waiting for the file before this one…", value: nil)
            case .reading:
                waiting("Reading the file…", value: nil)
            case .waitingForModel:
                waiting("Waiting for the speech model to be ready…", value: nil)
            case let .transcribing(value):
                waiting("Transcribing…", value: value)
            case let .done(text):
                TranscriptText(text: text)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                HStack {
                    Spacer()
                    Button(copied ? "Copied" : "Copy") {
                        copy(text)
                        copied = true
                    }
                    Button("Save as Markdown…") { save(text) }
                        .keyboardShortcut("s")
                        .buttonStyle(.look(.main))
                }
            case let .failed(message, canRetry):
                Spacer()
                Label(message, systemImage: "exclamationmark.triangle")
                    .frame(maxWidth: .infinity)
                    .multilineTextAlignment(.center)
                if canRetry {
                    HStack { Spacer(); Button("Try again", action: retry); Spacer() }
                }
                Spacer()
            case .canceled:
                Spacer()
                Label("Transcription canceled", systemImage: "xmark.circle").frame(maxWidth: .infinity)
                HStack { Spacer(); Button("Try again", action: retry); Spacer() }
                Spacer()
            }
        }
        .padding(DesignScale.xl)
        .frame(minWidth: 420, minHeight: 220)
        .background(.look(.surfaceContent))
        .murmeliLook()
    }

    private func waiting(_ title: LocalizedStringKey, value: Double?) -> some View {
        VStack(alignment: .leading, spacing: DesignScale.m) {
            Spacer()
            Text(title).font(.look(.section))
            if let value {
                ProgressView(value: value)
                Text(value, format: .percent.precision(.fractionLength(0)))
                    .font(.look(.help)).foregroundStyle(.look(.textSecondary)).monospacedDigit()
            } else {
                ProgressView().progressViewStyle(.linear)
            }
            HStack { Spacer(); Button("Cancel") { transcriber.cancel() }.keyboardShortcut(.cancelAction) }
            Spacer()
        }
    }
}

/// A long transcript, selectable and scrolling, drawn by AppKit so hours of text never hold the main thread (AC17).
private struct TranscriptText: NSViewRepresentable {
    let text: String

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        scroll.borderType = .noBorder
        scroll.drawsBackground = false
        (scroll.documentView as? NSTextView)?.drawsBackground = false
        if let view = scroll.documentView as? NSTextView {
            view.isEditable = false
            view.isSelectable = true
            view.font = .look(.body)
            view.textColor = .look(.textPrimary)
            view.textContainerInset = NSSize(width: 8, height: 8)
            view.string = text
        }
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        if let view = scroll.documentView as? NSTextView, view.string != text { view.string = text }
    }
}
