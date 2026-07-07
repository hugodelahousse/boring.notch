// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "BoringNotchKit",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "BoringNotchKit", targets: ["BoringNotchKit"])
    ],
    targets: [
        .target(name: "BoringNotchKit")
    ]
)
