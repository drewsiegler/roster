// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "RosterKit",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "RosterKit", targets: ["RosterKit"]),
    ],
    dependencies: [
        .package(path: "../../Vendor/GRDB.swift"),
    ],
    targets: [
        .target(
            name: "RosterKit",
            dependencies: [.product(name: "GRDB", package: "GRDB.swift")]
        ),
        .testTarget(
            name: "RosterKitTests",
            dependencies: [
                "RosterKit",
                .product(name: "GRDB", package: "GRDB.swift"),
            ]
        ),
    ],
    swiftLanguageModes: [.v6]
)
