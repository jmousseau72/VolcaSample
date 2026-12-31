// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "VolcaDeskMac",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "VolcaDeskMac", targets: ["VolcaDeskMac"])],
    targets: [
        .target(name: "VolcaCore"),
        .executableTarget(name: "VolcaDeskMac", dependencies: ["VolcaCore"],
                          resources: [.copy("Resources/Fonts")]),
        .testTarget(name: "VolcaCoreTests", dependencies: ["VolcaCore"])
    ]
)
