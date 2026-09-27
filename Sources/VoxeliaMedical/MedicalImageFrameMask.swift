// SPDX-License-Identifier: MIT
import VoxeliaCore
import VoxeliaImaging

/// Authored pixel membership on one original frame. This is neither a contour
/// nor a volume segmentation, and grants no sampling or assessment authority.
public struct MedicalImageFrameMask: Sendable {
  public let sourceFrameIdentity: VoxeliaDigest
  public let geometryIdentity: VoxeliaDigest
  public let membership: PlanarBinaryMask

  public init(geometry: MedicalImageFrameGeometry, membership: PlanarBinaryMask) throws {
    guard membership.columns == geometry.columns, membership.rows == geometry.rows else {
      throw MedicalImageFrameRefusal.sourceMismatch
    }
    sourceFrameIdentity = geometry.sourceFrameIdentity
    geometryIdentity = geometry.contentIdentity
    self.membership = membership
  }

  public static func empty(geometry: MedicalImageFrameGeometry, maximumMaskBytes: Int) throws -> Self {
    try .init(geometry: geometry, membership: .empty(columns: geometry.columns, rows: geometry.rows,
      budget: .init(maximumBytes: maximumMaskBytes)))
  }

  /// Radius is in original pixel-index units; display aspect and missing metric
  /// evidence do not silently change the brush or invent an area calibration.
  public func applyingStroke(points: [MedicalImageFrameLocation], geometry: MedicalImageFrameGeometry,
    radiusPixels: Double, included: Bool, maximumPointCount: Int, maximumTests: Int,
    maximumEdits: Int, maximumScratchBytes: Int, maximumMaskBytes: Int) throws -> Self {
    try Task.checkCancellation()
    try require(geometry)
    guard maximumPointCount > 0, !points.isEmpty, points.count <= maximumPointCount else {
      throw PlanarVoxelBrushError.invalidParameters
    }
    for point in points {
      guard point.sourceFrameIdentity == sourceFrameIdentity, point.geometryIdentity == geometryIdentity else {
        throw MedicalImageFrameRefusal.sourceMismatch
      }
      _ = try geometry.location(at: point.pixel)
    }
    let result = try membership.applyingStroke(points: points.map(\.pixel), radius: radiusPixels, included: included,
      maximumPointCount: maximumPointCount, maximumTests: maximumTests, maximumEdits: maximumEdits,
      maximumScratchBytes: maximumScratchBytes, budget: .init(maximumBytes: maximumMaskBytes))
    try Task.checkCancellation()
    return try .init(geometry: geometry, membership: result)
  }

  /// Reuses the original-frame statistics contract; area is selected pixel-cell
  /// area and still requires explicit spacing and uncertainty from that source.
  public func region(source: MedicalImageFrameSource) throws -> MedicalPlaneRegion {
    try require(source.geometry)
    return try .init(source: source, shape: .mask(membership))
  }

  public func require(_ geometry: MedicalImageFrameGeometry) throws {
    guard sourceFrameIdentity == geometry.sourceFrameIdentity, geometryIdentity == geometry.contentIdentity else {
      throw MedicalImageFrameRefusal.sourceMismatch
    }
  }
}
