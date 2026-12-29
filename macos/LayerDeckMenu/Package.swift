// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "LayerDeckMenu",
    platforms: [.macOS(.v13)],
    products: [.executable(name: "LayerDeckMenu", targets: ["LayerDeckMenu"])],
    targets: [
        .target(name: "LayerDeckKit"),
        .executableTarget(name: "LayerDeckMenu", dependencies: ["LayerDeckKit"]),
        .executableTarget(name: "layerdeck-snapshot", dependencies: ["LayerDeckKit"]),
        .testTarget(name: "LayerDeckKitTests", dependencies: ["LayerDeckKit"]),
    ]
)
