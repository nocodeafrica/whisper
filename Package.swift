// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "FlowVoice",
    platforms: [
        .macOS("15.0")
    ],
    targets: [
        .executableTarget(
            name: "FlowVoice",
            path: "Sources/FlowVoice",
            exclude: ["Resources/Info.plist", "Resources/FlowVoice.entitlements", "Resources/AppIcon.icns"],
            resources: [.process("Resources/Fonts"), .copy("Resources/FluidSpeechMini")]
        ),
        .testTarget(
            name: "FlowVoiceTests",
            dependencies: ["FlowVoice"],
            path: "Tests/FlowVoiceTests"
        )
    ]
)
