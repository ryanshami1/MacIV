// swift-tools-version:5.9
import PackageDescription
let package = Package(
    name: "MacIV",
    platforms: [.macOS(.v14)],
    targets: [.executableTarget(name: "MacIV", path: "Sources/MacIV")]
)
