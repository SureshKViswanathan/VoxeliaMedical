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
            revision: "e257a6bb3f52b4c58a212a5bd21d38119fc99423"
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
