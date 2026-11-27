// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "DeskZones",
    platforms: [.macOS(.v14)],
    targets: [.executableTarget(name: "DeskZones", path: "Sources")]
)
