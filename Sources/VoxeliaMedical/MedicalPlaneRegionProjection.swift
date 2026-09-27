// SPDX-License-Identifier: MIT
#if !arch(arm64)
  #error("VoxeliaMedical supports ARM64 only.")
#endif
#if !(os(macOS) || os(iOS) || os(tvOS) || os(visionOS))
  #error("VoxeliaMedical supports only macOS, iOS, tvOS and visionOS.")
#endif
import VoxeliaImaging
import VoxeliaSpatial

extension MedicalPlaneRegion {
  /// Preserve the authored primitive after exact original-frame and geometry
  /// admission. Display projection grants no metric or sampling authority.
  public func projected(in viewport: MedicalContinuousImageFrameViewport,
    maximumPointCount: Int) throws -> PlanarRegionProjection {
    try Task.checkCancellation()
    guard reference == .imageFrame(frameIdentity: viewport.sourceFrameIdentity,
      geometryIdentity: viewport.sourceGeometry.contentIdentity) else {
      throw MedicalImageFrameRefusal.sourceMismatch
    }
    return try shape.projected(in: viewport.mapping, maximumPointCount: maximumPointCount)
  }

  public func intersects(_ query: PlanarRectangleQuery, viewport: MedicalContinuousImageFrameViewport,
    maximumPointCount: Int) throws -> Bool {
    let projection = try projected(in: viewport, maximumPointCount: maximumPointCount)
    return try projection.intersects(query, maximumPointCount: maximumPointCount)
  }
}
