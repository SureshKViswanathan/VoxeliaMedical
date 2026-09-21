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

public enum MedicalSegmentationRefusal: String, CaseIterable, Error, Sendable {
  case sourceMismatch = "VOX-MED-SEG-001"
  case coordinateSpaceMismatch = "VOX-MED-SEG-002"
  case coordinateConventionMismatch = "VOX-MED-SEG-003"
  case geometryMismatch = "VOX-MED-SEG-004"
  case selectionOutsideCoverage = "VOX-MED-SEG-005"
  case invalidLimits = "VOX-MED-SEG-006"
  case segmentLimitExceeded = "VOX-MED-SEG-007"
  case retainedMaskLimitExceeded = "VOX-MED-SEG-008"
  case duplicateSegmentIdentifier = "VOX-MED-SEG-009"
  case unrepresentableVolume = "VOX-MED-SEG-010"
}

/// Interpreted applicability supplied by an ingress or segmentation producer.
/// Matching array dimensions do not establish this reference. The host must
/// authenticate its association with the segment; this value cannot infer it
/// from mask bytes. A different acquisition requires explicit external alignment.
public struct MedicalSegmentationReference: Hashable, Sendable {
  public let sourceFieldIdentity: VoxeliaDigest
  public let coordinateSpaceIdentity: VoxeliaOpaqueIdentity
  public let convention: MedicalCoordinateConvention

  public init(sourceFieldIdentity: VoxeliaDigest, coordinateSpaceIdentity: VoxeliaOpaqueIdentity,
    convention: MedicalCoordinateConvention) {
    self.sourceFieldIdentity = sourceFieldIdentity
    self.coordinateSpaceIdentity = coordinateSpaceIdentity
    self.convention = convention
  }

  public init(source: MedicalReformatSource) {
    self.init(sourceFieldIdentity: source.field.fieldIdentity,
      coordinateSpaceIdentity: source.coordinateSpaceIdentity, convention: source.convention)
  }

  func validate(_ other: Self) throws {
    guard sourceFieldIdentity == other.sourceFieldIdentity else { throw MedicalSegmentationRefusal.sourceMismatch }
    guard coordinateSpaceIdentity == other.coordinateSpaceIdentity else {
      throw MedicalSegmentationRefusal.coordinateSpaceMismatch
    }
    guard convention == other.convention else { throw MedicalSegmentationRefusal.coordinateConventionMismatch }
  }

  func append(to encoder: inout CanonicalDigestEncoder) {
    encoder.append(sourceFieldIdentity)
    encoder.append(coordinateSpaceIdentity.digest)
    encoder.append(convention.identifier.rawValue)
    for direction in [convention.positiveX, convention.positiveY, convention.positiveZ] {
      encoder.append(direction.rawValue)
    }
  }
}

/// Assessment coverage is independent of positive membership. Missing frames or
/// unassessed voxels must use an explicit coverage mask, including empty coverage.
public enum MedicalSegmentationCoverage: Hashable, Sendable {
  case completeSource
  case assessedVoxels(BinaryVoxelMask)
}

public enum MedicalSegmentMembership: String, Hashable, Sendable {
  case outsideSource, unassessed, excluded, included
}

/// Explicit producer-supplied meaning, independent of positive membership and
/// assessment. It does not select visibility or establish a clinical finding.
public enum MedicalSegmentRole: String, Hashable, Sendable {
  case region
  case background
}

/// One binary segment, admitted on the exact original source grid. Overlapping
/// segments remain independent. Empty segments are valid, and no categorical
/// number is implicitly background. Scalar samples and gradients remain intact.
/// Geometry in MedicalReformatSource is already interpreted in millimetres.
public struct MedicalBinarySegment: Sendable {
  public let identifier: MedicalSemanticIdentifier
  public let reference: MedicalSegmentationReference
  public let mask: BinaryVoxelMask
  public let coverage: MedicalSegmentationCoverage
  public let provenanceIdentity: VoxeliaOpaqueIdentity
  public let role: MedicalSegmentRole
  public let contentIdentity: VoxeliaDigest
  public let assessedVoxelCount: Int
  /// Logical packed payload retained by this segment. Shared buffers are counted
  /// conservatively per role; allocator metadata and caller-owned input are extra.
  public let retainedMaskBytes: Int
  private let membershipSampler: BinaryVoxelMaskSampler
  private let coverageSampler: BinaryVoxelMaskSampler?

  /// maximumValidationBytes bounds the temporary packed subset-check result.
  /// The producer remains responsible for budgeting input masks before allocation.
  public init(identifier: MedicalSemanticIdentifier, reference: MedicalSegmentationReference,
    source: MedicalReformatSource, mask: BinaryVoxelMask, coverage: MedicalSegmentationCoverage,
    provenanceIdentity: VoxeliaOpaqueIdentity, maximumValidationBytes: Int,
    role: MedicalSegmentRole = .region) throws {
    try Task.checkCancellation()
    guard maximumValidationBytes >= 0 else { throw MedicalSegmentationRefusal.invalidLimits }
    try reference.validate(.init(source: source))
    let geometry = try source.field.requireSourceVolume().geometry
    guard mask.geometry == geometry else { throw MedicalSegmentationRefusal.geometryMismatch }
    let assessed: Int
    let retained: Int
    let coverageSampler: BinaryVoxelMaskSampler?
    switch coverage {
    case .completeSource:
      assessed = geometry.dimensions.voxelCount
      retained = mask.storage.count
      coverageSampler = nil
    case let .assessedVoxels(assessment):
      guard assessment.geometry == geometry else { throw MedicalSegmentationRefusal.geometryMismatch }
      let outside = try mask.combining(assessment, operation: .subtract,
        budget: .init(maximumBytes: maximumValidationBytes))
      guard outside.selectedVoxelCount == 0 else { throw MedicalSegmentationRefusal.selectionOutsideCoverage }
      let count = mask.storage.count.addingReportingOverflow(assessment.storage.count)
      guard !count.overflow else { throw MedicalSegmentationRefusal.retainedMaskLimitExceeded }
      retained = count.partialValue
      assessed = assessment.selectedVoxelCount
      coverageSampler = try BinaryVoxelMaskSampler(mask: assessment)
    }
    self.identifier = identifier
    self.reference = reference
    self.mask = mask
    self.coverage = coverage
    self.provenanceIdentity = provenanceIdentity
    self.role = role
    assessedVoxelCount = assessed
    retainedMaskBytes = retained
    membershipSampler = try BinaryVoxelMaskSampler(mask: mask)
    self.coverageSampler = coverageSampler
    // Default region identity remains byte-for-byte compatible with prior
    // documents. Explicit background has a separate semantic domain.
    let domain = role == .region ? "voxelia.medical.binary-segment.v1"
      : "voxelia.medical.background-segment.v1"
    var encoder = CanonicalDigestEncoder(domain: try VoxeliaDigestDomain(domain))
    encoder.append(identifier.rawValue)
    reference.append(to: &encoder)
    encoder.append(mask.fieldIdentity)
    encoder.append(provenanceIdentity.digest)
    switch coverage {
    case .completeSource: encoder.append("complete-source")
    case let .assessedVoxels(assessment):
      encoder.append("assessed-voxels")
      encoder.append(assessment.fieldIdentity)
    }
    contentIdentity = encoder.finalize()
    try Task.checkCancellation()
  }

  /// Uses Core's categorical nearest-neighbour rule, including half-open voxel
  /// support. A foreign reference refuses before accessing mask samples.
  public func membership(atWorldPoint point: FinitePoint3D,
    reference queryReference: MedicalSegmentationReference) throws -> MedicalSegmentMembership {
    try reference.validate(queryReference)
    guard let selected = try membershipSampler.contains(atWorldPoint: point) else { return .outsideSource }
    if let coverageSampler, try coverageSampler.contains(atWorldPoint: point) != true { return .unassessed }
    return selected ? .included : .excluded
  }

  /// Discrete selected-voxel volume, not a tissue-boundary or whole-organ estimate.
  /// Partial assessment stays explicit. The caller supplies uncertainty; none is
  /// inferred from a binary edge or source spacing.
  public func volume(standardUncertaintyCubicMM: Double) throws -> MedicalSegmentVolume {
    let spacing = mask.geometry.spacing
    let voxelVolume = spacing.x * spacing.y * spacing.z
    guard voxelVolume.isFinite, voxelVolume > 0 else { throw MedicalSegmentationRefusal.unrepresentableVolume }
    let value = Double(mask.selectedVoxelCount) * voxelVolume
    guard value.isFinite, mask.selectedVoxelCount == 0 || value > 0 else {
      throw MedicalSegmentationRefusal.unrepresentableVolume
    }
    return try MedicalSegmentVolume(measurement: .init(value: value,
      standardUncertainty: standardUncertaintyCubicMM, unit: .cubicMillimeter),
      selectedVoxelCount: mask.selectedVoxelCount, assessedVoxelCount: assessedVoxelCount,
      sourceVoxelCount: mask.geometry.dimensions.voxelCount, segmentIdentity: contentIdentity)
  }
}

public struct MedicalSegmentVolume: Hashable, Sendable {
  public let measurement: MedicalMeasurement
  public let selectedVoxelCount: Int
  public let assessedVoxelCount: Int
  public let sourceVoxelCount: Int
  public let segmentIdentity: VoxeliaDigest
  public var coversCompleteSource: Bool { assessedVoxelCount == sourceVoxelCount }
  fileprivate init(measurement: MedicalMeasurement, selectedVoxelCount: Int,
    assessedVoxelCount: Int, sourceVoxelCount: Int, segmentIdentity: VoxeliaDigest) {
    self.measurement = measurement
    self.selectedVoxelCount = selectedVoxelCount
    self.assessedVoxelCount = assessedVoxelCount
    self.sourceVoxelCount = sourceVoxelCount
    self.segmentIdentity = segmentIdentity
  }
}

/// A bounded set of source-compatible segments. Canonical identifier ordering
/// establishes stable identity, not display priority. The application selects
/// visibility and presentation; no overlap winner is inferred here.
public struct MedicalSegmentation: Sendable {
  public let reference: MedicalSegmentationReference
  public let segments: [MedicalBinarySegment]
  public let retainedMaskBytes: Int
  public let contentIdentity: VoxeliaDigest

  public init(source: MedicalReformatSource, segments: [MedicalBinarySegment],
    maximumSegments: Int, maximumRetainedMaskBytes: Int) throws {
    try Task.checkCancellation()
    guard maximumSegments >= 0, maximumRetainedMaskBytes >= 0 else { throw MedicalSegmentationRefusal.invalidLimits }
    guard segments.count <= maximumSegments else { throw MedicalSegmentationRefusal.segmentLimitExceeded }
    let reference = MedicalSegmentationReference(source: source)
    var identifiers = Set<MedicalSemanticIdentifier>()
    var retained = 0
    for segment in segments {
      try Task.checkCancellation()
      try reference.validate(segment.reference)
      guard identifiers.insert(segment.identifier).inserted else { throw MedicalSegmentationRefusal.duplicateSegmentIdentifier }
      let count = retained.addingReportingOverflow(segment.retainedMaskBytes)
      guard !count.overflow, count.partialValue <= maximumRetainedMaskBytes else {
        throw MedicalSegmentationRefusal.retainedMaskLimitExceeded
      }
      retained = count.partialValue
    }
    self.reference = reference
    self.segments = segments.sorted { $0.identifier.rawValue < $1.identifier.rawValue }
    retainedMaskBytes = retained
    var encoder = CanonicalDigestEncoder(domain: try VoxeliaDigestDomain("voxelia.medical.segmentation.v1"))
    reference.append(to: &encoder)
    encoder.append(UInt64(segments.count))
    for segment in self.segments { encoder.append(segment.contentIdentity) }
    contentIdentity = encoder.finalize()
    try Task.checkCancellation()
  }
}
