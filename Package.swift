// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "SlowEditor",
    platforms: [
        .iOS(.v18),
        .macOS(.v14),
    ],
    products: [
        .library(name: "SlowEditor", targets: ["SlowEditor"]),
    ],
    targets: [
        .target(name: "SlowEditor"),
        .testTarget(
            name: "SlowEditorTests",
            dependencies: ["SlowEditor"]
        ),
        .testTarget(
            name: "SlowEditorUIKitTests",
            dependencies: ["SlowEditor"]
        ),
    ]
)
