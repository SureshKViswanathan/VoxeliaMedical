// SPDX-License-Identifier: MIT
#if !arch(arm64)
  #error("VoxeliaMedical supports ARM64 only.")
#endif
#if !(os(macOS) || os(iOS) || os(tvOS) || os(visionOS))
  #error("VoxeliaMedical supports only macOS, iOS, tvOS and visionOS.")
#endif

import VoxeliaCore
import VoxeliaImaging

public enum MedicalVolumeStatisticsRefusal: String, CaseIterable, Error, Sendable {
  case valueDomainMismatch = "VOX-MED-STAT-001"
  case emptyPopulation = "VOX-MED-STAT-002"
}

/// Original source or positive segment membership, in the explicitly requested
/// interpreted numerical domain. No display mapping, reduced field, interpolation
/// or inferred unit participates. Core owns all sampling and statistical reduction.
public struct MedicalVolumeStatisticsPlan: Sendable {
  public let reference: MedicalSegmentationReference
  public let request: ScalarVolumeStatisticsRequest
  public let outputValueDomain: ScalarValueDomainDescriptor
  public let segmentIdentity: VoxeliaDigest?
  /// Nil for whole-source statistics without a segmentation assessment. Numerical
  /// inclusion does not establish anatomical assessment or whole-organ coverage.
  public let assessedVoxelCount: Int?
  public let footprint: ScalarVolumeStatisticsFootprint
  public let contentIdentity: VoxeliaDigest
  private let budget: ScalarVolumeStatisticsBudget

  public init(source: MedicalReformatSource, valueDomain: ScalarValueDomainDescriptor,
    segment: MedicalBinarySegment? = nil, budget: ScalarVolumeStatisticsBudget) throws {
    try Task.checkCancellation()
    _ = try source.field.requireSourceVolume()
    guard valueDomain == source.valuePipeline.outputDomain else {
      throw MedicalVolumeStatisticsRefusal.valueDomainMismatch
    }
    let reference = MedicalSegmentationReference(source: source)
    if let segment { try reference.validate(segment.reference) }
    let request = try ScalarVolumeStatisticsRequest(field: source.field,
      values: .pipeline(source.valuePipeline), mask: segment?.mask)
    footprint = try ScalarVolumeStatistics.preflight(request, budget: budget)
    self.reference = reference
    self.request = request
    self.budget = budget
    outputValueDomain = valueDomain
    segmentIdentity = segment?.contentIdentity
    assessedVoxelCount = segment?.assessedVoxelCount
    var encoder = CanonicalDigestEncoder(domain: try .init("voxelia.medical.volume-statistics.v1"))
    reference.append(to: &encoder)
    encoder.append(request.contentIdentity)
    encoder.append(segment != nil)
    if let segment { encoder.append(segment.contentIdentity) }
    contentIdentity = encoder.finalize()
  }

  /// Hosts own asynchronous execution, resource admission, cancellation and
  /// publication. Empty numerical inclusion is a valid result with explicit counts.
  public func summarize() throws -> MedicalVolumeStatistics {
    let numerical = try ScalarVolumeStatistics.execute(request, budget: budget)
    try Task.checkCancellation()
    return .init(reference: reference, outputValueDomain: outputValueDomain,
      segmentIdentity: segmentIdentity, assessedVoxelCount: assessedVoxelCount,
      planIdentity: contentIdentity, numerical: numerical)
  }
}

/// Descriptive population statistics. The standard deviation is spread of the
/// included population, never standard uncertainty of a measurement or its mean.
/// Medical numerical-domain evidence is preserved even for an empty result.
public struct MedicalVolumeStatistics: Sendable {
  public let reference: MedicalSegmentationReference
  public let outputValueDomain: ScalarValueDomainDescriptor
  public let segmentIdentity: VoxeliaDigest?
  public let assessedVoxelCount: Int?
  public let planIdentity: VoxeliaDigest
  public let numerical: ScalarVolumeStatisticsResult
}
