// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "AppWiring",
    platforms: [.macOS(.v26), .iOS(.v26)],
    products: [
        // Sockets, features, the plugboard, injection and intents. No SwiftUI: a shared contracts
        // module can depend on it alone.
        .library(name: "AppWiringCore", targets: ["AppWiringCore"]),
        // Screens, routers and SwiftUI hosting. Re-exports AppWiringCore.
        .library(name: "AppWiring", targets: ["AppWiring"]),
        // The `.tools(…)` Swift Testing trait.
        .library(name: "AppWiringTesting", targets: ["AppWiringTesting"]),
    ],
    targets: [
        .target(name: "AppWiringCore"),
        .target(name: "AppWiring", dependencies: ["AppWiringCore"]),
        .target(name: "AppWiringTesting", dependencies: ["AppWiringCore"]),
        .testTarget(name: "AppWiringTests", dependencies: ["AppWiring", "AppWiringTesting"]),
    ],
    swiftLanguageModes: [.v6]
)
