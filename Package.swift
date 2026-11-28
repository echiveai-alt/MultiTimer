// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "MultiTimer",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "MultiTimer", targets: ["MultiTimerApp"])],
    targets: [
        .target(name: "TimerCore"),
        .executableTarget(
            name: "MultiTimerApp",
            dependencies: ["TimerCore"],
            resources: [.process("Resources")]
        ),
        .testTarget(name: "TimerCoreTests", dependencies: ["TimerCore"])
    ],
    swiftLanguageModes: [.v6]
)
