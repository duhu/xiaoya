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
        )
    ],
    targets: [
        .target(
            name: "XiaoyaCore",
            path: "Packages/XiaoyaCore/Sources/XiaoyaCore",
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
        )
    ]
)
