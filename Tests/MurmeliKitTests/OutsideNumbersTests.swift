import Foundation
import MurmeliKit
import Testing

/// Numbers from outside, a web page's and another app's, never reach a sum they could overflow (D-154), and what Murmeli is
/// started with.
struct OutsideNumbersTests {
    private func candidates(_ links: String) -> [String] {
        WebsiteIcon.candidates(html: "<head>\(links)</head>", page: URL(string: "https://example.com/")!, ruleHost: "example.com").map(\.path)
    }

    @Test("An icon size no icon has counts as none", arguments: [
        "\(Int.max)x\(Int.max)", "\(Int.min)x1", "1x\(Int.min)", "-1x-1", "0x0", "10001x10001", "\(Int.max)0x5", "x", "48x", "axb",
    ])
    func iconSizes(size: String) {
        // After one with a good size, before one that is too small: where an icon without a size goes.
        for rel in ["icon", "apple-touch-icon"] {
            #expect(candidates(#"<link rel="\#(rel)" sizes="16x16" href="/small.png"><link rel="\#(rel)" sizes="\#(size)" href="/odd.png"><link rel="\#(rel)" sizes="64x64" href="/good.png">"#)
                    == ["/good.png", "/odd.png", "/small.png", "/favicon.ico"])
        }
    }

    @Test("Real sizes keep their order")
    func realSizes() {
        #expect(candidates(#"<link rel="icon" sizes="512x512" href="/a.png"><link rel="icon" sizes="48x48" href="/b.png"><link rel="icon" sizes="32x32 10000x10000" href="/c.png">"#)
                == ["/b.png", "/a.png", "/c.png", "/favicon.ico"])
    }

    @Test("A text field's cursor, selection and length are plausible or not told")
    func fieldPositions() {
        for (location, length) in [(0, 0), (12, 3), (1_000_000_000, 0)] { #expect(FieldPosition.isPlausible(location: location, length: length)) }
        for (location, length) in [(-1, 0), (0, -1), (1, Int.max), (Int.max, 0), (Int.min, 1)] {
            #expect(!FieldPosition.isPlausible(location: location, length: length))
        }
        #expect(!FieldPosition.isPlausible(Int.max))
        #expect(!FieldPosition.isPlausible(-1))
    }

    @Test("macOS's own options start the app, a word is a command")
    func launchArguments() {
        for start in [[], ["-AppleLanguages", "(de)"], ["-psn_0_12345"], ["--test-session", "/tmp/x"]] { #expect(!LaunchArguments.nameCommand(start)) }
        for command in [["transcribe", "a.wav"], ["demo", "check"], ["website-icon"], ["/tmp/a.wav"]] { #expect(LaunchArguments.nameCommand(command)) }
    }
}
