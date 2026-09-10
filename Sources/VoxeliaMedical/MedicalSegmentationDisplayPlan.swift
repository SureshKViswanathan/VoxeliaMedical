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
  case preparedSelectionMismatch = "VOX-MED-SEG-DISPLAY-003"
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

/// Shared presentation over immutable prepared Medical data. Ordered appearance
/// and inside/outside mode change without repeating Core union algebra. The
/// source and complete selected sets must still match on every reuse.
public struct MedicalSegmentationDisplayPlan: Sendable {
  public let preparedData: MedicalSegmentationDisplayData
  public let masking: RenderVolumeMasking
  public var assessments: [MedicalSegmentAssessment] { preparedData.assessments }
  public let contentIdentity: VoxeliaDigest
  public var derivedMaskBytes: Int { preparedData.derivedMaskBytes }
  /// Preparation's peak payload bound, not an allocation repeated by restyling.
  public var workingMaskBytes: Int { preparedData.workingMaskBytes }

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
    let selected = try Self.selectedIdentifiers(appearances: appearances, visibility: visibility,
      maximumSelectedSegments: maximumSelectedSegments)
    let data = try MedicalSegmentationDisplayData(segmentation: segmentation, reference: reference,
      selectedSegments: selected, visibilitySegments: visibility.identifiers,
      maximumSelectedSegments: maximumSelectedSegments, maximumPackedBytes: maximumPackedBytes,
      maximumWorkingBytes: maximumWorkingBytes)
    try self.init(data: data, reference: reference, appearances: appearances, visibility: visibility)
  }

  public init(data: MedicalSegmentationDisplayData, source: MedicalReformatSource,
    appearances: [MedicalSegmentAppearance], visibility: MedicalSegmentationVisibility) throws {
    try self.init(data: data, reference: .init(source: source), appearances: appearances, visibility: visibility)
  }

  init(data: MedicalSegmentationDisplayData, reference: MedicalSegmentationReference,
    appearances: [MedicalSegmentAppearance], visibility: MedicalSegmentationVisibility) throws {
    try Task.checkCancellation()
    try data.reference.validate(reference)
    let selected = try Self.selectedIdentifiers(appearances: appearances, visibility: visibility,
      maximumSelectedSegments: data.selectedIdentifiers.count)
    guard selected == data.selectedIdentifiers, visibility.identifiers == data.visibilityIdentifiers else {
      throw MedicalSegmentationDisplayRefusal.preparedSelectionMismatch
    }
    masking = try .init(data: data.maskData, visibilityMaskIndex: data.visibilityIndex,
      visibleOutsideMask: visibility.isOutside, invertsVisibility: visibility.isOutside,
      appearances: try appearances.map {
        guard let index = data.indices[$0.identifier] else { throw MedicalSegmentationDisplayRefusal.unknownSegment }
        return RenderMaskAppearance(maskIndex: index, value: $0.color)
      }, maximumAppearanceCount: data.selectedIdentifiers.count)
    preparedData = data
    var encoder = CanonicalDigestEncoder(domain: try .init("voxelia.medical.segmentation-display-plan.v1"))
    encoder.append(data.segmentationIdentity)
    encoder.append(masking.contentIdentity)
    contentIdentity = encoder.finalize()
    try Task.checkCancellation()
  }

  private static func selectedIdentifiers(appearances: [MedicalSegmentAppearance],
    visibility: MedicalSegmentationVisibility, maximumSelectedSegments: Int) throws -> Set<MedicalSemanticIdentifier> {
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
    return selected
  }
}
