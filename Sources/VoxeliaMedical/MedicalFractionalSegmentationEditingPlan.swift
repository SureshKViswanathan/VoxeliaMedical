// SPDX-License-Identifier: MIT
#if !arch(arm64)
  #error("VoxeliaMedical supports ARM64 only.")
#endif
#if !(os(macOS) || os(iOS) || os(tvOS) || os(visionOS))
  #error("VoxeliaMedical supports only Apple operating systems.")
#endif
import VoxeliaCore
import VoxeliaImaging

/// Exact fractional revision, not a binary decision. Assessment is unchanged
/// unless the producer explicitly supplies replacement coverage. Every edited
/// voxel, including a zero assignment, must be assessed in that coverage.
/// Core alone mutates storage; the host owns gestures, history and publication.
public struct MedicalFractionalSegmentationEditingPlan: Sendable {
  public let retainedPayloadBytes: Int
  /// New numerator payload only. Caller-owned edits and coverage are additional;
  /// validation traverses through Core without allocating a voxel-sized scratch.
  public let additionalPayloadBytes: Int
  private let source: MedicalReformatSource
  private let segment: MedicalFractionalSegment
  private let edits: [VoxelByteEdit]
  private let coverage: MedicalSegmentationCoverage
  private let provenance: VoxeliaOpaqueIdentity
  private let maximumEdits: Int
  private let maximumValidationVoxels: Int

  public init(source: MedicalReformatSource, segment: MedicalFractionalSegment,
    edits: [VoxelByteEdit], coverage: MedicalSegmentationCoverage? = nil,
    provenanceIdentity: VoxeliaOpaqueIdentity, maximumEdits: Int,
    maximumAdditionalPayloadBytes: Int, maximumRetainedPayloadBytes: Int,
    maximumValidationVoxels: Int) throws {
    try Task.checkCancellation()
    guard maximumEdits >= 0, maximumAdditionalPayloadBytes >= 0,
      maximumRetainedPayloadBytes >= 0, maximumValidationVoxels >= 0 else {
      throw MedicalSegmentationRefusal.invalidLimits
    }
    guard edits.count <= maximumEdits else { throw ScalarByteEditingError.editLimitExceeded }
    try segment.reference.validate(.init(source: source))
    let geometry = try source.field.requireSourceVolume().geometry
    guard segment.numerators.geometry == geometry else { throw MedicalSegmentationRefusal.geometryMismatch }
    guard geometry.dimensions.voxelCount <= maximumValidationVoxels else {
      throw ScalarVolumeStatisticsError.budgetExceeded
    }
    let coverage = coverage ?? segment.coverage
    let assessmentBytes: Int
    switch coverage {
    case .completeSource: assessmentBytes = 0
    case .assessedVoxels(let mask):
      guard mask.geometry == geometry else { throw MedicalSegmentationRefusal.geometryMismatch }
      assessmentBytes = mask.storage.count
    }
    let retained = segment.numerators.storage.count.addingReportingOverflow(assessmentBytes)
    guard !retained.overflow, retained.partialValue <= maximumRetainedPayloadBytes else {
      throw MedicalFractionalSegmentationRefusal.retainedPayloadLimitExceeded
    }
    let additional = edits.isEmpty ? 0 : segment.numerators.storage.count
    guard additional <= maximumAdditionalPayloadBytes else {
      throw MedicalSegmentationEditingRefusal.additionalStorageLimitExceeded
    }
    for (index, edit) in edits.enumerated() {
      if index.isMultiple(of: 4096) { try Task.checkCancellation() }
      guard UInt16(edit.value) <= segment.maximum else {
        throw MedicalFractionalSegmentationRefusal.numeratorExceedsMaximum
      }
      if case .assessedVoxels(let mask) = coverage {
        let assessed = try mask.contains(x: edit.voxel.x, y: edit.voxel.y, z: edit.voxel.z)
        guard assessed else { throw MedicalSegmentationRefusal.selectionOutsideCoverage }
      }
    }
    self.source = source
    self.segment = segment
    self.edits = edits
    self.coverage = coverage
    provenance = provenanceIdentity
    self.maximumEdits = maximumEdits
    self.maximumValidationVoxels = maximumValidationVoxels
    retainedPayloadBytes = retained.partialValue
    additionalPayloadBytes = additional
    try Task.checkCancellation()
  }

  public func execute() throws -> MedicalFractionalSegment {
    try Task.checkCancellation()
    let numerators = try segment.numerators.applying(edits, maximumEdits: maximumEdits,
      budget: .init(maximumBytes: additionalPayloadBytes))
    var encoder = CanonicalDigestEncoder(domain: try .init("voxelia.medical.fractional-edit.v1"))
    encoder.append(segment.contentIdentity)
    encoder.append(provenance.digest)
    encoder.append(numerators.sourceIdentity.digest)
    return try MedicalFractionalSegment(identifier: segment.identifier, reference: segment.reference,
      source: source, numerators: numerators, coverage: coverage, meaning: segment.meaning,
      maximum: segment.maximum, provenanceIdentity: .init(domain: .init("voxelia.medical.fractional-edit-provenance.v1"),
        canonicalPayload: encoder.finalize().bytes), maximumRetainedPayloadBytes: retainedPayloadBytes,
      maximumValidationVoxels: maximumValidationVoxels)
  }
}
