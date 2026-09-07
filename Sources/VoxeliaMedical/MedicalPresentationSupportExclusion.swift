// SPDX-License-Identifier: MIT
import VoxeliaCore
import VoxeliaImaging

/// The CT values under which Core's support exclusion removes the patient
/// support (the couch) from a presentation field without touching anatomy:
/// structure is anything at or above the body threshold, the dense anchor is
/// cortical bone, and only structure that spans the field without a cortical
/// share is excluded. Medical owns the values and their rationale; Core owns
/// the mechanism and the numeric validation.
public struct MedicalPresentationSupportExclusionPolicy: Hashable, Sendable {
  /// Calibrated Hounsfield value at or above which a voxel is structure.
  public let bodyThresholdHounsfield: Double
  /// Calibrated Hounsfield value at or above which a voxel is cortical bone.
  public let corticalThresholdHounsfield: Double
  /// Cortical voxels a structure must hold to be retained regardless of its
  /// shape (one cubic centimetre at a one-millimetre field).
  public let minimumCorticalVoxelCount: Int
  /// Distinct field faces a structure must touch to count as spanning the
  /// field.
  public let minimumBoundaryFaces: Int
  /// Largest share of structure an exclusion may remove before it declines.
  public let maximumExcludedFraction: Double
  public let rationale: String
  public let contentIdentity: VoxeliaDigest

  public init(
    bodyThresholdHounsfield: Double,
    corticalThresholdHounsfield: Double,
    minimumCorticalVoxelCount: Int,
    minimumBoundaryFaces: Int,
    maximumExcludedFraction: Double,
    rationale: String
  ) throws {
    // Numeric validation is Core's; Medical validates only its own text.
    _ = try ScalarVolumeSupportExclusionPolicy(
      calibratedThreshold: bodyThresholdHounsfield,
      calibratedDenseThreshold: corticalThresholdHounsfield,
      minimumDenseVoxelCount: minimumCorticalVoxelCount,
      minimumBoundaryFaces: minimumBoundaryFaces,
      maximumExcludedFraction: maximumExcludedFraction
    )
    let checkedRationale = try validateMedicalText(rationale, field: .intendedMeaning)
    self.bodyThresholdHounsfield = bodyThresholdHounsfield
    self.corticalThresholdHounsfield = corticalThresholdHounsfield
    self.minimumCorticalVoxelCount = minimumCorticalVoxelCount
    self.minimumBoundaryFaces = minimumBoundaryFaces
    self.maximumExcludedFraction = maximumExcludedFraction
    self.rationale = checkedRationale
    var encoder = CanonicalDigestEncoder(
      domain: try VoxeliaDigestDomain("voxelia.medical.presentation-support-exclusion-policy.v1")
    )
    try encoder.append(bodyThresholdHounsfield)
    try encoder.append(corticalThresholdHounsfield)
    encoder.append(UInt64(minimumCorticalVoxelCount))
    encoder.append(UInt64(minimumBoundaryFaces))
    try encoder.append(maximumExcludedFraction)
    encoder.append(checkedRationale)
    contentIdentity = encoder.finalize()
  }

  /// The CT volume-rendering value: structure from -500 HU, cortical bone
  /// from +700 HU with at least 1,000 such voxels, a spanning structure
  /// touches at least two field faces, and no more than 30 % of structure
  /// may be excluded. Measured on one thin-kernel whole-spine series, the
  /// couch held 60 voxels at or above +700 HU where the body held 868,494,
  /// while at +300 HU the couch held 663,646; the cortical anchor is what
  /// tells a composite support from bone-bearing anatomy.
  public static func computedTomographyVolumeRendering() throws -> Self {
    try Self(
      bodyThresholdHounsfield: -500,
      corticalThresholdHounsfield: 700,
      minimumCorticalVoxelCount: 1_000,
      minimumBoundaryFaces: 2,
      maximumExcludedFraction: 0.30,
      rationale:
        "Structure begins at -500 HU; cortical bone at +700 HU anchors the patient and retains any structure with at least one cubic centimetre of it; a structure that spans the field on two faces without that anchor is the support, and no more than a third of structure may be excluded."
    )
  }

  /// The Core policy this value resolves to.
  public func corePolicy() throws -> ScalarVolumeSupportExclusionPolicy {
    try ScalarVolumeSupportExclusionPolicy(
      calibratedThreshold: bodyThresholdHounsfield,
      calibratedDenseThreshold: corticalThresholdHounsfield,
      minimumDenseVoxelCount: minimumCorticalVoxelCount,
      minimumBoundaryFaces: minimumBoundaryFaces,
      maximumExcludedFraction: maximumExcludedFraction
    )
  }
}
