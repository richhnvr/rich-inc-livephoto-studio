// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "LivePhotoCore",
    platforms: [
        .macOS(.v14),
        .iOS(.v17)
    ],
    products: [
        .library(
            name: "LivePhotoCore",
            targets: ["LivePhotoCore"]
        )
    ],
    targets: [
        .target(
            name: "LivePhotoCore",
            path: "Packages/LivePhotoCore/Sources/LivePhotoCore",
            swiftSettings: [
                .enableUpcomingFeature("StrictConcurrency")
            ]
        ),
        .testTarget(
            name: "LivePhotoCoreTests",
            dependencies: ["LivePhotoCore"],
            path: "Packages/LivePhotoCore/Tests/LivePhotoCoreTests",
            swiftSettings: [
                .enableUpcomingFeature("StrictConcurrency")
            ]
        )
    ]
)
