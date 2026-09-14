// SPDX-License-Identifier: MIT

#if !arch(arm64)
  #error("VoxeliaMedical supports ARM64 only.")
#endif
#if !(os(macOS) || os(iOS) || os(tvOS) || os(visionOS))
  #error("VoxeliaMedical supports only macOS, iOS, tvOS and visionOS.")
#endif

import VoxeliaCore
import VoxeliaImaging
import VoxeliaRendering

/// Immutable, source-bound mask data prepared independently of style or inside/
/// outside mode. A host may share this value across views and keep one bounded
/// preparation per selected identifier set. No scalar pixels, GPU owner or UI
/// lifetime is retained here; the host must account and release its cache.
public struct MedicalSegmentationDisplayData: Sendable {
  public let reference: MedicalSegmentationReference
  public let segmentationIdentity: VoxeliaDigest
  public let selectedIdentifiers: Set<MedicalSemanticIdentifier>
  public let visibilityIdentifiers: Set<MedicalSemanticIdentifier>
  public let maskData: RenderVolumeMaskData
  public let assessments: [MedicalSegmentAssessment]
  public let contentIdentity: VoxeliaDigest
  public let derivedMaskBytes: Int
  /// Peak new payload required during preparation, including an intermediate
  /// union. Restyling this prepared value performs no further mask algebra.
  public let workingMaskBytes: Int
  let indices: [MedicalSemanticIdentifier: Int]
  let visibilityIndex: Int?

  public init(segmentation: MedicalSegmentation, source: MedicalReformatSource,
    selectedSegments: Set<MedicalSemanticIdentifier>, visibilitySegments: Set<MedicalSemanticIdentifier>,
    maximumSelectedSegments: Int, maximumPackedBytes: Int, maximumWorkingBytes: Int) throws {
    try self.init(segmentation: segmentation, reference: .init(source: source),
      selectedSegments: selectedSegments, visibilitySegments: visibilitySegments,
      maximumSelectedSegments: maximumSelectedSegments, maximumPackedBytes: maximumPackedBytes,
      maximumWorkingBytes: maximumWorkingBytes)
  }

  init(segmentation: MedicalSegmentation, reference: MedicalSegmentationReference,
    selectedSegments: Set<MedicalSemanticIdentifier>, visibilitySegments: Set<MedicalSemanticIdentifier>,
    maximumSelectedSegments: Int, maximumPackedBytes: Int, maximumWorkingBytes: Int) throws {
    try Task.checkCancellation()
    guard maximumSelectedSegments >= 0, maximumPackedBytes >= 0, maximumWorkingBytes >= 0 else {
      throw MedicalSegmentationRefusal.invalidLimits
    }
    try segmentation.reference.validate(reference)
    guard !selectedSegments.isEmpty else { throw MedicalSegmentationDisplayRefusal.emptySelection }
    guard selectedSegments.count <= maximumSelectedSegments else { throw MedicalSegmentationRefusal.segmentLimitExceeded }
    guard visibilitySegments.isSubset(of: selectedSegments) else {
      throw MedicalSegmentationDisplayRefusal.preparedSelectionMismatch
    }
    var masks: [BinaryVoxelMask] = []
    var indices: [MedicalSemanticIdentifier: Int] = [:]
    var assessments: [MedicalSegmentAssessment] = []
    var visibilityIndices: [Int] = []
    for segment in segmentation.segments where selectedSegments.contains(segment.identifier) {
      try Task.checkCancellation()
      indices[segment.identifier] = masks.count
      if visibilitySegments.contains(segment.identifier) { visibilityIndices.append(masks.count) }
      masks.append(segment.mask)
      assessments.append(.init(segment))
    }
    guard indices.count == selectedSegments.count, let first = masks.first else {
      throw MedicalSegmentationDisplayRefusal.unknownSegment
    }
    let needsUnion = visibilityIndices.count > 1
    let fieldCount = masks.count.addingReportingOverflow(needsUnion ? 1 : 0)
    let packed = first.storage.count.multipliedReportingOverflow(by: fieldCount.partialValue)
    guard !fieldCount.overflow, !packed.overflow, packed.partialValue <= maximumPackedBytes else {
      throw RenderingContractError.volumeMaskBudgetExceeded
    }
    let working = first.storage.count.multipliedReportingOverflow(by: visibilityIndices.count > 2 ? 2 : (needsUnion ? 1 : 0))
    guard !working.overflow, working.partialValue <= maximumWorkingBytes else {
      throw MedicalSegmentationDisplayRefusal.workingMaskLimitExceeded
    }
    var visibilityIndex = visibilityIndices.first
    if needsUnion, let firstIndex = visibilityIndex {
      var union = masks[firstIndex]
      for index in visibilityIndices.dropFirst() {
        try Task.checkCancellation()
        union = try union.combining(masks[index], operation: .union, budget: .init(maximumBytes: first.storage.count))
      }
      visibilityIndex = masks.count
      masks.append(union)
    }
    maskData = try RenderVolumeMaskData(masks: masks, maximumMaskCount: fieldCount.partialValue,
      maximumPackedBytes: maximumPackedBytes)
    self.reference = reference
    segmentationIdentity = segmentation.contentIdentity
    selectedIdentifiers = selectedSegments
    visibilityIdentifiers = visibilitySegments
    self.indices = indices
    self.visibilityIndex = visibilityIndex
    self.assessments = assessments
    derivedMaskBytes = needsUnion ? first.storage.count : 0
    workingMaskBytes = working.partialValue
    var encoder = CanonicalDigestEncoder(domain: try .init("voxelia.medical.segmentation-display-data.v1"))
    encoder.append(segmentation.contentIdentity)
    encoder.append(maskData.contentIdentity)
    encoder.append(UInt64(assessments.count))
    for assessment in assessments { encoder.append(assessment.identifier.rawValue) }
    encoder.append(UInt64(visibilitySegments.count))
    for identifier in visibilitySegments.sorted(by: { $0.rawValue < $1.rawValue }) { encoder.append(identifier.rawValue) }
    contentIdentity = encoder.finalize()
    try Task.checkCancellation()
  }
}
