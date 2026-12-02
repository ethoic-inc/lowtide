// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "LowtideKit",
    platforms: [.iOS(.v26), .macOS(.v26)],
    products: [
        .library(name: "LowtideKit", targets: ["LowtideKit"]),
    ],
    targets: [
        .target(name: "LowtideKit"),
        .testTarget(name: "LowtideKitTests", dependencies: ["LowtideKit"]),
    ]
)
