import MurmeliKit
import Testing

@Suite("The waveforms' level (#274)")
struct AudioLevelTests {
    @Test("Silence is 0, -12 dBFS and louder is 1, -55 dBFS is the floor, in between it rises")
    func mapping() {
        #expect(AudioLevel.level(of: [Float]()) == 0)
        #expect(AudioLevel.level(of: [Float](repeating: 0, count: 100)) == 0)
        #expect(AudioLevel.level(of: [Float](repeating: 0.5, count: 100)) == 1)
        let floor = AudioLevel.level(of: [Float](repeating: 0.0017, count: 100))
        #expect(floor < 0.02)
        let quiet = AudioLevel.level(of: [Float](repeating: 0.01, count: 100))
        let louder = AudioLevel.level(of: [Float](repeating: 0.05, count: 100))
        #expect(quiet > 0.2 && quiet < louder && louder < 1)
    }
}
