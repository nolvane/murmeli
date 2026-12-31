import Foundation
import Testing
@testable import MurmeliKit

@Suite("The app a meeting records (#311, D-164)")
struct MeetingAppPickTests {
    let call = CallDetector.Activity(input: true, output: true)
    let sound = CallDetector.Activity(input: false, output: true)
    let listens = CallDetector.Activity(input: true, output: false)
    let none = CallDetector.Activity(input: false, output: false)
    let start = Date(timeIntervalSince1970: 1_000_000)

    func pick(_ apps: [String: CallDetector.Activity], web: CallDetector.Activity? = nil, front: String? = nil,
              since: [String: Date] = [:]) -> String? {
        MeetingAppPick.app(in: apps, web: web ?? none, front: front, since: since, own: "app.murmeli")
    }

    @Test("The one app in a call, also while a player runs or is in front")
    func oneCall() {
        #expect(pick(["calls": call, "player": sound]) == "calls")
        #expect(pick(["calls": call, "player": sound], front: "player") == "calls")
        #expect(pick(["calls": call], web: call) == "calls")
    }

    @Test("Of several calls the one in front, else the longest, else by bundle ID")
    func severalCalls() {
        let two = ["a": call, "b": call]
        let since = ["a": start.addingTimeInterval(60), "b": start]
        #expect(pick(two, front: "a", since: since) == "a")
        #expect(pick(two, front: "notes", since: since) == "b")
        #expect(pick(two, since: ["b": start]) == "b")
        #expect(pick(two) == "a")
    }

    @Test("Without a call the app that plays sound, if it is in front or the only one")
    func soundOnly() {
        #expect(pick(["webinar": sound]) == "webinar")
        #expect(pick(["webinar": sound, "player": sound], front: "webinar") == "webinar")
        #expect(pick(["webinar": sound, "player": sound], front: "notes") == nil)
        #expect(pick(["webinar": sound, "player": sound]) == nil)
    }

    @Test("A call in Safari never makes another app the one recorded, nor does sound from Safari")
    func safari() {
        #expect(pick(["player": sound], web: call) == nil)
        #expect(pick(["player": sound], web: call, front: "player") == nil)
        #expect(pick(["player": sound], web: sound) == nil)
        #expect(pick(["webinar": sound], web: sound, front: "webinar") == "webinar")
    }

    @Test("Nothing, an app that only listens, and Murmeli itself leave only the microphone")
    func microphoneOnly() {
        #expect(pick([:]) == nil)
        #expect(pick(["recorder": listens], front: "recorder") == nil)
        #expect(pick(["app.murmeli": call]) == nil)
        #expect(pick(["app.murmeli": sound], front: "app.murmeli") == nil)
    }

    @Test("WebKit's shared processes are read together, and nothing else is")
    func web() {
        let web = CallDetector.webActivity(of: [
            (bundleID: "com.apple.WebKit.GPU", input: true, output: false),
            (bundleID: "com.apple.WebKit.WebContent", input: false, output: true),
            (bundleID: "com.example.calls", input: true, output: true),
        ])
        #expect(web == call)
        #expect(CallDetector.webActivity(of: [(bundleID: "com.example.calls", input: true, output: true)]) == none)
    }
}
