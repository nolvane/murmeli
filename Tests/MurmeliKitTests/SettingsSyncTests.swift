import Foundation
import MurmeliKit
import Testing

@Suite("Settings synced between Macs through a folder (#121, D-80)")
struct SettingsSyncTests {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    private func at(_ seconds: Double) -> Date { t0.addingTimeInterval(seconds) }

    @Test("Two different settings changed on two Macs both survive; one changed on both keeps the newer (AC7)")
    func values() {
        var a = SyncFile(device: "A"), b = SyncFile(device: "B")
        a.set("playSounds", "false", at: at(10))
        b.set("livePreview", "false", at: at(20))
        a.set("typingWordsPerMinute", "50", at: at(30))
        b.set("typingWordsPerMinute", "70", at: at(40))
        let merged = SettingsSync.merge([a, b])
        #expect(merged.values["playSounds"]?.value == "false")
        #expect(merged.values["livePreview"]?.value == "false")
        #expect(merged.values["typingWordsPerMinute"]?.value == "70")
    }

    @Test("Rules added on each Mac are on both; a rule removed on one does not come back (AC8)")
    func entries() {
        var a = SyncFile(device: "A"), b = SyncFile(device: "B")
        a.setEntry("appRules", id: "com.apple.mail", "{\"style\":\"formal\"}", at: at(10))
        b.setEntry("appRules", id: "com.tinyspeck.slackmacgap", "{\"style\":\"casual\"}", at: at(11))
        b.setEntry("appRules", id: "com.apple.mail", "{\"style\":\"formal\"}", at: at(10))
        b.removeEntry("appRules", id: "com.apple.mail", at: at(50))
        let merged = SettingsSync.merge([a, b])
        let live = merged.liveEntries("appRules")
        #expect(live.keys.sorted() == ["com.tinyspeck.slackmacgap"])
        // A rule added again later than its removal is back.
        a.setEntry("appRules", id: "com.apple.mail", "{\"style\":\"casual\"}", at: at(60))
        #expect(SettingsSync.merge([a, b]).liveEntries("appRules")["com.apple.mail"] == "{\"style\":\"casual\"}")
    }

    @Test("A setting or entry this version doesn't know is kept and passed on (AC10)")
    func unknown() throws {
        var newer = SyncFile(device: "N")
        newer.set("futureSetting", "\"on\"", at: at(5))
        newer.setEntry("appRules", id: "x", "{\"style\":\"future\"}", at: at(5))
        let data = try SettingsSync.encode(newer)
        let read = try #require(SettingsSync.decode(data))
        let merged = SettingsSync.merge([read, SyncFile(device: "O")])
        #expect(merged.values["futureSetting"]?.value == "\"on\"")
        #expect(merged.liveEntries("appRules")["x"] == "{\"style\":\"future\"}")
    }

    @Test("A damaged, half-written or empty file is ignored, never read as empty settings (AC12)")
    func damaged() throws {
        #expect(SettingsSync.decode(Data("{\"format\":1,\"device\":\"A\",\"val".utf8)) == nil)
        #expect(SettingsSync.decode(Data()) == nil)
        #expect(SettingsSync.decode(Data("[]".utf8)) == nil)
        // A much newer format is left alone.
        #expect(SettingsSync.decode(Data("{\"format\":2,\"device\":\"A\",\"values\":{},\"entries\":{}}".utf8)) == nil)
        var file = SyncFile(device: "A")
        file.set("playSounds", "true", at: at(1))
        #expect(SettingsSync.decode(try SettingsSync.encode(file)) == file)
    }

    @Test("Each Mac has its own file with a random ID; only those files are read")
    func names() {
        #expect(SettingsSync.fileName(device: "4F1C") == "Murmeli Settings 4F1C.json")
        #expect(SettingsSync.device(fromFileName: "Murmeli Settings 4F1C.json") == "4F1C")
        #expect(SettingsSync.device(fromFileName: "Murmeli Settings 4F1C (1).json") == nil)
        #expect(SettingsSync.device(fromFileName: "Dictionary.txt") == nil)
    }

    @Test("What a Mac takes from the others: only values newer than its own")
    func incoming() {
        var mine = SyncFile(device: "A"), other = SyncFile(device: "B")
        mine.set("playSounds", "true", at: at(30))
        other.set("playSounds", "false", at: at(20))
        other.set("livePreview", "false", at: at(25))
        let changes = SettingsSync.incoming(mine: mine, others: [other])
        #expect(changes.values.keys.sorted() == ["livePreview"])
    }

    @Test("A copy the sync tool kept of the dictionary is found by its name (AC15)")
    func conflictCopies() {
        let names = ["Dictionary.txt", "Dictionary 2.txt", "Dictionary (Conflicted copy 2026-12-11).txt",
                     "Dictionary (1).txt", "Dictionary.sync-conflict-20261211-101500-ABC.txt", "Notes.txt",
                     "Dictionary.txt.icloud", "Dictionary Notes.txt", "Dictionary-old.txt", "Dictionary_backup.txt",
                     "Dictionary 2026.txt"]
        #expect(SettingsSync.dictionaryCopies(in: names) == [
            "Dictionary (1).txt", "Dictionary (Conflicted copy 2026-12-11).txt", "Dictionary 2.txt",
            "Dictionary.sync-conflict-20261211-101500-ABC.txt",
        ])
    }

    @Test("Two changes in the same second keep their order through the file")
    func fractions() throws {
        // In whole seconds this is a tie, which the larger ID "Z" would win.
        var a = SyncFile(device: "Z"), b = SyncFile(device: "A")
        a.set("speed", "66", at: at(0.2))
        b.set("speed", "55", at: at(0.7))
        let read = try [a, b].map { try #require(SettingsSync.decode(SettingsSync.encode($0))) }
        #expect(SettingsSync.merge(read).values["speed"]?.value == "55")
    }
}
