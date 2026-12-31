import Foundation
import Testing
@testable import MurmeliKit

@Suite("Call detector (#226, D-119)")
struct CallDetectorTests {
    let start = Date(timeIntervalSince1970: 1_000_000)
    let both = CallDetector.Activity(input: true, output: true)
    let inputOnly = CallDetector.Activity(input: true, output: false)
    let silent = CallDetector.Activity(input: false, output: true)

    /// Feeds the same apps every two seconds, as the watcher does, and returns what the detector said each time.
    func feed(_ detector: inout CallDetector, _ apps: [String: CallDetector.Activity], from: TimeInterval, to: TimeInterval,
              busy: Bool = false, camera: Bool = false) -> [CallDetector.Action?] {
        stride(from: from, through: to, by: 2).map {
            detector.update(apps, at: start.addingTimeInterval($0), busy: busy, camera: camera)
        }
    }

    /// A detector that knows the stand-in meeting apps.
    func detector(own: String? = nil) -> CallDetector {
        CallDetector(own: own, meetingApps: ["com.example.calls", "com.example.a", "com.example.b"])
    }

    @Test("An app with the microphone and sound for four seconds is offered once")
    func offer() {
        var detector = detector(own: "app.murmeli")
        let said = feed(&detector, ["com.example.calls": both], from: 0, to: 10)
        #expect(said == [nil, nil, .offer("com.example.calls"), nil, nil, nil])
    }

    @Test("The offer withdraws when the app lets go of the microphone, after two quiet polls")
    func withdraw() {
        var detector = detector()
        _ = feed(&detector, ["com.example.calls": both], from: 0, to: 4)
        #expect(feed(&detector, ["com.example.calls": silent], from: 6, to: 6) == [nil])
        #expect(feed(&detector, ["com.example.calls": silent], from: 8, to: 8) == [.withdraw])
    }

    @Test("A short drop of the microphone, as when the device changes, neither withdraws nor offers again")
    func shortDrop() {
        var detector = detector()
        _ = feed(&detector, ["com.example.calls": both], from: 0, to: 4)
        detector.answered()
        let said = feed(&detector, ["com.example.calls": silent], from: 6, to: 6)
            + feed(&detector, ["com.example.calls": both], from: 8, to: 30)
        #expect(said.allSatisfy { $0 == nil })
    }

    @Test("After Cancel or a recording, the same call isn't offered again; the next one is")
    func held() {
        var detector = detector()
        _ = feed(&detector, ["com.example.calls": both], from: 0, to: 4)
        detector.answered()
        #expect(feed(&detector, ["com.example.calls": both], from: 6, to: 60).allSatisfy { $0 == nil })
        // The call ends: the app lets go of the microphone; then the next call.
        _ = feed(&detector, [:], from: 62, to: 66)
        let next = feed(&detector, ["com.example.calls": both], from: 68, to: 74)
        #expect(next.contains(.offer("com.example.calls")))
    }

    @Test("Nothing is offered while Murmeli is busy, and a call already running is offered once it isn't")
    func busy() {
        var detector = detector()
        #expect(feed(&detector, ["com.example.calls": both], from: 0, to: 20, busy: true).allSatisfy { $0 == nil })
        #expect(feed(&detector, ["com.example.calls": both], from: 22, to: 22) == [.offer("com.example.calls")])
    }

    @Test("Murmeli's own microphone, an app that only listens, and a short voice message never count")
    func notACall() {
        var detector = detector(own: "app.murmeli")
        #expect(feed(&detector, ["app.murmeli": both], from: 0, to: 20).allSatisfy { $0 == nil })
        #expect(feed(&detector, ["com.example.recorder": inputOnly], from: 22, to: 40).allSatisfy { $0 == nil })
        let voiceMessage = feed(&detector, ["com.example.chat": both], from: 42, to: 44)
            + feed(&detector, [:], from: 46, to: 60)
        #expect(voiceMessage.allSatisfy { $0 == nil })
    }

    @Test("One offer at a time; answering it covers every call going on, and a later call is offered")
    func oneAtATime() {
        var detector = detector()
        let said = feed(&detector, ["com.example.a": both, "com.example.b": both], from: 0, to: 20)
        #expect(said.compactMap { $0 } == [.offer("com.example.a")])
        detector.answered()
        #expect(feed(&detector, ["com.example.a": both, "com.example.b": both], from: 22, to: 40).allSatisfy { $0 == nil })
        _ = feed(&detector, ["com.example.a": both], from: 42, to: 46)
        #expect(feed(&detector, ["com.example.a": both, "com.example.b": both], from: 48, to: 54).contains(.offer("com.example.b")))
    }

    // MARK: - Voice chats and the camera (#310, D-163)

    @Test("A voice chat in an app that isn't a meeting app is never offered with the camera off")
    func voiceChat() {
        var detector = detector()
        #expect(feed(&detector, ["com.example.assistant": both, "com.example.browser": both], from: 0, to: 60).allSatisfy { $0 == nil })
    }

    @Test("Another app with both streams open brings nothing right after a dictation")
    func afterDictation() {
        var detector = detector()
        #expect(feed(&detector, ["com.example.assistant": both], from: 0, to: 20, busy: true).allSatisfy { $0 == nil })
        #expect(feed(&detector, ["com.example.assistant": both], from: 22, to: 40).allSatisfy { $0 == nil })
    }

    @Test("Any app is offered with a camera on")
    func camera() {
        var detector = detector()
        let said = feed(&detector, ["com.example.browser": both], from: 0, to: 6, camera: true)
        #expect(said == [nil, nil, .offer("com.example.browser"), nil])
    }

    @Test("A camera switched on later brings the offer then; switched off again, it takes nothing away")
    func cameraLater() {
        var detector = detector()
        #expect(feed(&detector, ["com.example.browser": both], from: 0, to: 20).allSatisfy { $0 == nil })
        #expect(feed(&detector, ["com.example.browser": both], from: 22, to: 22, camera: true) == [.offer("com.example.browser")])
        #expect(feed(&detector, ["com.example.browser": both], from: 24, to: 40).allSatisfy { $0 == nil })
        #expect(detector.offered == "com.example.browser")
    }

    @Test("A camera switched on after Cancel doesn't bring the same call back; the next call is offered")
    func cameraAfterCancel() {
        var detector = detector()
        _ = feed(&detector, ["com.example.browser": both], from: 0, to: 6, camera: true)
        detector.answered()
        #expect(feed(&detector, ["com.example.browser": both], from: 8, to: 20).allSatisfy { $0 == nil })
        #expect(feed(&detector, ["com.example.browser": both], from: 22, to: 40, camera: true).allSatisfy { $0 == nil })
        _ = feed(&detector, [:], from: 42, to: 46)
        #expect(feed(&detector, ["com.example.browser": both], from: 48, to: 54, camera: true).contains(.offer("com.example.browser")))
    }

    @Test("The camera is asked only for an app that isn't a known meeting app and has both streams")
    func needsCamera() {
        let known: Set = ["com.example.calls"]
        func needs(_ apps: [String: CallDetector.Activity]) -> Bool {
            CallDetector.needsCamera(apps, own: "app.murmeli", meetingApps: known)
        }
        #expect(needs(["com.example.browser": both]))
        #expect(!needs(["com.example.calls": both, "app.murmeli": both, "com.example.recorder": inputOnly, "com.example.player": silent]))
        #expect(!needs([:]))
    }

    @Test("The known meeting apps hold no browser")
    func knownApps() {
        for browser in ["com.apple.Safari", "com.google.Chrome", "org.mozilla.firefox", "com.microsoft.edgemac", "com.brave.Browser"] {
            #expect(!MeetingApps.known.contains { MeetingApps.belongs(processBundleID: browser, to: $0) })
        }
        #expect(!MeetingApps.known.isEmpty)
    }

    @Test("A helper process counts for its app, the longest match; WebKit's shared processes and unknown ones for none")
    func mapping() {
        let activity = CallDetector.activity(of: [
            (bundleID: "com.example.calls.helper.audio", input: true, output: false),
            (bundleID: "com.example.calls", input: false, output: true),
            (bundleID: "com.example.callsuite", input: true, output: true),
            (bundleID: "com.apple.WebKit.GPU", input: true, output: true),
            (bundleID: "com.example.idle", input: false, output: false),
        ], apps: ["com.example", "com.example.calls", "com.apple.Safari", "com.example.idle"])
        // "com.example.callsuite" is no helper of "com.example.calls", but of "com.example".
        #expect(activity == ["com.example.calls": CallDetector.Activity(input: true, output: true),
                             "com.example": CallDetector.Activity(input: true, output: true)])
    }
}
