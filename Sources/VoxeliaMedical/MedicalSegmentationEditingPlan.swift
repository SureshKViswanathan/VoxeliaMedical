// SPDX-License-Identifier: MIT
#if !arch(arm64)
  #error("VoxeliaMedical supports ARM64 only.")
#endif
#if !(os(macOS) || os(iOS) || os(tvOS) || os(visionOS))
  #error("VoxeliaMedical supports only macOS, iOS, tvOS and visionOS.")
#endif

import VoxeliaCore
import VoxeliaImaging

public enum MedicalSegmentationEditingRefusal: String, CaseIterable, Error, Sendable {
  case additionalStorageLimitExceeded = "VOX-MED-EDIT-001"
}

/// Immutable source-bound membership revision. Core owns all voxel mutation.
/// Coverage is preserved unless the producer explicitly supplies revised assessment;
/// an included voxel outside that assessment refuses, never silently expands it.
/// Author/reviewer policy, history, gestures and publication remain host-owned.
public struct MedicalSegmentationEditingPlan: Sendable {
  /// Logical retained output payload, conservatively counting shared assessment.
  public let retainedMaskBytes: Int
  /// Peak new packed payload: edited membership plus temporary subset validation.
  /// Caller-owned source, original segment, edit array and supplied coverage are extra.
  public let additionalMaskBytes: Int
  private let source: MedicalReformatSource
  private let segment: MedicalBinarySegment
  private let edits: [VoxelMembershipEdit]
  private let coverage: MedicalSegmentationCoverage
  private let provenance: VoxeliaOpaqueIdentity
  private let maximumEdits: Int
  private let validationBytes: Int

  public init(source: MedicalReformatSource, segment: MedicalBinarySegment,
    edits: [VoxelMembershipEdit], coverage: MedicalSegmentationCoverage? = nil,
    provenanceIdentity: VoxeliaOpaqueIdentity, maximumEdits: Int,
    maximumAdditionalMaskBytes: Int, maximumRetainedMaskBytes: Int) throws {
    try Task.checkCancellation()
    guard maximumEdits >= 0, maximumAdditionalMaskBytes >= 0, maximumRetainedMaskBytes >= 0 else {
      throw MedicalSegmentationRefusal.invalidLimits
    }
    guard edits.count <= maximumEdits else { throw BinaryMaskEditingError.editLimitExceeded }
    try segment.reference.validate(.init(source: source))
    let geometry = try source.field.requireSourceVolume().geometry
    guard segment.mask.geometry == geometry else { throw MedicalSegmentationRefusal.geometryMismatch }
    let coverage = coverage ?? segment.coverage
    let validation: Int
    let assessmentBytes: Int
    switch coverage {
    case .completeSource:
      validation = 0
      assessmentBytes = 0
    case .assessedVoxels(let assessment):
      guard assessment.geometry == geometry else { throw MedicalSegmentationRefusal.geometryMismatch }
      validation = segment.mask.storage.count
      assessmentBytes = assessment.storage.count
    }
    let retained = segment.mask.storage.count.addingReportingOverflow(assessmentBytes)
    guard !retained.overflow, retained.partialValue <= maximumRetainedMaskBytes else {
      throw MedicalSegmentationRefusal.retainedMaskLimitExceeded
    }
    let additional = (edits.isEmpty ? 0 : segment.mask.storage.count).addingReportingOverflow(validation)
    guard !additional.overflow, additional.partialValue <= maximumAdditionalMaskBytes else {
      throw MedicalSegmentationEditingRefusal.additionalStorageLimitExceeded
    }
    var encoder = CanonicalDigestEncoder(domain: try .init("voxelia.medical.segment-edit.v1"))
    encoder.append(segment.contentIdentity)
    encoder.append(provenanceIdentity.digest)
    self.provenance = try .init(domain: .init("voxelia.medical.segment-edit-provenance.v1"),
      canonicalPayload: encoder.finalize().bytes)
    self.source = source
    self.segment = segment
    self.edits = edits
    self.coverage = coverage
    self.maximumEdits = maximumEdits
    validationBytes = validation
    retainedMaskBytes = retained.partialValue
    additionalMaskBytes = additional.partialValue
  }

  /// Returns one fully validated candidate. No live segment is changed on refusal.
  public func execute() throws -> MedicalBinarySegment {
    try Task.checkCancellation()
    let mask = try segment.mask.applying(edits, maximumEdits: maximumEdits,
      budget: .init(maximumBytes: segment.mask.storage.count))
    return try MedicalBinarySegment(identifier: segment.identifier, reference: segment.reference,
      source: source, mask: mask, coverage: coverage, provenanceIdentity: provenance,
      maximumValidationBytes: validationBytes, role: segment.role)
  }
}
