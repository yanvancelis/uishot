// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "PrintStudio",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "PrintStudio", targets: ["PrintStudioApp"])
    ],
    targets: [
        .target(
            name: "CPrintStudioFFI",
            path: "Sources/CPrintStudioFFI",
            publicHeadersPath: "."
        ),
        .target(
            name: "PrintStudioFFI",
            dependencies: ["CPrintStudioFFI"],
            path: "Sources/PrintStudioFFI",
            swiftSettings: [
                .unsafeFlags(["-swift-version", "5"])
            ],
            linkerSettings: [
                .unsafeFlags(["../../target/release/libps_ffi.a"]),
                .linkedFramework("Security"),
                .linkedFramework("CoreFoundation"),
                .linkedFramework("SystemConfiguration"),
                .linkedFramework("CoreGraphics"),
                .linkedLibrary("iconv"),
                .linkedLibrary("z"),
            ]
        ),
        .executableTarget(
            name: "PrintStudioApp",
            dependencies: ["PrintStudioFFI"],
            path: "Sources/PrintStudioApp",
            swiftSettings: [
                .unsafeFlags(["-swift-version", "5"])
            ]
        ),
    ]
)
