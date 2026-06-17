// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "SteinerOCL",
    platforms: [
        .macOS(.v14)
    ],
    dependencies: [
        .package(url: "https://github.com/onevcat/Rainbow", from: "4.0.0")
    ],
    targets: [
        .executableTarget(
            name: "SteinerOCL",
            dependencies: [
                .product(name: "Rainbow", package: "Rainbow")
            ]
        ),
    ],
    swiftLanguageVersions: [.v5]
)
