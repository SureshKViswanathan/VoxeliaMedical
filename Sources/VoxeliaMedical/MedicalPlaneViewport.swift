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

/// A reference prescription fitted into an explicit output viewport. Core owns
/// the physical coordinate mapping; Medical carries its spatial applicability
/// and derives anatomical labels from the resulting axes. This immutable value
/// selects no source, slab, presentation alternative, gesture or device policy.
public struct MedicalPlaneViewport: Hashable, Sendable {
  public let referencePrescription: MedicalPlanePrescription
  public let geometry: ScalarPlaneViewport
  public let prescription: MedicalPlanePrescription
  public let contentIdentity: VoxeliaDigest

  public init(referencePrescription: MedicalPlanePrescription, columns: Int, rows: Int,
              magnification: Double = 1, translation: FinitePoint2D = .zero,
              quarterTurn: ScalarPlaneQuarterTurn = .zero,
              reflectColumns: Bool = false, reflectRows: Bool = false) throws {
    let geometry = try ScalarPlaneViewport(referenceGrid: referencePrescription.grid,
        columns: columns, rows: rows, magnification: magnification, translation: translation,
        quarterTurn: quarterTurn, reflectColumns: reflectColumns, reflectRows: reflectRows)
    self.referencePrescription = referencePrescription
    self.geometry = geometry
    prescription = MedicalPlanePrescription(grid: geometry.grid,
        coordinateSpaceIdentity: referencePrescription.coordinateSpaceIdentity,
        convention: referencePrescription.convention)
    var encoder = CanonicalDigestEncoder(domain: try VoxeliaDigestDomain("voxelia.medical.plane-viewport.v1"))
    encoder.append(geometry.contentIdentity)
    encoder.append(referencePrescription.coordinateSpaceIdentity.digest)
    encoder.append(referencePrescription.convention.identifier.rawValue)
    encoder.append(referencePrescription.convention.positiveX.rawValue)
    encoder.append(referencePrescription.convention.positiveY.rawValue)
    encoder.append(referencePrescription.convention.positiveZ.rawValue)
    contentIdentity = encoder.finalize()
  }
}
