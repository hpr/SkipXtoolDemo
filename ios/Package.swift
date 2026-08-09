// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "HelloApp",
    platforms: [
        .iOS(.v17),
    ],
    products: [
        .library(
            name: "HelloApp",
            targets: ["HelloApp"]
        ),
    ],
    dependencies: [
        .package(path: "../skip-hello"),
    ],
    targets: [
        .target(
            name: "HelloApp",
            dependencies: [
                .product(name: "Hello", package: "skip-hello"),
            ]
        ),
    ]
)
