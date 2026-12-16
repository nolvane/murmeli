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
              busy: Bool = false) -> [CallDetector.Action?] {
        stride(from: from, through: to, by: 2).map { detector.update(apps, at: start.addingTimeInterval($0), busy: busy) }
    }

    @Test("An app with the microphone and sound for four seconds is offered once")
    func offer() {
        var detector = CallDetector(own: "app.murmeli")
        let said = feed(&detector, ["com.example.calls": both], from: 0, to: 10)
        #expect(said == [nil, nil, .offer("com.example.calls"), nil, nil, nil])
    }

    @Test("The offer withdraws when the app lets go of the microphone, after two quiet polls")
    func withdraw() {
        var detector = CallDetector(own: nil)
        _ = feed(&detector, ["com.example.calls": both], from: 0, to: 4)
        #expect(feed(&detector, ["com.example.calls": silent], from: 6, to: 6) == [nil])
        #expect(feed(&detector, ["com.example.calls": silent], from: 8, to: 8) == [.withdraw])
    }

    @Test("A short drop of the microphone, as when the device changes, neither withdraws nor offers again")
    func shortDrop() {
        var detector = CallDetector(own: nil)
        _ = feed(&detector, ["com.example.calls": both], from: 0, to: 4)
        detector.answered()
        let said = feed(&detector, ["com.example.calls": silent], from: 6, to: 6)
            + feed(&detector, ["com.example.calls": both], from: 8, to: 30)
        #expect(said.allSatisfy { $0 == nil })
    }

    @Test("After Cancel or a recording, the same call isn't offered again; the next one is")
    func held() {
        var detector = CallDetector(own: nil)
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
        var detector = CallDetector(own: nil)
        #expect(feed(&detector, ["com.example.calls": both], from: 0, to: 20, busy: true).allSatisfy { $0 == nil })
        #expect(feed(&detector, ["com.example.calls": both], from: 22, to: 22) == [.offer("com.example.calls")])
    }

    @Test("Murmeli's own microphone, an app that only listens, and a short voice message never count")
    func notACall() {
        var detector = CallDetector(own: "app.murmeli")
        #expect(feed(&detector, ["app.murmeli": both], from: 0, to: 20).allSatisfy { $0 == nil })
        #expect(feed(&detector, ["com.example.recorder": inputOnly], from: 22, to: 40).allSatisfy { $0 == nil })
        let voiceMessage = feed(&detector, ["com.example.chat": both], from: 42, to: 44)
            + feed(&detector, [:], from: 46, to: 60)
        #expect(voiceMessage.allSatisfy { $0 == nil })
    }

    @Test("One offer at a time; answering it covers every call going on, and a later call is offered")
    func oneAtATime() {
        var detector = CallDetector(own: nil)
        let said = feed(&detector, ["com.example.a": both, "com.example.b": both], from: 0, to: 20)
        #expect(said.compactMap { $0 } == [.offer("com.example.a")])
        detector.answered()
        #expect(feed(&detector, ["com.example.a": both, "com.example.b": both], from: 22, to: 40).allSatisfy { $0 == nil })
        _ = feed(&detector, ["com.example.a": both], from: 42, to: 46)
        #expect(feed(&detector, ["com.example.a": both, "com.example.b": both], from: 48, to: 54).contains(.offer("com.example.b")))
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
