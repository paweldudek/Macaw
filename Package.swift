// swift-tools-version:5.3

import PackageDescription

let package = Package(
    name: "Macaw",
    platforms: [
        .macOS(.v10_12),
        .iOS(.v9)
    ],
    products: [
        .library(
            name: "Macaw", 
            targets: ["Macaw"]
        )
    ],
    dependencies: [
        .package(
            url: "https://github.com/drmohundro/SWXMLHash",
            from: "5.0.1"
        )
    ],
    targets: [
        .target(
            name: "Macaw",
            dependencies: ["SWXMLHash"],
            path: "Source",
            exclude: ["Info.plist"]
        ),
        .testTarget(
            name: "MacawTests",
            dependencies: ["Macaw"],
            path: "MacawTests",
            exclude: ["Info.plist", "w3c-test-suite.md", "SVG-rendering.md"],
            resources: [
                .process("svg"),
                .process("w3cSVGTests"),
                .process("png"),
                .copy("Bounds/logo_base64.txt"),
                .copy("MacawTests.bundle"),
                .process("Bounds/logo.png")
            ]
        )
    ],
    swiftLanguageVersions: [.v5]
)
