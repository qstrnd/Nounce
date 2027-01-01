// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "SpeechCore",
    platforms: [.macOS(.v15), .iOS(.v18)],
    products: [.library(name: "SpeechCore", targets: ["SpeechCore"])],
    targets: [
        .target(name: "SpeechCore"),
        .testTarget(name: "SpeechCoreTests", dependencies: ["SpeechCore"]),
    ]
)
