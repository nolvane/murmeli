import AppKit

/// Finder's "Transcribe with Murmeli" (#117, D-78): the Services entry in Info.plist (`NSServices`) sends the
/// selected audio and video files here.
final class FileServices: NSObject {
    var transcribe: ([URL]) -> Void = { _ in }

    @objc func transcribeFiles(_ pasteboard: NSPasteboard, userData: String?,
                               error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        let files = urls.filter(FileTranscriptWindows.accepts)
        guard !files.isEmpty else {
            error.pointee = String(localized: "Choose audio or video files to transcribe.") as NSString
            return
        }
        transcribe(files)
    }
}
