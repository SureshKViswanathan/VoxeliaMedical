// swift-tools-version: 6.2
// SPDX-License-Identifier: MIT
import PackageDescription
let package = Package(
  name: "FractionalReferencePlaneProbe", platforms: [.macOS(.v15)],
  dependencies: [
    .package(name: "VoxeliaMedical", path: "../../../"),
    .package(url: "https://github.com/Raster-Lab/VoxeliaCore.git",
      revision: "684875bd08ee6b43293428e710f3016eeb551a73")
  ],
  targets: [.executableTarget(name: "FractionalReferencePlaneProbe", dependencies: [
    .product(name: "VoxeliaMedical", package: "VoxeliaMedical"),
    .product(name: "VoxeliaCore", package: "VoxeliaCore"),
    .product(name: "VoxeliaImaging", package: "VoxeliaCore"),
    .product(name: "VoxeliaSpatial", package: "VoxeliaCore"),
    .product(name: "VoxeliaStorage", package: "VoxeliaCore"),
    .product(name: "VoxeliaRendering", package: "VoxeliaCore"),
    .product(name: "VoxeliaCPU", package: "VoxeliaCore"),
    .product(name: "VoxeliaExecution", package: "VoxeliaCore"),
    .product(name: "VoxeliaMetal", package: "VoxeliaCore")
  ])])
