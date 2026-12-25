// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "AppWiring",
    platforms: [.iOS(.v26)],
    products: ["Intents", "Router", "Toolkit", "Navigation", "NavigationUIKit"].map {
        .library(name: $0, targets: [$0])
    },
    targets: [
        .target(name: "Intents", path: "Modules/Wiring/Intents/Sources"),
        .target(name: "Router", dependencies: ["Intents"], path: "Modules/Wiring/Router/Sources"),
        .target(name: "Toolkit", dependencies: ["Intents", "Navigation"], path: "Modules/Wiring/Toolbox/Sources"),
        .target(name: "Navigation", path: "Modules/Wiring/Navigation/Sources"),
        .target(name: "NavigationUIKit", dependencies: ["Navigation"], path: "Modules/Wiring/NavigationUIKit/Sources"),
        .testTarget(name: "ToolboxTests", dependencies: ["Toolkit"], path: "Modules/Wiring/Toolbox/Tests"),
        .testTarget(name: "NavigationUIKitTests", dependencies: ["Navigation", "NavigationUIKit"], path: "Modules/Wiring/NavigationUIKit/Tests"),
    ],
    swiftLanguageModes: [.v6]
)
