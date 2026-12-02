// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "XiaoyaLauncherWorkspace",
    platforms: [
        .macOS(.v15)
    ],
    products: [
        .library(
            name: "XiaoyaCore",
            targets: ["XiaoyaCore"]
        ),
        .library(
            name: "XiaoyaPlatform",
            targets: ["XiaoyaPlatform"]
        )
    ],
    dependencies: [
        .package(path: "ThirdParty/GRDB.swift")
    ],
    targets: [
        .target(
            name: "XiaoyaCore",
            path: "Packages/XiaoyaCore/Sources/XiaoyaCore",
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        ),
        .target(
            name: "XiaoyaPlatform",
            dependencies: [
                "XiaoyaCore",
                .product(name: "GRDB", package: "GRDB.swift")
            ],
            path: "Packages/XiaoyaPlatform/Sources/XiaoyaPlatform",
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        ),
        .testTarget(
            name: "XiaoyaCoreTests",
            dependencies: ["XiaoyaCore"],
            path: "Packages/XiaoyaCore/Tests/XiaoyaCoreTests",
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        ),
        .testTarget(
            name: "XiaoyaPlatformTests",
            dependencies: [
                "XiaoyaCore",
                "XiaoyaPlatform",
                .product(name: "GRDB", package: "GRDB.swift")
            ],
            path: "Packages/XiaoyaPlatform/Tests/XiaoyaPlatformTests",
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        )
    ]
)
