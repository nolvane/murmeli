import Foundation

/// Which version of a speech model FluidAudio downloads (D-153): a fixed commit, so a file changed on the server never reaches an
/// installed Murmeli untested.
public enum ModelRevision {
    /// FluidAudio's note in a model's folder of the version it came from.
    public static let marker = ".fluidaudio-revision"

    /// - Returns: the fixed version for a model that isn't there yet; a model that is there keeps the one it has, so an update
    ///   downloads nothing again and works offline. One from before has no note and counts as `main`.
    public static func revision(pinned: String, folderExists: Bool, marker: String?) -> String {
        guard folderExists else { return pinned }
        let noted = marker?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return noted.isEmpty ? "main" : noted
    }

    /// The same for a model's folder.
    public static func revision(pinned: String, in folder: URL) -> String {
        revision(pinned: pinned, folderExists: FileManager.default.fileExists(atPath: folder.path),
                 marker: try? String(contentsOf: folder.appendingPathComponent(marker), encoding: .utf8))
    }
}
