// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Narada",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "Narada",
            path: "Sources/Narada",
            swiftSettings: [
                .swiftLanguageMode(.v5),
            ],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("AVFoundation"),
                .linkedFramework("ServiceManagement"),
                .linkedFramework("UserNotifications"),
            ]
        ),
        .testTarget(
            name: "NaradaTests",
            dependencies: ["Narada"],
            path: "Tests/NaradaTests",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
    ]
)
