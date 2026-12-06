// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ExamCropPrototype",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "ExamCropKit", targets: ["ExamCropKit"]),
        .executable(name: "ExamCropPrototype", targets: ["ExamCropPrototype"])
    ],
    targets: [
        .target(name: "ExamCropKit"),
        .executableTarget(name: "ExamCropPrototype", dependencies: ["ExamCropKit"]),
        .testTarget(name: "ExamCropKitTests", dependencies: ["ExamCropKit"])
    ]
)
