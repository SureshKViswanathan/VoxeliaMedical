// SPDX-License-Identifier: MIT

import VoxeliaCore
import VoxeliaImaging

/// CT presentation-field policy: the calibrated field is box-reduced towards
/// a target voxel size before it becomes resident, so that thin-kernel
/// acquisition noise no longer classifies as tissue and the exact and the
/// interactive presentation read one and the same field.
///
/// Core owns the reduction mechanism (`ScalarVolumeBoxReduction`) and the
/// factor derivation; Medical owns the CT target value and its meaning. A
/// series whose spacing already lies near the target is left unchanged.
public struct MedicalPresentationFieldPolicy: Hashable, Sendable {
  /// Target voxel spacing, in millimetres, that every axis is reduced towards.
  public let targetVoxelSpacingMillimetres: Double
  /// Human-readable justification of the chosen value.
  public let rationale: String
  public let contentIdentity: MedicalPresentationContentIdentity

  public init(targetVoxelSpacingMillimetres: Double, rationale: String) throws {
    // Numeric validation is delegated to Core so the two contracts cannot drift.
    _ = try ScalarVolumeReductionFactors.nearest(
      toTargetSpacing: targetVoxelSpacingMillimetres,
      for: VoxelSpacing3D(x: 1, y: 1, z: 1),
      dimensions: VolumeDimensions(x: 64, y: 64, z: 64)
    )
    let validatedRationale = try validateMedicalText(rationale, field: .intendedMeaning)
    contentIdentity = try MedicalPresentationContentIdentity(
      domain: "voxelia.medical.presentation-field-policy.v1"
    ) { encoder in
      try encoder.append(targetVoxelSpacingMillimetres)
      encoder.append(validatedRationale)
    }
    self.targetVoxelSpacingMillimetres = targetVoxelSpacingMillimetres
    self.rationale = validatedRationale
  }

  /// The CT volume-rendering field: one millimetre isotropic. Sub-millimetre
  /// thin-kernel acquisitions are averaged over two or three voxels per axis,
  /// which suppresses the noise that otherwise classifies as bone or soft
  /// tissue; series at or above the target keep their native sampling.
  public static func computedTomographyVolumeRendering() throws
    -> MedicalPresentationFieldPolicy
  {
    try MedicalPresentationFieldPolicy(
      targetVoxelSpacingMillimetres: 1.0,
      rationale:
        "CT volume rendering classifies a field reduced towards one millimetre per axis; "
        + "thin-kernel sub-millimetre noise otherwise classifies as tissue and fogs every presentation"
    )
  }

  /// Core reduction factors for a source spacing and extent under this policy;
  /// Core keeps at least two voxels per axis.
  public func reductionFactors(
    for spacing: VoxelSpacing3D, dimensions: VolumeDimensions
  ) throws -> ScalarVolumeReductionFactors {
    try ScalarVolumeReductionFactors.nearest(
      toTargetSpacing: targetVoxelSpacingMillimetres,
      for: spacing,
      dimensions: dimensions
    )
  }
}
