// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "uishot",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "uishot", targets: ["UishotApp"])
    ],
    targets: [
        .target(
            name: "CUishotFFI",
            path: "Sources/CUishotFFI",
            publicHeadersPath: "."
        ),
        .target(
            name: "UishotFFI",
            dependencies: ["CUishotFFI"],
            path: "Sources/UishotFFI",
            swiftSettings: [
                .unsafeFlags(["-swift-version", "5"])
            ],
            linkerSettings: [
                .unsafeFlags(["../../target/release/libuishot_ffi.a"]),
                .linkedFramework("Security"),
                .linkedFramework("CoreFoundation"),
                .linkedFramework("SystemConfiguration"),
                .linkedFramework("CoreGraphics"),
                .linkedLibrary("iconv"),
                .linkedLibrary("z"),
            ]
        ),
        .executableTarget(
            name: "UishotApp",
            dependencies: ["UishotFFI"],
            path: "Sources/UishotApp",
            swiftSettings: [
                .unsafeFlags(["-swift-version", "5"])
            ],
            linkerSettings: [
                .linkedFramework("ScreenCaptureKit")
            ]
        ),
        .testTarget(
            name: "UishotAppTests",
            dependencies: ["UishotApp"],
            path: "Tests/UishotAppTests",
            swiftSettings: [
                .unsafeFlags(["-swift-version", "5"])
            ]
        ),
    ]
)
