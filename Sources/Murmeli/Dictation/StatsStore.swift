import Foundation
import MurmeliKit

/// Keeps the dictation statistics in `UserDefaults`. Only counts are stored, never text.
@MainActor
final class StatsStore: ObservableObject {
    private static let key = "stats"
    private let defaults: UserDefaults

    @Published private(set) var stats: DictationStats

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        stats = defaults.data(forKey: Self.key)
            .flatMap { try? JSONDecoder().decode(DictationStats.self, from: $0) } ?? DictationStats()
    }

    func record(text: String, speakingSeconds: Double) {
        stats.record(text: text, speakingSeconds: speakingSeconds)
        save()
    }

    func reset() {
        stats = DictationStats()
        save()
    }

    /// Only for `render-previews`.
    func showForPreview(_ stats: DictationStats) {
        self.stats = stats
    }

    private func save() {
        if let data = try? JSONEncoder().encode(stats) { defaults.set(data, forKey: Self.key) }
    }
}
