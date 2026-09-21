// SPDX-License-Identifier: MIT
#if !arch(arm64)
  #error("VoxeliaMedical supports ARM64 only.")
#endif
#if !(os(macOS) || os(iOS) || os(tvOS) || os(visionOS))
  #error("VoxeliaMedical supports only Apple operating systems.")
#endif

import VoxeliaCore
import VoxeliaImaging

/// Explicit same-source index-plane replacement of both membership and assessment.
/// Unknown source voxels remain unknown at the destination, including when their
/// membership bit is clear. This is derived coverage, not a reviewer acceptance.
/// Core alone copies packed bits; the host owns target selection and transactions.
public struct MedicalSegmentationPlaneCopyPlan: Sendable {
  public let retainedMaskBytes: Int
  /// Peak new packed payload, including the final membership-subset check.
  /// Caller-owned source/segment and destination-index storage are additional.
  public let additionalMaskBytes: Int
  private let source: MedicalReformatSource
  private let segment: MedicalBinarySegment
  private let request: BinaryMaskPlaneCopy
  private let provenance: VoxeliaOpaqueIdentity
  private let maximumPlanes: Int
  private let maximumAssignmentsPerMask: Int
  private let validationBytes: Int

  /// maximumVoxelAssignments bounds the aggregate membership and assessment work.
  /// Complete-source coverage needs one copy; explicit coverage needs two copies.
  public init(source: MedicalReformatSource, segment: MedicalBinarySegment,
    request: BinaryMaskPlaneCopy, provenanceIdentity: VoxeliaOpaqueIdentity,
    maximumPlanes: Int, maximumVoxelAssignments: Int,
    maximumAdditionalMaskBytes: Int, maximumRetainedMaskBytes: Int) throws {
    try Task.checkCancellation()
    guard maximumPlanes >= 0, maximumVoxelAssignments >= 0,
      maximumAdditionalMaskBytes >= 0, maximumRetainedMaskBytes >= 0 else {
      throw MedicalSegmentationRefusal.invalidLimits
    }
    guard request.destinationIndices.count <= maximumPlanes else {
      throw BinaryMaskPlaneCopyError.planeLimitExceeded
    }
    try segment.reference.validate(.init(source: source))
    let geometry = try source.field.requireSourceVolume().geometry
    guard segment.mask.geometry == geometry else { throw MedicalSegmentationRefusal.geometryMismatch }
    let copies: Int
    let validation: Int
    switch segment.coverage {
    case .completeSource:
      copies = 1
      validation = 0
    case .assessedVoxels(let assessment):
      guard assessment.geometry == geometry else { throw MedicalSegmentationRefusal.geometryMismatch }
      copies = 2
      validation = segment.mask.storage.count
    }
    guard segment.retainedMaskBytes <= maximumRetainedMaskBytes else {
      throw MedicalSegmentationRefusal.retainedMaskLimitExceeded
    }
    let output = segment.mask.storage.count.multipliedReportingOverflow(
      by: request.destinationIndices.isEmpty ? 0 : copies)
    let additional = output.partialValue.addingReportingOverflow(validation)
    guard !output.overflow, !additional.overflow,
      additional.partialValue <= maximumAdditionalMaskBytes else {
      throw MedicalSegmentationEditingRefusal.additionalStorageLimitExceeded
    }
    var encoder = CanonicalDigestEncoder(domain: try .init("voxelia.medical.segment-plane-copy.v1"))
    encoder.append(segment.contentIdentity)
    encoder.append(provenanceIdentity.digest)
    provenance = try .init(domain: .init("voxelia.medical.segment-plane-copy-provenance.v1"),
      canonicalPayload: encoder.finalize().bytes)
    self.source = source
    self.segment = segment
    self.request = request
    self.maximumPlanes = maximumPlanes
    maximumAssignmentsPerMask = maximumVoxelAssignments / copies
    validationBytes = validation
    retainedMaskBytes = segment.retainedMaskBytes
    additionalMaskBytes = additional.partialValue
  }

  /// Returns a fully validated immutable candidate; refusal never changes input.
  public func execute() throws -> MedicalBinarySegment {
    try Task.checkCancellation()
    let membership = try segment.mask.copyingPlane(request, maximumPlanes: maximumPlanes,
      maximumVoxelAssignments: maximumAssignmentsPerMask,
      budget: .init(maximumBytes: segment.mask.storage.count))
    let coverage: MedicalSegmentationCoverage
    switch segment.coverage {
    case .completeSource:
      coverage = .completeSource
    case .assessedVoxels(let assessment):
      coverage = .assessedVoxels(try assessment.copyingPlane(request, maximumPlanes: maximumPlanes,
        maximumVoxelAssignments: maximumAssignmentsPerMask,
        budget: .init(maximumBytes: assessment.storage.count)))
    }
    try Task.checkCancellation()
    return try MedicalBinarySegment(identifier: segment.identifier, reference: segment.reference,
      source: source, mask: membership, coverage: coverage, provenanceIdentity: provenance,
      maximumValidationBytes: validationBytes, role: segment.role)
  }
}
