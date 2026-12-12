import Foundation

/// A list of words bundled with Murmeli that you can turn on in the main window's Dictionary (#110, D-68). A pack is
/// referenced from the dictionary file by one comment line, `# Murmeli pack: <id>`, never copied into it: older
/// versions read the line as a comment, it travels with the file to other Macs (D-25), and removing the pack removes
/// only that line. Pack words are boosted and spelled like the pack but are not your own words.
public struct VocabularyPack: Equatable, Sendable, Identifiable {
    public let id: String
    public let words: [String]

    public init(id: String, words: [String]) {
        self.id = id
        self.words = words
    }

    /// The packs in this version of Murmeli. Every word is checked by a test: at least 3 characters, its lowercase form
    /// no ordinary word in English, German, French, Italian or Spanish (so no "REST" or "API"), at most `maximumWords`.
    public static let bundled: [VocabularyPack] = [developer]

    public static let maximumWords = 1_000

    public static func bundled(id: String) -> VocabularyPack? {
        bundled.first { $0.id == id.lowercased() }
    }

    /// The comment line that turns a pack on.
    public static func line(for id: String) -> String { "\(linePrefix) \(id)" }

    static let linePrefix = "# Murmeli pack:"

    /// The pack id a line of the dictionary file turns on, lowercased, or nil: `# Murmeli pack: <id>`, in any case,
    /// with or without a space after `#`; the id ends at a space or a `#`.
    public static func id(fromLine rawLine: String) -> String? {
        let line = rawLine.trimmingCharacters(in: .whitespaces)
        guard line.hasPrefix("#") else { return nil }
        let rest = line.dropFirst().trimmingCharacters(in: .whitespaces)
        let keyword = "murmeli pack:"
        guard rest.lowercased().hasPrefix(keyword) else { return nil }
        let id = rest.dropFirst(keyword.count).trimmingCharacters(in: .whitespaces)
            .prefix { !$0.isWhitespace && $0 != "#" }.lowercased()
        return id.isEmpty ? nil : id
    }

    /// English terms of software development, written for Murmeli (not taken from another list).
    public static let developer = VocabularyPack(id: "developer", words: [
            "GitHub", "Kubernetes", "kubectl", "Dockerfile", "Podman", "Ansible", "PostgreSQL", "MongoDB", "Elasticsearch",
            "OpenSearch", "Kafka", "RabbitMQ", "GraphQL", "gRPC", "OAuth", "OpenID", "JWT", "TOML", "Node.js", "npm",
            "pnpm", "Webpack", "esbuild", "ESLint", "Next.js", "SvelteKit", "SwiftUI", "UIKit", "Xcode", "Kotlin",
            "Gradle", "PyPI", "Django", "FastAPI", "NumPy", "Jupyter", "Golang", "Haskell", "Laravel", "Symfony", "Debian",
            "macOS", "iOS", "iPadOS", "watchOS", "visionOS", "Homebrew", "TLS", "CDN", "SDK", "IDE", "WebSocket", "WebAssembly",
            "Wasm", "Nginx", "Cloudflare", "Vercel", "Netlify", "Heroku", "AWS", "GCP", "DynamoDB", "Supabase", "Sequelize",
            "OpenAPI", "Vitest", "pytest", "JUnit", "XCTest", "CocoaPods", "Carthage", "Fastlane", "TestFlight", "Grafana",
            "Datadog", "Kibana", "Jenkins", "CircleCI", "Dependabot", "monorepo", "microservice", "microservices",
            "fullstack", "DevOps", "transpiler", "changelog", "semver", "hotfix", "dotfiles", "Clojure", "OCaml", "TensorFlow",
            "PyTorch", "LangChain", "ONNX", "CUDA", "Vulkan", "WebGL", "WebGPU", "Tauri", "Xamarin", "Figma", "Turborepo",
            "Lerna", "Deno", "Hono", "NestJS", "Nuxt", "Gatsby", "Hugo", "Jekyll", "AsciiDoc", "UTF-8", "CSRF", "XSS",
            "OWASP", "SAML", "Keycloak", "Okta", "Istio", "Kustomize", "minikube", "containerd", "systemd", "webhook",
            "webhooks",
    ])
}
