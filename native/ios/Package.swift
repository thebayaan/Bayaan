// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "BayaanKit",
    platforms: [
        .iOS(.v17),
        .macOS(.v14),
    ],
    products: [
        .library(
            name: "BayaanCoreModels",
            targets: ["BayaanCoreModels"]
        ),
        .library(
            name: "BayaanUI",
            targets: ["BayaanUI"]
        ),
        .library(
            name: "BayaanRustBridge",
            targets: ["BayaanRustBridge"]
        ),
    ],
    targets: [
        .target(
            name: "BayaanCoreModels",
            path: "Sources/BayaanCoreModels"
        ),
        .target(
            name: "BayaanUI",
            dependencies: ["BayaanCoreModels"],
            path: "Sources/BayaanUI",
            resources: [
                .process("Resources"),
            ]
        ),
        .target(
            name: "BayaanFFIInternal",
            path: "Sources/BayaanFFIInternal",
            publicHeadersPath: "include"
        ),
        .target(
            name: "BayaanFFI",
            dependencies: ["BayaanFFIInternal"],
            path: "Sources/BayaanFFI",
            swiftSettings: [
                // UniFFI 0.33 generated Swift bindings compile cleanly in Swift 5 mode under Swift 6 toolchains.
                .swiftLanguageMode(.v5),
            ]
        ),
        .target(
            name: "BayaanRustBridge",
            dependencies: ["BayaanCoreModels", "BayaanFFI"],
            path: "Sources/BayaanRustBridge"
        ),
        .testTarget(
            name: "BayaanCoreTests",
            dependencies: ["BayaanCoreModels", "BayaanUI", "BayaanRustBridge"],
            path: "Tests/BayaanCoreTests"
        ),
    ]
)
