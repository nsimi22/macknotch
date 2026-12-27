// swift-tools-version: 5.9
import PackageDescription

// PerchCore holds all logic that does not touch macOS UI frameworks, so it builds and
// tests on any platform. The app target needs AppKit and only exists on macOS.
var products: [Product] = [.library(name: "PerchCore", targets: ["PerchCore"])]
var targets: [Target] = [
    .target(name: "PerchCore"),
    .testTarget(name: "PerchCoreTests", dependencies: ["PerchCore"]),
]

#if os(macOS)
products.append(.executable(name: "Perch", targets: ["Perch"]))
targets.append(.executableTarget(name: "Perch", dependencies: ["PerchCore"]))
#endif

let package = Package(
    name: "Perch",
    platforms: [.macOS(.v14)],
    products: products,
    targets: targets
)
