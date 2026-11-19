// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "Maclings",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "Maclings",
            path: "Sources/Maclings"
        )
    ]
)
