// swift-tools-version: 6.3
import PackageDescription
let package = Package(
    name: "VoiceEngine",
    platforms: [.macOS(.v14)],
    dependencies: [
        .package(url: "https://github.com/ml-explore/mlx-swift.git", .upToNextMajor(from: "0.33.0")),
        .package(url: "https://github.com/Neywa-Labs/mlx-audio-swift.git", revision: "ea001a1087a813abd1d73d7267fb9f807bddb319")
    ],
    targets: [
        .executableTarget(name: "VoiceEngine", dependencies: [
            .product(name: "MLX", package: "mlx-swift"),
            .product(name: "MLXAudioTTS", package: "mlx-audio-swift"),
            .product(name: "MLXAudioCore", package: "mlx-audio-swift")
        ])
    ], swiftLanguageModes: [.v5]
)
