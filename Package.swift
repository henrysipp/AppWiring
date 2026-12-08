// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "AppWiring",
    platforms: [.macOS(.v26), .iOS(.v26)],
    products: [
        .library(name: "AppWiring", targets: ["AppWiring"]),
    ],
    targets: [
        .target(name: "AppWiring"),
        .testTarget(name: "AppWiringTests", dependencies: ["AppWiring"]),
    ],
    swiftLanguageModes: [.v6]
)
