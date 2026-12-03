// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ForkKit",
    defaultLocalization: "en",
    platforms: [.macOS(.v12)],
    products: [.library(name: "ForkKit", targets: ["ForkKit"])],
    targets: [
        .target(name: "ForkKit", resources: [.process("Resources")]),
        .testTarget(name: "ForkKitTests", dependencies: ["ForkKit"]),
    ]
)
