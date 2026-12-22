import Foundation

/// When a meeting ends by itself (#264, D-135). Sure, it stops: the recorded call app let go of the microphone and closed
/// its sound for the grace time (it left the call; quitting is handled by the meeting). Not sure, it asks "Stop
/// recording?": the app let go of the microphone but keeps its sound open (muted, a lobby, or an app that keeps its sound
/// open after the call), or nothing was said for minutes. A question nobody answers stops the meeting after two minutes.
/// Pure: the meeting hands in, on every tick, the app's last known microphone and sound use (from the call watch, D-119),
/// whether the app's sound and my speech were heard, whether it is paused, and the time.
public struct MeetingEnd {
    /// Why it asks.
    public enum Ask: Equatable, Hashable, Sendable {
        /// The app let go of the microphone but keeps its sound open.
        case muted
        /// Nothing was said for minutes: an app that keeps the microphone after the call, or a meeting without an app.
        case silence
    }

    public enum Reason: Equatable, Hashable, Sendable {
        case callEnded
        case unanswered
    }

    public enum Action: Equatable {
        case stop(Reason)
        case ask(Ask)
        /// The question's reason went away by itself: the microphone came back, or sound returned.
        case withdraw
    }

    public struct Read: Equatable {
        /// Whether the recorded app has the microphone, nil while not known (no app, not read yet, a failed read).
        public var appInput: Bool?
        /// Whether the recorded app has its sound output open, nil while not known.
        public var appOutput: Bool?
        /// The app's sound had sound since the last read.
        public var othersSound: Bool
        /// A piece of my microphone with speech came in since the last read.
        public var meSpeech: Bool
        public var paused: Bool
        /// The app's sound was heard at least once in this meeting: without the system audio permission it is only
        /// silence, which says nothing about the call.
        public var othersAudible: Bool
        /// A side that should record can't right now (#281, D-143): its silence says nothing.
        public var sideDown: Bool

        public init(appInput: Bool?, appOutput: Bool?, othersSound: Bool, meSpeech: Bool, paused: Bool,
                    othersAudible: Bool = true, sideDown: Bool = false) {
            self.appInput = appInput
            self.appOutput = appOutput
            self.othersSound = othersSound
            self.meSpeech = meSpeech
            self.paused = paused
            self.othersAudible = othersAudible
            self.sideDown = sideDown
        }
    }

    /// How long the app must have let go of the microphone (and closed its sound, for a stop) before it acts: longer than
    /// the call watch's allowance for a device change (`CallDetector.quietReads`), because a stop can't be undone.
    public static let grace: TimeInterval = 15
    /// Minutes without a word before it asks (Decision B: also for a meeting without an app).
    public static let silence: TimeInterval = 300
    /// A question nobody answers stops the meeting after this (Decision A).
    public static let answerTime: TimeInterval = 120

    private let recordsApp: Bool
    /// The app had the microphone at least once in this meeting: before that, nothing ends it by itself (AC4).
    private var armed = false
    private var micGoneSince: Date?
    /// Since when the app has had neither the microphone nor its sound open.
    private var leftSince: Date?
    private var lastSound: Date
    /// The question shown, and since when.
    public private(set) var asking: Ask?
    private var askedAt: Date?
    /// Keep recording on "the call seems to be over": not asked again until the app takes the microphone again.
    private var heldMuted = false
    /// Keep recording on "quiet for a while": not asked again until sound returns.
    private var heldSilence = false
    private var stopped = false

    public init(recordsApp: Bool, at start: Date) {
        self.recordsApp = recordsApp
        lastSound = start
    }

    public mutating func update(_ read: Read, at now: Date) -> Action? {
        guard !stopped else { return nil }
        let sound = !read.paused && (read.othersSound || read.meSpeech)
        // A pause is no silence: nothing is heard because nothing records.
        if read.paused || sound || read.sideDown { lastSound = now }
        if recordsApp, let input = read.appInput {
            if input {
                armed = true
                micGoneSince = nil
                heldMuted = false
            } else if armed, micGoneSince == nil {
                micGoneSince = now
            }
            if !input, read.appOutput == false {
                if armed, leftSince == nil { leftSince = now }
            } else {
                leftSince = nil
            }
        } else if recordsApp {
            // A failed read: the countdowns start again with the next read that succeeds; a question shown stays.
            leftSince = nil
            if asking == nil { micGoneSince = nil }
        }
        if heldSilence, sound { heldSilence = false }

        // The app left the call, also while paused (AC8), asked or held.
        if let leftSince, now.timeIntervalSince(leftSince) >= Self.grace { return stop(.callEnded) }
        if let asking, let askedAt {
            let changed = asking == .muted ? micGoneSince == nil : sound
            if changed {
                self.asking = nil
                self.askedAt = nil
                return .withdraw
            }
            // The time to answer runs only while silence means something: not while paused, not while the others are heard
            // (a muted listener in a running call), and in an app meeting only once the app's sound was ever heard.
            if read.paused || read.sideDown || read.othersSound || (recordsApp && !read.othersAudible) {
                self.askedAt = now
                return nil
            }
            if now.timeIntervalSince(askedAt) >= Self.answerTime { return stop(.unanswered) }
            return nil
        }
        if let micGoneSince, now.timeIntervalSince(micGoneSince) >= Self.grace, !heldMuted, !read.paused {
            return ask(.muted, at: now)
        }
        if !heldSilence, !read.paused, armed || !recordsApp, now.timeIntervalSince(lastSound) >= Self.silence {
            return ask(.silence, at: now)
        }
        return nil
    }

    /// Keep recording: the question goes, and comes again only when its signal changes.
    public mutating func keep() {
        switch asking {
        case .muted: heldMuted = true
        case .silence: heldSilence = true
        case nil: return
        }
        asking = nil
        askedAt = nil
    }

    private mutating func ask(_ kind: Ask, at now: Date) -> Action {
        asking = kind
        askedAt = now
        return .ask(kind)
    }

    private mutating func stop(_ reason: Reason) -> Action {
        stopped = true
        asking = nil
        askedAt = nil
        return .stop(reason)
    }
}
