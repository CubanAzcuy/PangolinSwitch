// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "PangolinSwitch",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(name: "PangolinSwitch", path: "Sources/PangolinSwitch")
    ]
)
