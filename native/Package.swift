// swift-tools-version: 5.8
import PackageDescription

let package = Package(
    name: "LumixStudio",
    defaultLocalization: "zh-Hans",
    platforms: [.macOS(.v13)],
    products: [.executable(name: "LumixStudio", targets: ["LumixStudio"])],
    targets: [
        .executableTarget(name: "LumixStudio", path: "Sources", resources: [.copy("Fonts")]),
        .testTarget(name: "EngineTests", dependencies: ["LumixStudio"])
    ]
)
