// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "PerfectDisplay",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(name: "PerfectDisplay", linkerSettings: [.linkedFramework("IOKit")])
    ]
)
