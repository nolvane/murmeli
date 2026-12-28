import Foundation

/// What Murmeli knows about one language pair that macOS downloads for translation (#306, D-158, D-162): the last answers of
/// macOS and the download asked for. Kept while the app runs, so a left page loses nothing.
public struct TranslationPack: Equatable, Sendable {
    public enum Answer: Equatable, Sendable {
        case installed
        case available
        case unavailable
    }

    /// After this the button comes back: macOS names no failed or canceled download.
    public static let downloadLimit: TimeInterval = 10 * 60
    /// macOS sometimes reports an installed pair as not installed while the Mac is short of memory: it counts only when it says
    /// so this many times in a row, this far apart.
    public static let answersNeeded = 3
    public static let answerPause: TimeInterval = 3
    static let downloadPause: TimeInterval = 1

    /// What the row says; nil before the first answer.
    public private(set) var known: Answer?
    private var asked: Date?
    /// Answers other than "installed" in a row since the last check began.
    private var others = 0

    public init() {}

    public func isDownloading(at now: Date) -> Bool {
        // A clock set back must not keep a download for good.
        asked.map { (0..<Self.downloadLimit).contains(now.timeIntervalSince($0)) } ?? false
    }

    /// "Download…" was clicked.
    public mutating func download(at now: Date) { asked = now }

    /// The request to macOS ended with an error: declined, or only the page with the row went, while the download goes on.
    public mutating func requestFailed(pageLeft: Bool) {
        if !pageLeft { asked = nil }
    }

    /// The row appeared, or you came back to Murmeli: macOS is asked anew.
    public mutating func beginCheck() { others = 0 }

    public mutating func answered(_ answer: Answer, at now: Date) {
        if !isDownloading(at: now) { asked = nil }
        guard answer != .installed else {
            known = answer
            asked = nil
            others = 0
            return
        }
        // While it downloads, any other answer only means "not yet".
        guard asked == nil else { return }
        others += 1
        if known != .installed || others >= Self.answersNeeded { known = answer }
    }

    /// How long until macOS is asked again; nil when its answer stands.
    public func nextCheck(at now: Date) -> TimeInterval? {
        if isDownloading(at: now) { return Self.downloadPause }
        return (1..<Self.answersNeeded).contains(others) ? Self.answerPause : nil
    }
}
