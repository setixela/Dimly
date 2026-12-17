// swift-tools-version: 5.9
import PackageDescription
let package = Package(name: "Dimly", platforms: [.macOS(.v14)], targets: [
    .binaryTarget(
        name: "Sparkle",
        url: "https://github.com/sparkle-project/Sparkle/releases/download/2.11.0/Sparkle-for-Swift-Package-Manager.zip",
        checksum: "f5328479d1cc4474e22ee872b4bba05f1db736490aedf9edfa50cf07f98a6c15"),
    .executableTarget(
        name: "Dimly", dependencies: ["Sparkle"],
        // build.sh embeds Sparkle.framework in Dimly.app/Contents/Frameworks.
        linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]),
    .testTarget(name: "DimlyTests", dependencies: ["Dimly"])
])
