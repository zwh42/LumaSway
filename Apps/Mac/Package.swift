// swift-tools-version: 6.0
import PackageDescription
import Foundation

// Keep store tests on the same offline engine as the distribution archive.
let storeBuild = ProcessInfo.processInfo.environment["LUMASWAY_MAC_APP_STORE"] == "1"
let engineDirectory = storeBuild ? "../../target/mac-store/engine/release" : "../../target/release"
let storeSettings: [SwiftSetting] = storeBuild
    ? [.define("LUMASWAY_LOCAL_ADVISOR_ONLY"), .define("LUMASWAY_MAC_APP_STORE")] : []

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
            swiftSettings: storeSettings,
            linkerSettings: [
                .unsafeFlags(["-L" + engineDirectory, "-llumasway_ffi"]),
                .linkedFramework("Security"),
                .linkedFramework("CoreGraphics"),
                .linkedFramework("CoreImage"),
                .linkedFramework("Metal"),
                .linkedFramework("QuartzCore"),
                .linkedFramework("ImageIO"),
                .linkedFramework("Vision"),
                .linkedFramework("AppKit")
            ]
        ),
        .executableTarget(
            name: "LumaSwayApp",
            dependencies: ["LumaSwayCore"],
            path: "Sources/LumaSwayApp",
            swiftSettings: storeSettings
        ),
        .testTarget(
            name: "LumaSwayCoreTests",
            dependencies: ["LumaSwayCore"],
            path: "Tests/LumaSwayCoreTests",
            swiftSettings: storeSettings
        )
    ]
)
