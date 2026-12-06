import Foundation
import MurmeliKit
import Testing

@Suite struct MuteRuleTests {
    private let record = MuteRecord(deviceUID: "speakers")

    @Test func mutesAnOutputThatIsOnAndCanBeMuted() {
        #expect(MuteRule.shouldMute(isMuted: false, canMute: true))
    }

    @Test func leavesAnOutputThatIsAlreadyMuted() {
        // AC11: muted before the dictation, so no record is written and it stays muted afterwards.
        #expect(!MuteRule.shouldMute(isMuted: true, canMute: true))
    }

    @Test func leavesAnOutputThatCannotBeMuted() {
        // AC15: nothing is touched, the volume neither.
        #expect(!MuteRule.shouldMute(isMuted: false, canMute: false))
        #expect(!MuteRule.shouldMute(isMuted: nil, canMute: true))
    }

    @Test func unmutesWhatItMuted() {
        #expect(MuteRule.shouldUnmute(record: record, isMuted: true))
    }

    @Test func leavesAnOutputTheUserUnmutedMeanwhile() {
        // AC12: unmuted by hand during the dictation, it stays as the user set it.
        #expect(!MuteRule.shouldUnmute(record: record, isMuted: false))
    }

    @Test func doesNothingWithoutARecord() {
        // Nothing was muted by Murmeli (setting off, or muted before): the output is never changed.
        #expect(!MuteRule.shouldUnmute(record: nil, isMuted: true))
    }

    @Test func doesNothingWhenTheMutedDeviceIsGone() {
        #expect(!MuteRule.shouldUnmute(record: record, isMuted: nil))
    }

    @Test func recordSurvivesAQuit() throws {
        // AC13: the record is saved before muting and read back at the next start.
        let data = try JSONEncoder().encode(record)
        #expect(try JSONDecoder().decode(MuteRecord.self, from: data) == record)
    }
}
