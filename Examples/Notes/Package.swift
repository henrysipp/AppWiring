// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "NotesExample",
    platforms: [.macOS(.v26)],
    dependencies: [
        .package(path: "../.."),
    ],
    targets: [
        .executableTarget(name: "NotesExample", dependencies: ["AppWiring"]),
        .testTarget(name: "NotesExampleTests", dependencies: ["NotesExample", "AppWiring"]),
    ],
    swiftLanguageModes: [.v6]
)
