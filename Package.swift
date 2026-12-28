// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Boyboy",
    platforms: [
        .macOS(.v15)
    ],
    products: [
        .executable(name: "Boyboy", targets: ["Boyboy"])
    ],
    targets: [
        .executableTarget(
            name: "Boyboy",
            path: "Sources/Boyboy",
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        ),
        .testTarget(
            name: "BoyboyTests",
            dependencies: ["Boyboy"],
            path: "Tests/BoyboyTests",
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        )
    ]
)
