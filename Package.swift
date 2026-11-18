// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "DeskPets",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "DeskPets",
            path: "Sources/DeskPets"
        )
    ]
)
