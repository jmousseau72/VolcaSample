// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "VolcaSample",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "VolcaSample", targets: ["VolcaSampleApp"])],
    targets: [
        .target(name: "VolcaCore"),
        .executableTarget(name: "VolcaSampleApp", dependencies: ["VolcaCore"],
                          resources: [.copy("Resources/Fonts")]),
        .testTarget(name: "VolcaCoreTests", dependencies: ["VolcaCore"])
    ]
)
