// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "LumaSwayMac",
    platforms: [
        .macOS(.v15)
    ],
    products: [
        .executable(name: "LumaSway", targets: ["LumaSwayApp"]),
        .library(name: "LumaSwayCore", targets: ["LumaSwayCore"])
    ],
    targets: [
        .target(
            name: "CLumaSway",
            path: "Sources/CLumaSway",
            publicHeadersPath: "include"
        ),
        .target(
            name: "LumaSwayCore",
            dependencies: ["CLumaSway"],
            path: "Sources/LumaSwayCore",
            linkerSettings: [
                .unsafeFlags(["-L../../target/release", "-llumasway_ffi"]),
                .linkedFramework("Security"),
                .linkedFramework("CoreGraphics"),
                .linkedFramework("AppKit")
            ]
        ),
        .executableTarget(
            name: "LumaSwayApp",
            dependencies: ["LumaSwayCore"],
            path: "Sources/LumaSwayApp"
        ),
        .testTarget(
            name: "LumaSwayCoreTests",
            dependencies: ["LumaSwayCore"],
            path: "Tests/LumaSwayCoreTests"
        )
    ]
)
