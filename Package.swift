// swift-tools-version: 6.2
import PackageDescription

// The command-line tools and UI checks (D-154): only with MURMELI_TOOLS=1, so any build without it is the app people install.
let tools: [SwiftSetting] = Context.environment["MURMELI_TOOLS"] == "1" ? [.define("MURMELI_TOOLS")] : []

let package = Package(
    name: "Murmeli",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "Murmeli", targets: ["Murmeli"])
    ],
    dependencies: [
        // ASR and speaker separation for meetings (#112, D-83): `traits: ["Diarizer"]` drops FluidAudio's TTS and
        // text-normalization engines.
        .package(url: "https://github.com/FluidInference/FluidAudio.git", from: "0.18.4", traits: ["Diarizer"]),
        // Updates for the signed release builds (MIT).
        .package(url: "https://github.com/sparkle-project/Sparkle", from: "2.10.1"),
    ],
    targets: [
        // Pure logic (dictionary, text clean-up, shortcut model) so it can be unit tested without models.
        .target(
            name: "MurmeliKit",
            path: "Sources/MurmeliKit"
        ),
        .executableTarget(
            name: "Murmeli",
            dependencies: [
                "MurmeliKit",
                .product(name: "FluidAudio", package: "FluidAudio"),
                .product(name: "Sparkle", package: "Sparkle"),
                "llama",
            ],
            path: "Sources/Murmeli",
            swiftSettings: tools,
            linkerSettings: [
                .linkedFramework("Carbon"),
                .linkedFramework("ServiceManagement"),
                // Sparkle.framework and llama.framework sit in Murmeli.app/Contents/Frameworks.
                .unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"]),
            ]
        ),
        // llama.cpp (MIT) for rewriting by app (#38, D-30): its prebuilt framework, so `swift build` needs no
        // Xcode or Metal Toolchain (D-6, D-29). Embedded in Murmeli.app/Contents/Frameworks.
        .binaryTarget(
            name: "llama",
            url: "https://github.com/ggml-org/llama.cpp/releases/download/b12992/llama-b12992-xcframework.zip",
            checksum: "ed81e30bf3737934162e366d50ad5e09eba5e589eccd5a77de7bd615045d6e2e"
        ),
        .testTarget(
            name: "MurmeliKitTests",
            dependencies: ["MurmeliKit"],
            path: "Tests/MurmeliKitTests"
        ),
    ],
    swiftLanguageModes: [.v5]
)
