// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "ToDo",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "TodoCore"),
        .executableTarget(name: "ToDo", dependencies: ["TodoCore"]),
        .testTarget(name: "TodoCoreTests", dependencies: ["TodoCore"]),
    ]
)
