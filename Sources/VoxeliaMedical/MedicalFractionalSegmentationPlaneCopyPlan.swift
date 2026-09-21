// SPDX-License-Identifier: MIT
#if !arch(arm64)
  #error("VoxeliaMedical supports ARM64 only.")
#endif
#if !(os(macOS) || os(iOS) || os(tvOS) || os(visionOS))
  #error("VoxeliaMedical supports only Apple operating systems.")
#endif
import VoxeliaCore
import VoxeliaImaging

/// Same-source derived coverage: copy exact numerators AND assessment. Unknown
/// remains unknown even when its stored placeholder is nonzero. This grants no
/// registration, interpolation, combined probability or review acceptance.
public struct MedicalFractionalSegmentationPlaneCopyPlan: Sendable {
  public let retainedPayloadBytes: Int
  public let additionalPayloadBytes: Int
  private let source: MedicalReformatSource
  private let segment: MedicalFractionalSegment
  private let request: ScalarBytePlaneCopy
  private let provenance: VoxeliaOpaqueIdentity
  private let maximumPlanes: Int
  private let maximumAssignmentsPerField: Int
  private let maximumValidationVoxels: Int

  /// Work ceiling covers the aggregate numerator and explicit assessment copies.
  /// Caller-owned input and destination-index storage are additional to new payload.
  public init(source: MedicalReformatSource, segment: MedicalFractionalSegment,
    request: ScalarBytePlaneCopy, provenanceIdentity: VoxeliaOpaqueIdentity,
    maximumPlanes: Int, maximumVoxelAssignments: Int,
    maximumAdditionalPayloadBytes: Int, maximumRetainedPayloadBytes: Int,
    maximumValidationVoxels: Int) throws {
    try Task.checkCancellation()
    guard maximumPlanes >= 0, maximumVoxelAssignments >= 0, maximumAdditionalPayloadBytes >= 0,
      maximumRetainedPayloadBytes >= 0, maximumValidationVoxels >= 0 else {
      throw MedicalSegmentationRefusal.invalidLimits
    }
    guard request.destinationIndices.count <= maximumPlanes else { throw ScalarBytePlaneCopyError.planeLimitExceeded }
    try segment.reference.validate(.init(source: source))
    let geometry = try source.field.requireSourceVolume().geometry
    guard segment.numerators.geometry == geometry else { throw MedicalSegmentationRefusal.geometryMismatch }
    guard geometry.dimensions.voxelCount <= maximumValidationVoxels else { throw ScalarVolumeStatisticsError.budgetExceeded }
    guard segment.retainedPayloadBytes <= maximumRetainedPayloadBytes else {
      throw MedicalFractionalSegmentationRefusal.retainedPayloadLimitExceeded
    }
    let copies: Int
    switch segment.coverage {
    case .completeSource: copies = 1
    case .assessedVoxels(let mask):
      guard mask.geometry == geometry else { throw MedicalSegmentationRefusal.geometryMismatch }
      copies = 2
    }
    let additional = request.destinationIndices.isEmpty ? 0 : segment.retainedPayloadBytes
    guard additional <= maximumAdditionalPayloadBytes else {
      throw MedicalSegmentationEditingRefusal.additionalStorageLimitExceeded
    }
    self.source = source
    self.segment = segment
    self.request = request
    provenance = provenanceIdentity
    self.maximumPlanes = maximumPlanes
    maximumAssignmentsPerField = maximumVoxelAssignments / copies
    self.maximumValidationVoxels = maximumValidationVoxels
    retainedPayloadBytes = segment.retainedPayloadBytes
    additionalPayloadBytes = additional
  }

  public func execute() throws -> MedicalFractionalSegment {
    try Task.checkCancellation()
    let numerators = try segment.numerators.copyingPlane(request, maximumPlanes: maximumPlanes,
      maximumVoxelAssignments: maximumAssignmentsPerField,
      budget: .init(maximumBytes: additionalPayloadBytes))
    let coverage: MedicalSegmentationCoverage
    switch segment.coverage {
    case .completeSource: coverage = .completeSource
    case .assessedVoxels(let mask):
      let copy = BinaryMaskPlaneCopy(axis: request.axis, sourceIndex: request.sourceIndex,
        destinationIndices: request.destinationIndices)
      coverage = .assessedVoxels(try mask.copyingPlane(copy, maximumPlanes: maximumPlanes,
        maximumVoxelAssignments: maximumAssignmentsPerField,
        budget: .init(maximumBytes: request.destinationIndices.isEmpty ? 0 : mask.storage.count)))
    }
    var encoder = CanonicalDigestEncoder(domain: try .init("voxelia.medical.fractional-plane-copy.v1"))
    encoder.append(segment.contentIdentity); encoder.append(provenance.digest)
    encoder.append(numerators.sourceIdentity.digest)
    return try MedicalFractionalSegment(identifier: segment.identifier, reference: segment.reference,
      source: source, numerators: numerators, coverage: coverage, meaning: segment.meaning,
      maximum: segment.maximum, provenanceIdentity: .init(domain: .init("voxelia.medical.fractional-copy-provenance.v1"),
        canonicalPayload: encoder.finalize().bytes), maximumRetainedPayloadBytes: retainedPayloadBytes,
      maximumValidationVoxels: maximumValidationVoxels)
  }
}
