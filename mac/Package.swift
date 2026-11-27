// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "TriTime",
    platforms: [.macOS(.v14)],
    targets: [.executableTarget(name: "TriTime", path: "Sources")]
)
