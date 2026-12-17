// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "TapHelm",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "TapHelmCore"),
        .executableTarget(name: "TapHelm", dependencies: ["TapHelmCore"]),
        .executableTarget(name: "Replay", dependencies: ["TapHelmCore"], path: "Tests/TapHelmCoreTests")
    ]
)
