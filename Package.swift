// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "AgentGauge",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "AgentGauge", path: "Sources/AgentGauge"),
        .testTarget(name: "AgentGaugeTests", dependencies: ["AgentGauge"], path: "Tests/AgentGaugeTests"),
    ]
)
