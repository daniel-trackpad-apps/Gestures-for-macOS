// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "GesturesForMacOS",
    platforms: [.macOS(.v14)],
    dependencies: [
        // Automatic updates (https://sparkle-project.org)
        .package(url: "https://github.com/sparkle-project/Sparkle", from: "2.6.0"),
    ],
    targets: [
        .executableTarget(
            name: "GesturesForMacOS",
            dependencies: [.product(name: "Sparkle", package: "Sparkle")],
            path: "Sources/GesturesForMacOS",
            linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]
        )
    ]
)
