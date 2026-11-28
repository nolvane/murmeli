// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Murmeli",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "Murmeli", targets: ["Murmeli"])
    ],
    dependencies: [
        // ASR only: `traits: []` drops FluidAudio's TTS, diarization and text-normalization engines.
        .package(url: "https://github.com/FluidInference/FluidAudio.git", from: "0.18.4", traits: []),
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
            ],
            path: "Sources/Murmeli",
            linkerSettings: [
                .linkedFramework("Carbon"),
                .linkedFramework("ServiceManagement"),
                // Sparkle.framework sits in Murmeli.app/Contents/Frameworks.
                .unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"]),
            ]
        ),
        .testTarget(
            name: "MurmeliKitTests",
            dependencies: ["MurmeliKit"],
            path: "Tests/MurmeliKitTests"
        ),
    ],
    swiftLanguageModes: [.v5]
)
