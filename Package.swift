// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "Bytelings",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "Bytelings",
            path: "Sources/Bytelings"
        )
    ]
)
