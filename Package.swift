// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "CharlesDiary",
    platforms: [.macOS(.v13)],
    dependencies: [
        .package(url: "https://github.com/groue/GRDB.swift.git", from: "6.0.0")
    ],
    targets: [
        .target(
            name: "CharlesCore",
            dependencies: [.product(name: "GRDB", package: "GRDB.swift")]
        ),
        .executableTarget(
            name: "CharlesDiary",
            dependencies: ["CharlesCore"]
        ),
        .testTarget(
            name: "CharlesCoreTests",
            dependencies: ["CharlesCore"]
        )
    ]
)
