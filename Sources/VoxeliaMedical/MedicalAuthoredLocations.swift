// SPDX-License-Identifier: MIT

#if !arch(arm64)
  #error("VoxeliaMedical supports ARM64 only.")
#endif
#if !(os(macOS) || os(iOS) || os(tvOS) || os(visionOS))
  #error("VoxeliaMedical supports only macOS, iOS, tvOS and visionOS.")
#endif

import VoxeliaCore
import VoxeliaSpatial

extension MedicalImageGeometry {
  /// Admit ordered, authored millimetre positions against this original source.
  /// The caller must first establish that its coordinates belong to the supplied
  /// space and full convention. Reopening persisted work additionally requires
  /// application-owned original-object and author/review authentication; geometric
  /// containment supplies none of those authorities and asserts no tissue membership.
  ///
  /// Empty drafts and repeated positions remain exact. A complete centerline has
  /// additional Core path requirements, enforced by MedicalCenterline. There is
  /// no resampling, clamping, implicit plane, smoothing or partial result.
  public func authoredLocations(at positions: [FinitePoint3D],
    coordinateSpaceIdentity: VoxeliaOpaqueIdentity, convention: MedicalCoordinateConvention,
    maximumPointCount: Int) throws -> [MedicalImageLocation] {
    try Task.checkCancellation()
    guard maximumPointCount > 0 else { throw SpatialPathRefusal.invalidLimit }
    guard positions.count <= maximumPointCount else { throw SpatialPathRefusal.pointLimitExceeded }
    guard coordinateSpaceIdentity == self.coordinateSpaceIdentity else {
      throw MedicalReformatRefusal.coordinateSpaceMismatch
    }
    guard convention == self.convention else { throw MedicalReformatRefusal.coordinateConventionMismatch }
    var locations: [MedicalImageLocation] = []
    locations.reserveCapacity(positions.count)
    for (index, position) in positions.enumerated() {
      if index.isMultiple(of: 128) { try Task.checkCancellation() }
      locations.append(try centerlineStationLocation(at: position))
    }
    try Task.checkCancellation()
    return locations
  }
}
