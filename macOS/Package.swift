// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "FFmpegFreeUI",
    defaultLocalization: "zh-Hans",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "FFmpegFreeUICore", targets: ["FFmpegFreeUICore"]),
        .executable(name: "FFmpegFreeUI", targets: ["FFmpegFreeUI"]),
    ],
    targets: [
        .target(
            name: "FFmpegFreeUICore",
            path: "Sources/FFmpegFreeUICore"
        ),
        .executableTarget(
            name: "FFmpegFreeUI",
            dependencies: ["FFmpegFreeUICore"],
            path: "Sources/FFmpegFreeUI"
        ),
        .testTarget(
            name: "FFmpegFreeUICoreTests",
            dependencies: ["FFmpegFreeUICore"],
            path: "Tests/FFmpegFreeUICoreTests"
        ),
    ]
)
