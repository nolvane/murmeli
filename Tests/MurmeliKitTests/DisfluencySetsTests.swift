import Foundation
import Testing
@testable import MurmeliKit

/// The tuning and held-out sets of the disfluency rules (#123, D-66) against their recorded baseline: every must-keep
/// case stays as said, and no set and language gets fewer cases right. Prints every case whose result changed since
/// the baseline. `scripts/test-disfluencies.sh --record` writes a new baseline, only when nothing got worse.
@Suite("Disfluency sets (#123)", .timeLimit(.minutes(1)))
struct DisfluencySetsTests {

    struct Case: Codable {
        let id: String
        let language: String
        let text: String
        let expected: String
    }

    struct Baseline: Codable {
        var scores: [String: [String: Int]]
        var results: [String: String]
    }

    static let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().appendingPathComponent("scripts/disfluencies")
    static let sets = ["tuning", "heldout"]
    static let languages = ["en", "de", "fr", "it", "es"]

    @Test("No must-keep case changes and no set gets fewer cases right than the baseline")
    func againstBaseline() throws {
        var scores: [String: [String: Int]] = [:]
        var results: [String: String] = [:]
        var keepBroken: [String] = []
        for set in Self.sets {
            let cases = try JSONDecoder().decode([Case].self,
                                                 from: Data(contentsOf: Self.folder.appendingPathComponent("\(set).json")))
            for language in Self.languages {
                let mine = cases.filter { $0.language == language }
                #expect(mine.count >= 20, "\(set) \(language): \(mine.count) cases, at least 20")
                #expect(mine.filter { $0.text == $0.expected }.count * 3 >= mine.count,
                        "\(set) \(language): under a third must-keep")
            }
            for item in cases {
                let output = Disfluencies.clean(item.text)
                results[item.id] = output
                if output == item.expected {
                    scores[set, default: [:]][item.language, default: 0] += 1
                } else if set == "tuning" {
                    // Only the tuning set's misses are shown; the held-out set's stay unseen while rules are tuned.
                    print("miss \(item.id): \(output)  |  expected: \(item.expected)")
                }
                if item.text == item.expected, output != item.text { keepBroken.append("\(item.id): \(output)") }
            }
        }
        let baselineURL = Self.folder.appendingPathComponent("baseline.json")
        let baseline = try? JSONDecoder().decode(Baseline.self, from: Data(contentsOf: baselineURL))
        var worse: [String] = keepBroken.map { "must-keep changed: \($0)" }
        for set in Self.sets {
            for language in Self.languages {
                let now = scores[set]?[language] ?? 0
                let then = baseline?.scores[set]?[language]
                print("\(set) \(language): \(now) right" + (then.map { ", baseline \($0)" } ?? ""))
                if let then, now < then { worse.append("\(set) \(language): \(now) right, baseline \(then)") }
            }
        }
        for (id, output) in results.sorted(by: { $0.key < $1.key }) where baseline?.results[id] != output {
            print("changed \(id): \(baseline?.results[id] ?? "(new)") → \(output)")
        }
        if ProcessInfo.processInfo.environment["MURMELI_RECORD_DISFLUENCIES"] == "1" {
            #expect(worse.isEmpty, "not recorded, worse: \(worse)")
            if worse.isEmpty {
                let encoder = JSONEncoder()
                encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
                try encoder.encode(Baseline(scores: scores, results: results)).write(to: baselineURL)
                print("Baseline recorded")
            }
            return
        }
        #expect(baseline != nil, "no baseline: record one with scripts/test-disfluencies.sh --record")
        #expect(worse.isEmpty, "\(worse)")
    }
}
