// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "AllocatorsBenchmarks",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(name: "b_allocators", targets: ["AllocatorsBenchmark"]),
    ],
    dependencies: [
        .package(path: ".."),
        // the lexer the span variants are compared with
        .package(url: "https://github.com/swift-langs/Lexing.git", branch: "master"),
    ],
    targets: [
        .executableTarget(
            name: "AllocatorsBenchmark",
            dependencies: [
                .product(name: "Allocators", package: "Allocators"),
                .product(name: "Lexing", package: "Lexing"),
            ]
        ),
    ]
)
