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

public enum MedicalSegmentationDisplayRefusal: String, CaseIterable, Error, Sendable {
  // Preserve the originally published plane refusal identities.
  case emptySelection = "VOX-MED-SEG-PLANE-001"
  case duplicateAppearance = "VOX-MED-SEG-PLANE-002"
  case unknownSegment = "VOX-MED-SEG-PLANE-003"
  case emptyVisibility = "VOX-MED-SEG-DISPLAY-001"
  case workingMaskLimitExceeded = "VOX-MED-SEG-DISPLAY-002"
}

public typealias MedicalSegmentationPlaneRefusal = MedicalSegmentationDisplayRefusal

/// Membership is the union of the explicit identifiers. Outside hides this
/// union; for a slab, complement follows the separately chosen projection.
/// Unassessed source positions remain distinguishable in the original segments.
/// Display visibility does not establish clinical absence or assessment coverage.
public enum MedicalSegmentationVisibility: Hashable, Sendable {
  case all
  case inside(Set<MedicalSemanticIdentifier>)
  case outside(Set<MedicalSemanticIdentifier>)

  var identifiers: Set<MedicalSemanticIdentifier> {
    switch self {
    case .all: []
    case .inside(let identifiers), .outside(let identifiers): identifiers
    }
  }

  var isOutside: Bool {
    if case .outside = self { return true }
    return false
  }
}

public struct MedicalSegmentAppearance: Hashable, Sendable {
  public let identifier: MedicalSemanticIdentifier
  public let color: RenderLinearRGBA

  public init(identifier: MedicalSemanticIdentifier, color: RenderLinearRGBA) {
    self.identifier = identifier
    self.color = color
  }
}

/// Original source assessment facts, independent of tint, projection and visibility.
public struct MedicalSegmentAssessment: Hashable, Sendable {
  public let identifier: MedicalSemanticIdentifier
  public let assessedVoxelCount: Int
  public let sourceVoxelCount: Int
  public var coversCompleteSource: Bool { assessedVoxelCount == sourceVoxelCount }

  init(_ segment: MedicalBinarySegment) {
    identifier = segment.identifier
    assessedVoxelCount = segment.assessedVoxelCount
    sourceVoxelCount = segment.mask.geometry.dimensions.voxelCount
  }
}

/// Shared source-bound selection for volume and plane presentation. Core owns
/// all bit operations and rendering. Medical chooses meaning, validates source
/// applicability and retains assessment facts. Ordered appearance never changes
/// canonical data order. A multi-segment visibility union adds at most one field.
public struct MedicalSegmentationDisplayPlan: Sendable {
  public let masking: RenderVolumeMasking
  public let assessments: [MedicalSegmentAssessment]
  public let contentIdentity: VoxeliaDigest
  /// New retained union payload; original immutable fields remain shared.
  public let derivedMaskBytes: Int
  /// Peak newly allocated union payload, including a previous intermediate
  /// during replacement. Caller-owned source, array metadata and GPU storage
  /// are separate. Both working and final packed limits are checked first.
  public let workingMaskBytes: Int

  public init(segmentation: MedicalSegmentation, source: MedicalReformatSource,
    appearances: [MedicalSegmentAppearance], visibility: MedicalSegmentationVisibility,
    maximumSelectedSegments: Int, maximumPackedBytes: Int, maximumWorkingBytes: Int) throws {
    try self.init(segmentation: segmentation, reference: .init(source: source),
      appearances: appearances, visibility: visibility, maximumSelectedSegments: maximumSelectedSegments,
      maximumPackedBytes: maximumPackedBytes, maximumWorkingBytes: maximumWorkingBytes)
  }

  init(segmentation: MedicalSegmentation, reference: MedicalSegmentationReference,
    appearances: [MedicalSegmentAppearance], visibility: MedicalSegmentationVisibility,
    maximumSelectedSegments: Int, maximumPackedBytes: Int, maximumWorkingBytes: Int) throws {
    try Task.checkCancellation()
    guard maximumSelectedSegments >= 0, maximumPackedBytes >= 0, maximumWorkingBytes >= 0 else {
      throw MedicalSegmentationRefusal.invalidLimits
    }
    try segmentation.reference.validate(reference)
    guard appearances.count <= maximumSelectedSegments, visibility.identifiers.count <= maximumSelectedSegments else {
      throw MedicalSegmentationRefusal.segmentLimitExceeded
    }
    if visibility != .all, visibility.identifiers.isEmpty { throw MedicalSegmentationDisplayRefusal.emptyVisibility }
    var selected = Set<MedicalSemanticIdentifier>()
    for appearance in appearances {
      try Task.checkCancellation()
      guard selected.insert(appearance.identifier).inserted else { throw MedicalSegmentationDisplayRefusal.duplicateAppearance }
    }
    selected.formUnion(visibility.identifiers)
    guard !selected.isEmpty else { throw MedicalSegmentationDisplayRefusal.emptySelection }
    guard selected.count <= maximumSelectedSegments else { throw MedicalSegmentationRefusal.segmentLimitExceeded }
    var masks: [BinaryVoxelMask] = []
    var indices: [MedicalSemanticIdentifier: Int] = [:]
    var assessments: [MedicalSegmentAssessment] = []
    var visibilityIndices: [Int] = []
    for segment in segmentation.segments where selected.contains(segment.identifier) {
      try Task.checkCancellation()
      indices[segment.identifier] = masks.count
      if visibility.identifiers.contains(segment.identifier) { visibilityIndices.append(masks.count) }
      masks.append(segment.mask)
      assessments.append(.init(segment))
    }
    guard indices.count == selected.count, let first = masks.first else {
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
    let data = try RenderVolumeMaskData(masks: masks, maximumMaskCount: fieldCount.partialValue,
      maximumPackedBytes: maximumPackedBytes)
    masking = try .init(data: data, visibilityMaskIndex: visibilityIndex, visibleOutsideMask: visibility.isOutside,
      invertsVisibility: visibility.isOutside, appearances: try appearances.map {
        guard let index = indices[$0.identifier] else { throw MedicalSegmentationDisplayRefusal.unknownSegment }
        return RenderMaskAppearance(maskIndex: index, value: $0.color)
      }, maximumAppearanceCount: maximumSelectedSegments)
    self.assessments = assessments
    derivedMaskBytes = needsUnion ? first.storage.count : 0
    workingMaskBytes = working.partialValue
    var encoder = CanonicalDigestEncoder(domain: try .init("voxelia.medical.segmentation-display-plan.v1"))
    encoder.append(segmentation.contentIdentity)
    encoder.append(masking.contentIdentity)
    contentIdentity = encoder.finalize()
    try Task.checkCancellation()
  }
}
