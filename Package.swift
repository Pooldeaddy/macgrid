// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "macGrid",
    platforms: [
        .macOS(.v11)
    ],
    targets: [
        .executableTarget(
            name: "macGrid",
            path: "Sources/macGrid",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("Carbon"),
                .linkedFramework("ApplicationServices"),
                .linkedFramework("ServiceManagement"),
                .linkedFramework("IOKit")
            ]
        )
    ]
)
