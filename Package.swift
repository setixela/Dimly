// swift-tools-version: 5.9
import PackageDescription
let package = Package(name: "Dimly", platforms: [.macOS(.v14)], targets: [
    .executableTarget(name: "Dimly"),
    .testTarget(name: "DimlyTests", dependencies: ["Dimly"])
])
