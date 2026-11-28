// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "FlowCanvasKit",
    platforms: [
        .iOS(.v17),
        .macOS(.v14),
        .visionOS(.v1),
    ],
    products: [
        .library(
            name: "FlowCanvasKit",
            targets: ["FlowCanvasKit"]
        ),
    ],
    targets: [
        .target(
            name: "FlowCanvasKit",
            swiftSettings: [
                .swiftLanguageMode(.v6),
            ]
        ),
        .testTarget(
            name: "FlowCanvasKitTests",
            dependencies: ["FlowCanvasKit"],
            swiftSettings: [
                .swiftLanguageMode(.v6),
            ]
        ),
    ]
)
