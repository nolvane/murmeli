import Foundation
import MurmeliKit

/// Remembers how often you dictate in each language (counts only) in `UserDefaults`.
@MainActor
final class LanguageUsageStore: ObservableObject {
    private static let key = "languageUsage"
    private let defaults: UserDefaults

    @Published private(set) var usage: LanguageUsage

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        usage = defaults.data(forKey: Self.key)
            .flatMap { try? JSONDecoder().decode(LanguageUsage.self, from: $0) } ?? LanguageUsage()
    }

    func record(_ language: String) {
        usage.record(language)
        if let data = try? JSONEncoder().encode(usage) { defaults.set(data, forKey: Self.key) }
    }

    /// Only for `render-previews`.
    func showForPreview(_ usage: LanguageUsage) {
        self.usage = usage
    }
}
