// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "Clipnest",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "Clipnest",
            path: "Sources/Clipnest",
            linkerSettings: [
                .linkedFramework("Carbon"),
                .linkedFramework("ServiceManagement"),
            ]
        ),
        .testTarget(name: "ClipnestTests", dependencies: ["Clipnest"]),
    ]
)
