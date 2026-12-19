// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "XiaoyaLauncherWorkspace",
    platforms: [
        .macOS(.v15)
    ],
    products: [
        .library(
            name: "XiaoyaAI",
            targets: ["XiaoyaAI"]
        ),
        .library(
            name: "XiaoyaDeskCapture",
            targets: ["XiaoyaDeskCapture"]
        ),
        .library(
            name: "XiaoyaCore",
            targets: ["XiaoyaCore"]
        ),
        .library(
            name: "XiaoyaPlatform",
            targets: ["XiaoyaPlatform"]
        ),
        .library(
            name: "XiaoyaUI",
            targets: ["XiaoyaUI"]
        )
    ],
    dependencies: [
        .package(path: "ThirdParty/GRDB.swift")
    ],
    targets: [
        .target(
            name: "XiaoyaAI",
            path: "Packages/XiaoyaAI/Sources/XiaoyaAI",
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        ),
        .target(
            name: "XiaoyaDeskCapture",
            path: "Packages/XiaoyaDeskCapture/Sources/XiaoyaDeskCapture",
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        ),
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
                "XiaoyaAI",
                "XiaoyaCore",
                .product(name: "GRDB", package: "GRDB.swift")
            ],
            path: "Packages/XiaoyaPlatform/Sources/XiaoyaPlatform",
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        ),
        .target(
            name: "XiaoyaUI",
            path: "Packages/XiaoyaUI/Sources/XiaoyaUI",
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        ),
        .testTarget(
            name: "XiaoyaAITests",
            dependencies: ["XiaoyaAI"],
            path: "Packages/XiaoyaAI/Tests/XiaoyaAITests",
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
        ),
        .testTarget(
            name: "XiaoyaUITests",
            dependencies: ["XiaoyaUI"],
            path: "Packages/XiaoyaUI/Tests/XiaoyaUITests",
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        )
    ]
)
