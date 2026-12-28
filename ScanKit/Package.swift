// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "ScanKit",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "ScanKit", targets: ["ScanKit"])],
    targets: [
        .target(name: "ScanKit"),
        .testTarget(name: "ScanKitTests", dependencies: ["ScanKit"]),
    ]
)
