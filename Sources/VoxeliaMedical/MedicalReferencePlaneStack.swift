// SPDX-License-Identifier: MIT

#if !arch(arm64)
  #error("VoxeliaMedical supports ARM64 only.")
#endif
#if !(os(macOS) || os(iOS) || os(tvOS) || os(visionOS))
  #error("VoxeliaMedical supports only macOS, iOS, tvOS and visionOS.")
#endif

import VoxeliaCore
import VoxeliaImaging
import VoxeliaSpatial

/// Explicit Medical sampling intent for a reference stack. In-plane spacing is
/// isotropic and through-plane spacing is independent. The application supplies
/// all maxima; there is no inherited product cap or automatic coarsening policy.
/// These limits size virtual reference geometry, not a presentation derivative.
public struct MedicalReferencePlaneSampling: Hashable, Sendable {
  public let maximumInPlaneSpacingMM: Double
  public let maximumThroughPlaneSpacingMM: Double
  public let maximumCounts: VolumeDimensions
  let coreSpacing: VoxelSpacing3D

  public init(maximumInPlaneSpacingMM: Double, maximumThroughPlaneSpacingMM: Double,
              maximumColumns: Int, maximumRows: Int, maximumPlanes: Int) throws {
    coreSpacing = try VoxelSpacing3D(x: maximumInPlaneSpacingMM, y: maximumInPlaneSpacingMM,
        z: maximumThroughPlaneSpacingMM)
    maximumCounts = try VolumeDimensions(x: maximumColumns, y: maximumRows, z: maximumPlanes)
    self.maximumInPlaneSpacingMM = coreSpacing.x
    self.maximumThroughPlaneSpacingMM = coreSpacing.z
  }
}

/// A complete original source framed in the established radiological convention.
/// Core projects voxel support and constructs bounded grids; Medical binds the
/// source field, coordinate space, convention and anatomical orientation.
/// This immutable plan retains no source storage and selects no active slice,
/// slab, presentation mapping, view, renderer or device policy.
public struct MedicalReferencePlaneStack: Hashable, Sendable {
  public let sourceFieldIdentity: VoxeliaDigest
  public let coordinateSpaceIdentity: VoxeliaOpaqueIdentity
  public let convention: MedicalCoordinateConvention
  public let orientation: MedicalReferenceOrientation
  public let geometry: ScalarVolumePlaneStack
  public let contentIdentity: VoxeliaDigest

  public init(source: MedicalReformatSource, orientation: MedicalReferenceOrientation,
              sampling: MedicalReferencePlaneSampling) throws {
    let original = try source.field.requireSourceVolume()
    let frame = try MedicalPlanePrescription.radiologicalFrame(orientation,
        origin: original.geometry.frame.origin, convention: source.convention)
    geometry = try ScalarVolumePlaneStack(geometry: original.geometry, frame: frame,
        maximumSpacing: sampling.coreSpacing, maximumCounts: sampling.maximumCounts)
    sourceFieldIdentity = source.field.fieldIdentity
    coordinateSpaceIdentity = source.coordinateSpaceIdentity
    convention = source.convention
    self.orientation = orientation
    var encoder = CanonicalDigestEncoder(domain: try VoxeliaDigestDomain("voxelia.medical.reference-plane-stack.v1"))
    encoder.append(sourceFieldIdentity)
    encoder.append(geometry.contentIdentity)
    encoder.append(coordinateSpaceIdentity.digest)
    encoder.append(convention.identifier.rawValue)
    encoder.append(convention.positiveX.rawValue)
    encoder.append(convention.positiveY.rawValue)
    encoder.append(convention.positiveZ.rawValue)
    encoder.append(orientation.rawValue)
    contentIdentity = encoder.finalize()
  }

  public func prescription(at index: Int) throws -> MedicalPlanePrescription {
    try MedicalPlanePrescription(grid: geometry.grid(at: index),
        coordinateSpaceIdentity: coordinateSpaceIdentity, convention: convention)
  }
}
