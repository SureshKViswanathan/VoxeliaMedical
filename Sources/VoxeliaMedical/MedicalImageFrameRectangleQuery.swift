// SPDX-License-Identifier: MIT
#if !arch(arm64)
  #error("VoxeliaMedical supports ARM64 only.")
#endif
#if !(os(macOS) || os(iOS) || os(tvOS) || os(visionOS))
  #error("VoxeliaMedical supports only macOS, iOS, tvOS and visionOS.")
#endif
import VoxeliaImaging
import VoxeliaSpatial

extension MedicalContinuousImageFrameViewport {
  /// Project an admitted original-frame path into this exact viewport before
  /// Core performs inclusive rectangle intersection. Every location is checked,
  /// even when an earlier vertex would satisfy the query. Missing metric spacing
  /// does not prevent selection or confer quantitative measurement authority.
  public func intersects(_ query: PlanarRectangleQuery, locations: [MedicalImageFrameLocation],
    closed: Bool, maximumPointCount: Int) throws -> Bool {
    try Task.checkCancellation()
    guard maximumPointCount > 0, !closed || locations.count >= 3 else {
      throw PlanarRectangleQueryError.invalidParameters
    }
    guard locations.count <= maximumPointCount else { throw PlanarRectangleQueryError.pointLimitExceeded }
    var points: [FinitePoint2D] = []
    points.reserveCapacity(locations.count)
    for location in locations {
      try Task.checkCancellation()
      points.append(try project(location))
    }
    return try query.intersects(points, closed: closed, maximumPointCount: maximumPointCount)
  }
}

extension MedicalImageFrameMask {
  /// Query occupied cells only after exact frame and geometry admission. The
  /// viewport supplies the existing presented transform; Core retains mask
  /// membership, bounded work and explicit inclusive cell-edge selection.
  public func intersects(_ query: PlanarRectangleQuery, viewport: MedicalContinuousImageFrameViewport,
    maximumPixelCount: Int, maximumRunCount: Int) throws -> Bool {
    try Task.checkCancellation()
    try require(viewport.sourceGeometry)
    guard sourceFrameIdentity == viewport.sourceFrameIdentity else {
      throw MedicalImageFrameRefusal.sourceMismatch
    }
    return try membership.intersects(query, viewport: viewport.mapping,
      maximumPixelCount: maximumPixelCount, maximumRunCount: maximumRunCount)
  }
}
