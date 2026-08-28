// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "CoreIsland",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "CoreIslandKit", targets: ["CoreIslandKit"]),
        .executable(name: "CoreIsland", targets: ["CoreIsland"]),
    ],
    targets: [
        .target(name: "CoreIslandKit"),
        .executableTarget(
            name: "CoreIsland",
            dependencies: ["CoreIslandKit"]
        ),
        .testTarget(
            name: "CoreIslandKitTests",
            dependencies: ["CoreIslandKit"]
        ),
        .testTarget(
            name: "CoreIslandTests",
            dependencies: ["CoreIsland", "CoreIslandKit"]
        ),
    ]
)
