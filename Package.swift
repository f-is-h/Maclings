// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "Maclings",
    platforms: [.macOS(.v14)],
    dependencies: [
        // 1.0.0：自动更新，和用户其他项目（Blenny）一样钉死版本
        .package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.10.0"),
    ],
    targets: [
        .executableTarget(
            name: "Maclings",
            dependencies: [.product(name: "Sparkle", package: "Sparkle")],
            path: "Sources/Maclings",
            linkerSettings: [
                // scripts/build.sh 把 Sparkle.framework 放进 Contents/Frameworks；
                // 直接跑 .build/debug/Maclings（快照、自检）时 framework 就在可执行文件旁边
                .unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks",
                              "-Xlinker", "-rpath", "-Xlinker", "@executable_path"]),
            ]
        )
    ]
)
