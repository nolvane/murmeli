import Foundation
import os

enum Log {
    static let subsystem = Bundle.main.bundleIdentifier ?? "io.github.nolvane.murmeli"

    static let app = Logger(subsystem: subsystem, category: "app")
    static let audio = Logger(subsystem: subsystem, category: "audio")
    static let engine = Logger(subsystem: subsystem, category: "engine")
    static let hotkeys = Logger(subsystem: subsystem, category: "hotkeys")
    static let output = Logger(subsystem: subsystem, category: "output")
    static let statusItem = Logger(subsystem: subsystem, category: "statusItem")
}

enum AppInfo {
    static let name = "Murmeli"
    static let repositoryURL = URL(string: "https://github.com/nolvane/murmeli")!
    /// The README's explanation of how to use Murmeli (#17).
    static let howItWorksURL = URL(string: "https://github.com/nolvane/murmeli#use")!

    static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
    }

    /// `~/Library/Application Support/Murmeli`
    static var supportDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let url = base.appendingPathComponent(name, isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
}
