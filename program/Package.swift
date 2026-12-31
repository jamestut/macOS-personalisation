// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "personalise",
    platforms: [.macOS(.v26)],
    dependencies: [
        .package(url: "https://github.com/dduan/TOMLDecoder", exact: "0.4.5"),
    ],
    targets: [
        .executableTarget(name: "personalise", dependencies: ["TOMLDecoder"]),
    ]
)
