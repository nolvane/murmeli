import CryptoKit
import Foundation

/// A model file Murmeli downloads itself (#38, D-30): where from, its size and its SHA-256.
public struct ModelFile: Equatable, Sendable {
    public let name: String
    public let url: URL
    public let size: Int64
    public let sha256: String

    public init(name: String, url: URL, size: Int64, sha256: String) {
        self.name = name
        self.url = url
        self.size = size
        self.sha256 = sha256
    }

    /// Qwen3.5 4B (Apache 2.0) at 4 bit, the file the model test used, pinned to one commit of its repository.
    public static let rewriting = ModelFile(
        name: "Qwen3.5-4B-Q4_K_M.gguf",
        url: URL(string: "https://huggingface.co/unsloth/Qwen3.5-4B-GGUF/resolve/"
                 + "e87f176479d0855a907a41277aca2f8ee7a09523/Qwen3.5-4B-Q4_K_M.gguf")!,
        size: 2_740_937_888,
        sha256: "00fe7986ff5f6b463e62455821146049db6f9313603938a70800d1fb69ef11a4")

    public enum Problem: Error, Equatable {
        case missing
        case wrongSize
        case wrongChecksum
    }

    /// Quick check at launch: there, and the right size.
    public func isInPlace(at url: URL) -> Bool {
        let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
        return (attributes?[.size] as? NSNumber)?.int64Value == size
    }

    /// Full check after a download: the size and the SHA-256. Reads the file in pieces (a few seconds for 2.7 GB).
    public func verify(_ url: URL) throws {
        guard FileManager.default.fileExists(atPath: url.path) else { throw Problem.missing }
        guard isInPlace(at: url) else { throw Problem.wrongSize }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        while let chunk = try handle.read(upToCount: 8 << 20), !chunk.isEmpty {
            hasher.update(data: chunk)
        }
        let digest = hasher.finalize().map { String(format: "%02x", $0) }.joined()
        guard digest == sha256 else { throw Problem.wrongChecksum }
    }
}
