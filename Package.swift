// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "FlowVoice",
    platforms: [
        .macOS(.v14)
    ],
    dependencies: [
        .package(url: "https://github.com/argmaxinc/WhisperKit", from: "0.9.0")
    ],
    targets: [
        .executableTarget(
            name: "FlowVoice",
            dependencies: [
                .product(name: "WhisperKit", package: "WhisperKit")
            ],
            path: "Sources/FlowVoice"
        ),
        .testTarget(
            name: "FlowVoiceTests",
            dependencies: ["FlowVoice"],
            path: "Tests/FlowVoiceTests"
        )
    ]
)
