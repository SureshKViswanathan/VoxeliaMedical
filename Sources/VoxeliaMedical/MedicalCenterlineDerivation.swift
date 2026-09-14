// SPDX-License-Identifier: MIT

#if !arch(arm64)
  #error("VoxeliaMedical supports ARM64 only.")
#endif
#if !(os(macOS) || os(iOS) || os(tvOS) || os(visionOS))
  #error("VoxeliaMedical supports only macOS, iOS, tvOS and visionOS.")
#endif

import VoxeliaCore
import VoxeliaSpatial

/// A source-bound derivation, keeping the authored path distinct from the
/// geometry used for reformatting. Arc distances on derived refer to the derived
/// curve, never to the authored path. Smoothing asserts neither tissue membership
/// nor the accuracy of an extracted structure. Editing and reviewer state belong
/// to the application; Core performs all corner cutting and length arithmetic.
public struct MedicalCenterlineDerivation: Hashable, Sendable {
  public let authored: MedicalCenterline
  public let derived: MedicalCenterline
  public let cornerCuttingPasses: Int
  public let contentIdentity: VoxeliaDigest

  public init(source: MedicalReformatSource, authored: MedicalCenterline,
    cornerCuttingPasses: Int, maximumPointCount: Int) throws {
    try Task.checkCancellation()
    guard authored.sourceFieldIdentity == source.field.fieldIdentity else {
      throw MedicalImageGeometryRefusal.sourceMismatch
    }
    guard authored.coordinateSpaceIdentity == source.coordinateSpaceIdentity else {
      throw MedicalReformatRefusal.coordinateSpaceMismatch
    }
    guard authored.convention == source.convention else {
      throw MedicalReformatRefusal.coordinateConventionMismatch
    }
    let path = try authored.path.smoothed(cornerCuttingPasses: cornerCuttingPasses,
      maximumPointCount: maximumPointCount)
    if cornerCuttingPasses == 0 {
      derived = authored
    } else {
      let geometry = try MedicalImageGeometry(source: source)
      var locations: [MedicalImageLocation] = []
      locations.reserveCapacity(path.points.count)
      for (index, point) in path.points.enumerated() {
        if index.isMultiple(of: 128) { try Task.checkCancellation() }
        locations.append(try geometry.centerlineStationLocation(at: point))
      }
      derived = try MedicalCenterline(source: source, locations: locations,
        maximumPointCount: maximumPointCount)
    }
    self.authored = authored
    self.cornerCuttingPasses = cornerCuttingPasses
    var encoder = CanonicalDigestEncoder(domain: try .init("voxelia.medical.centerline-smoothing.v1"))
    encoder.append(authored.contentIdentity)
    encoder.append(UInt64(cornerCuttingPasses))
    encoder.append(derived.contentIdentity)
    try Task.checkCancellation()
    contentIdentity = encoder.finalize()
  }
}
