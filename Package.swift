// swift-tools-version:5.9
import PackageDescription

var targets: [Target] = [
    .target(name: "ESCore", path: "Sources/ESCore"),
    .executableTarget(name: "es-missions", dependencies: ["ESCore"], path: "Sources/es-missions"),
    .testTarget(name: "ESCoreTests", dependencies: ["ESCore"], path: "Tests/ESCoreTests"),
]
var products: [Product] = [
    .library(name: "ESCore", targets: ["ESCore"]),
    .executable(name: "es-missions", targets: ["es-missions"]),
]

// The SwiftUI app only builds on macOS; the engine and CLI also build on Linux.
#if os(macOS)
targets.append(.executableTarget(name: "MissionFinder", dependencies: ["ESCore"], path: "Sources/MissionFinder"))
products.append(.executable(name: "MissionFinder", targets: ["MissionFinder"]))
#endif

let package = Package(
    name: "MissionFinder",
    platforms: [.macOS(.v14)],
    products: products,
    targets: targets
)
