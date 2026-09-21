// SPDX-License-Identifier: MIT

import VoxeliaCore
import VoxeliaImaging
import VoxeliaSpatial

/// Interpreted producer meaning, not a source-format attribute or binary decision.
public enum MedicalFractionalSegmentationMeaning: String, Hashable, Sendable {
  case probability
  case occupancy
}

public enum MedicalFractionalSegmentationRefusal: String, Error, Sendable {
  case unsupportedNumeratorRepresentation = "VOX-MED-FRACTIONAL-001"
  case invalidMaximum = "VOX-MED-FRACTIONAL-002"
  case numeratorExceedsMaximum = "VOX-MED-FRACTIONAL-003"
  case retainedPayloadLimitExceeded = "VOX-MED-FRACTIONAL-004"
}

/// Exact ratio at an assessed voxel. No threshold or normalization is implicit.
public struct MedicalFractionalValue: Hashable, Sendable {
  public let numerator: UInt8
  public let maximum: UInt16
  public let meaning: MedicalFractionalSegmentationMeaning
}

public enum MedicalFractionalSample: Hashable, Sendable {
  case outsideSource
  case unassessed
  case assessed(MedicalFractionalValue)
}

/// Descriptive statistics of assessed integer numerators, not binary membership,
/// expected tissue volume or measurement uncertainty. Divide by the explicit
/// maximum only when the consumer requests dimensionless fractional interpretation.
/// The numerical result is Core's floating-point reduction, not an exact rational sum.
public struct MedicalFractionalStatistics: Sendable {
  public let reference: MedicalSegmentationReference
  public let segmentIdentity: VoxeliaDigest
  public let meaning: MedicalFractionalSegmentationMeaning
  public let maximum: UInt16
  public let assessedVoxelCount: Int
  public let sourceVoxelCount: Int
  public let numerical: ScalarVolumeStatisticsResult
}

/// Independent fractional segments on one original source. Canonical ordering
/// binds set identity, not display priority. Different meanings and denominators
/// remain explicit per segment; no overlap winner or combined probability is inferred.
public struct MedicalFractionalSegmentation: Sendable {
  public let reference: MedicalSegmentationReference
  public let segments: [MedicalFractionalSegment]
  public let retainedPayloadBytes: Int
  public let contentIdentity: VoxeliaDigest

  public init(source: MedicalReformatSource, segments: [MedicalFractionalSegment],
    maximumSegments: Int, maximumRetainedPayloadBytes: Int) throws {
    try Task.checkCancellation()
    guard maximumSegments >= 0, maximumRetainedPayloadBytes >= 0 else {
      throw MedicalSegmentationRefusal.invalidLimits
    }
    guard segments.count <= maximumSegments else { throw MedicalSegmentationRefusal.segmentLimitExceeded }
    let reference = MedicalSegmentationReference(source: source)
    var identifiers = Set<MedicalSemanticIdentifier>()
    var retained = 0
    for segment in segments {
      try Task.checkCancellation()
      try reference.validate(segment.reference)
      guard identifiers.insert(segment.identifier).inserted else {
        throw MedicalSegmentationRefusal.duplicateSegmentIdentifier
      }
      let sum = retained.addingReportingOverflow(segment.retainedPayloadBytes)
      guard !sum.overflow, sum.partialValue <= maximumRetainedPayloadBytes else {
        throw MedicalFractionalSegmentationRefusal.retainedPayloadLimitExceeded
      }
      retained = sum.partialValue
    }
    self.reference = reference
    self.segments = segments.sorted { $0.identifier.rawValue < $1.identifier.rawValue }
    retainedPayloadBytes = retained
    var encoder = CanonicalDigestEncoder(domain: try .init("voxelia.medical.fractional-segmentation.v1"))
    reference.append(to: &encoder)
    encoder.append(UInt64(segments.count))
    for segment in self.segments { encoder.append(segment.contentIdentity) }
    contentIdentity = encoder.finalize()
    try Task.checkCancellation()
  }
}

/// Source-bound unsigned eight-bit fractional values with independent assessment.
/// Probability is not occupancy and neither grants binary membership, a physical
/// volume estimate, review acceptance or an active display policy.
public struct MedicalFractionalSegment: Sendable {
  public let identifier: MedicalSemanticIdentifier
  public let reference: MedicalSegmentationReference
  public let numerators: NativeScalarVolume
  public let coverage: MedicalSegmentationCoverage
  public let meaning: MedicalFractionalSegmentationMeaning
  public let maximum: UInt16
  public let provenanceIdentity: VoxeliaOpaqueIdentity
  public let contentIdentity: VoxeliaDigest
  public let assessedVoxelCount: Int
  public let retainedPayloadBytes: Int
  private let sampler: ScalarVolumeSampler
  private let assessmentSampler: BinaryVoxelMaskSampler?

  /// Producer/host budgets input allocation separately. Core scans the complete
  /// numerator grid under maximumValidationVoxels; no per-voxel scratch is added.
  /// Unassessed placeholders must be in range but never acquire assessed meaning.
  public init(identifier: MedicalSemanticIdentifier, reference: MedicalSegmentationReference,
    source: MedicalReformatSource, numerators: NativeScalarVolume,
    coverage: MedicalSegmentationCoverage, meaning: MedicalFractionalSegmentationMeaning,
    maximum: UInt16, provenanceIdentity: VoxeliaOpaqueIdentity,
    maximumRetainedPayloadBytes: Int, maximumValidationVoxels: Int) throws {
    try Task.checkCancellation()
    guard maximumRetainedPayloadBytes >= 0, maximumValidationVoxels >= 0 else {
      throw MedicalSegmentationRefusal.invalidLimits
    }
    try reference.validate(.init(source: source))
    let geometry = try source.field.requireSourceVolume().geometry
    guard numerators.geometry == geometry else { throw MedicalSegmentationRefusal.geometryMismatch }
    guard maximum > 0, maximum <= 255 else { throw MedicalFractionalSegmentationRefusal.invalidMaximum }
    guard numerators.layout.encoding == .unsignedInteger8,
      numerators.layout.components == [.scalar],
      numerators.significantBits == .fullWidth(for: .unsignedInteger8),
      numerators.calibration == .identity, numerators.storedValueExclusion == .none else {
      throw MedicalFractionalSegmentationRefusal.unsupportedNumeratorRepresentation
    }
    let assessed: Int
    let coverageBytes: Int
    let assessmentSampler: BinaryVoxelMaskSampler?
    switch coverage {
    case .completeSource:
      assessed = geometry.dimensions.voxelCount
      coverageBytes = 0
      assessmentSampler = nil
    case let .assessedVoxels(mask):
      guard mask.geometry == geometry else { throw MedicalSegmentationRefusal.geometryMismatch }
      assessed = mask.selectedVoxelCount
      coverageBytes = mask.storage.count
      assessmentSampler = try .init(mask: mask)
    }
    let retained = numerators.storage.count.addingReportingOverflow(coverageBytes)
    guard !retained.overflow, retained.partialValue <= maximumRetainedPayloadBytes else {
      throw MedicalFractionalSegmentationRefusal.retainedPayloadLimitExceeded
    }
    let statistics = try ScalarVolumeStatistics.execute(
      .init(field: .init(sourceVolume: numerators), values: .stored),
      budget: .init(maximumVoxelCount: maximumValidationVoxels))
    guard let range = statistics.statistics, range.maximum <= Double(maximum) else {
      throw MedicalFractionalSegmentationRefusal.numeratorExceedsMaximum
    }
    self.identifier = identifier
    self.reference = reference
    self.numerators = numerators
    self.coverage = coverage
    self.meaning = meaning
    self.maximum = maximum
    self.provenanceIdentity = provenanceIdentity
    self.assessedVoxelCount = assessed
    self.retainedPayloadBytes = retained.partialValue
    self.sampler = try .init(volume: numerators)
    self.assessmentSampler = assessmentSampler
    var encoder = CanonicalDigestEncoder(domain: try .init("voxelia.medical.fractional-segment.v1"))
    encoder.append(identifier.rawValue)
    reference.append(to: &encoder)
    encoder.append(numerators.contentIdentity)
    encoder.append(meaning.rawValue)
    encoder.append(UInt64(maximum))
    encoder.append(provenanceIdentity.digest)
    switch coverage {
    case .completeSource: encoder.append("complete-source")
    case let .assessedVoxels(mask):
      encoder.append("assessed-voxels")
      encoder.append(mask.fieldIdentity)
    }
    contentIdentity = encoder.finalize()
    try Task.checkCancellation()
  }

  /// Core selects the exact nearest voxel. Coverage is tested before reading its
  /// numerator, so assessed zero and an unassessed placeholder stay distinct.
  public func sample(atWorldPoint point: FinitePoint3D,
    reference queryReference: MedicalSegmentationReference) throws -> MedicalFractionalSample {
    try Task.checkCancellation()
    try reference.validate(queryReference)
    let index = sampler.nearestVoxelIndices(atWorldPoint: point)
    guard let x = index.x, let y = index.y, let z = index.z else { return .outsideSource }
    if let assessmentSampler, try assessmentSampler.contains(atWorldPoint: point) != true {
      return .unassessed
    }
    let numerator = try numerators.storedInteger(x: x, y: y, z: z)
    return .assessed(.init(numerator: UInt8(numerator), maximum: maximum, meaning: meaning))
  }

  /// Core visits the bounded original grid and reduces only assessed samples.
  /// An empty assessment returns absent statistics, never a zero-valued finding.
  /// Hosts own asynchronous execution, input lifetime and publication.
  public func statistics(maximumVoxelCount: Int) throws -> MedicalFractionalStatistics {
    try Task.checkCancellation()
    let mask: BinaryVoxelMask?
    switch coverage {
    case .completeSource: mask = nil
    case let .assessedVoxels(assessment): mask = assessment
    }
    let numerical = try ScalarVolumeStatistics.execute(
      .init(field: .init(sourceVolume: numerators), values: .stored, mask: mask),
      budget: .init(maximumVoxelCount: maximumVoxelCount))
    try Task.checkCancellation()
    return .init(reference: reference, segmentIdentity: contentIdentity, meaning: meaning,
      maximum: maximum, assessedVoxelCount: assessedVoxelCount,
      sourceVoxelCount: numerators.geometry.dimensions.voxelCount, numerical: numerical)
  }
}
