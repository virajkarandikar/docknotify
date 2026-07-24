// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "DockNotify",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(
            name: "DockNotify",
            path: "Sources/DockNotify"
        )
    ]
)
