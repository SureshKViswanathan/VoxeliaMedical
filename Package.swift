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
            revision: "42e3f2316f07a7f21def5f024cf25deb6da14f03"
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
