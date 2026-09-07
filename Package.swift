// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "VoxeliaMedical",
    platforms: [
        .macOS(.v15),
        .iOS(.v18),
        .tvOS(.v18),
        .visionOS(.v2),
    ],
    products: [
        .library(
            name: "VoxeliaMedical",
            targets: ["VoxeliaMedical"]
        ),
    ],
    dependencies: [
        .package(
            url: "https://github.com/Raster-Lab/VoxeliaCore.git",
            revision: "aea914ff38b6aec21c426ac6dfe1b42fdaaeb2d7"
        ),
    ],
    targets: [
        .target(
            name: "VoxeliaMedical",
            dependencies: [
                .product(name: "VoxeliaCore", package: "VoxeliaCore"),
                .product(name: "VoxeliaSpatial", package: "VoxeliaCore"),
                .product(name: "VoxeliaImaging", package: "VoxeliaCore"),
                .product(name: "VoxeliaRendering", package: "VoxeliaCore"),
            ],
            swiftSettings: [
                .strictMemorySafety(),
            ]
        ),
        .testTarget(
            name: "VoxeliaMedicalTests",
            dependencies: [
                "VoxeliaMedical",
                .product(name: "VoxeliaCore", package: "VoxeliaCore"),
                .product(name: "VoxeliaSpatial", package: "VoxeliaCore"),
                .product(name: "VoxeliaStorage", package: "VoxeliaCore"),
                .product(name: "VoxeliaImaging", package: "VoxeliaCore"),
                .product(name: "VoxeliaRendering", package: "VoxeliaCore"),
            ],
            swiftSettings: [
                .strictMemorySafety(),
            ]
        ),
    ],
    swiftLanguageModes: [.v6]
)
