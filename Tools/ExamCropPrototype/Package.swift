// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ExamCropPrototype",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "ExamCropKit", targets: ["ExamCropKit"]),
        .executable(name: "ExamCropPrototype", targets: ["ExamCropPrototype"])
    ],
    dependencies: [
        .package(name: "XiaoyaLauncherWorkspace", path: "../..")
    ],
    targets: [
        .target(
            name: "ExamCropKit",
            dependencies: [
                .product(name: "XiaoyaAI", package: "XiaoyaLauncherWorkspace"),
                .product(name: "XiaoyaDeskCapture", package: "XiaoyaLauncherWorkspace"),
                .product(name: "XiaoyaUI", package: "XiaoyaLauncherWorkspace")
            ],
            resources: [.copy("MathWorksheet")]
        ),
        .executableTarget(name: "ExamCropPrototype", dependencies: ["ExamCropKit"]),
        .testTarget(
            name: "ExamCropKitTests",
            dependencies: [
                "ExamCropKit",
                .product(name: "XiaoyaAI", package: "XiaoyaLauncherWorkspace")
            ]
        )
    ]
)
