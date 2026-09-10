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

public enum MedicalSegmentationPlaneRefusal: String, CaseIterable, Error, Sendable {
  case emptySelection = "VOX-MED-SEG-PLANE-001"
  case duplicateAppearance = "VOX-MED-SEG-PLANE-002"
  case unknownSegment = "VOX-MED-SEG-PLANE-003"
}

/// A slab's intensity reduction never implies a categorical reduction. In
/// particular, an overlay union does not claim the segment supplied the MIP
/// intensity winner. The host must expose the selected projection explicitly.
public enum MedicalSegmentationPlaneProjection: String, CaseIterable, Hashable, Sendable {
  case referencePlane
  case anySampleInSlab
  case everySampleInSlab
}

public struct MedicalSegmentAppearance: Hashable, Sendable {
  public let identifier: MedicalSemanticIdentifier
  public let color: RenderLinearRGBA

  public init(identifier: MedicalSemanticIdentifier, color: RenderLinearRGBA) {
    self.identifier = identifier
    self.color = color
  }
}

/// Source assessment facts, not projected-area or completeness measurements.
/// Unassessed source positions remain distinct from negative membership in the
/// admitted MedicalBinarySegment. A hidden or untinted pixel makes no diagnosis.
public struct MedicalSegmentAssessment: Hashable, Sendable {
  public let identifier: MedicalSemanticIdentifier
  public let assessedVoxelCount: Int
  public let sourceVoxelCount: Int
  public var coversCompleteSource: Bool { assessedVoxelCount == sourceVoxelCount }

  fileprivate init(_ segment: MedicalBinarySegment) {
    identifier = segment.identifier
    assessedVoxelCount = segment.assessedVoxelCount
    sourceVoxelCount = segment.mask.geometry.dimensions.voxelCount
  }
}

/// Compiles source-bound Medical selection into Core's existing plane masking.
/// The plan owns no renderer, pixel conversion, GPU resource or active UI state.
/// Packed masks keep original geometry and are shared, never resampled here.
public struct MedicalSegmentationPlanePlan: Sendable {
  public let masking: RenderPlaneMasking
  public let projection: MedicalSegmentationPlaneProjection
  public let assessments: [MedicalSegmentAssessment]
  public let contentIdentity: VoxeliaDigest

  public init(segmentation: MedicalSegmentation, reformat: MedicalReformatPlan,
    projection: MedicalSegmentationPlaneProjection, appearances: [MedicalSegmentAppearance],
    isolatedSegment: MedicalSemanticIdentifier?, maximumSelectedSegments: Int, maximumPackedBytes: Int) throws {
    try Task.checkCancellation()
    guard maximumSelectedSegments >= 0, maximumPackedBytes >= 0 else {
      throw MedicalSegmentationRefusal.invalidLimits
    }
    guard appearances.count <= maximumSelectedSegments else { throw MedicalSegmentationRefusal.segmentLimitExceeded }
    let reference = MedicalSegmentationReference(sourceFieldIdentity: reformat.request.field.fieldIdentity,
      coordinateSpaceIdentity: reformat.prescription.coordinateSpaceIdentity,
      convention: reformat.prescription.convention)
    try segmentation.reference.validate(reference)
    var selected = Set<MedicalSemanticIdentifier>()
    for appearance in appearances {
      try Task.checkCancellation()
      guard selected.insert(appearance.identifier).inserted else {
        throw MedicalSegmentationPlaneRefusal.duplicateAppearance
      }
    }
    if let isolatedSegment { selected.insert(isolatedSegment) }
    guard !selected.isEmpty else { throw MedicalSegmentationPlaneRefusal.emptySelection }
    guard selected.count <= maximumSelectedSegments else { throw MedicalSegmentationRefusal.segmentLimitExceeded }
    var masks: [BinaryVoxelMask] = []
    var indices: [MedicalSemanticIdentifier: Int] = [:]
    var assessments: [MedicalSegmentAssessment] = []
    // Canonical segment order determines packed data identity; caller appearance
    // order alone determines overlap priority. Reordering styles reuses uploads.
    for segment in segmentation.segments where selected.contains(segment.identifier) {
      try Task.checkCancellation()
      indices[segment.identifier] = masks.count
      masks.append(segment.mask)
      assessments.append(.init(segment))
    }
    guard indices.count == selected.count else { throw MedicalSegmentationPlaneRefusal.unknownSegment }
    let data = try RenderVolumeMaskData(masks: masks, maximumMaskCount: maximumSelectedSegments,
      maximumPackedBytes: maximumPackedBytes)
    let selection = try RenderVolumeMasking(data: data,
      visibilityMaskIndex: isolatedSegment.flatMap { indices[$0] }, visibleOutsideMask: false,
      appearances: try appearances.map {
        guard let index = indices[$0.identifier] else { throw MedicalSegmentationPlaneRefusal.unknownSegment }
        return RenderMaskAppearance(maskIndex: index, value: $0.color)
      }, maximumAppearanceCount: maximumSelectedSegments)
    let depth: ScalarSamplingDepth
    let reduction: RenderMaskDepthReduction
    switch projection {
    case .referencePlane:
      depth = try .init(firstOffset: 0, lastOffset: 0, sampleCount: 1)
      reduction = .any
    case .anySampleInSlab:
      depth = reformat.slab.depth
      reduction = .any
    case .everySampleInSlab:
      depth = reformat.slab.depth
      reduction = .all
    }
    masking = try .init(selection: selection, depth: depth, reduction: reduction)
    self.projection = projection
    self.assessments = assessments
    var encoder = CanonicalDigestEncoder(domain: try .init("voxelia.medical.segmentation-plane-plan.v1"))
    encoder.append(segmentation.contentIdentity)
    encoder.append(reformat.contentIdentity)
    encoder.append(projection.rawValue)
    encoder.append(masking.contentIdentity)
    encoder.append(UInt64(assessments.count))
    for assessment in assessments { encoder.append(assessment.identifier.rawValue) }
    contentIdentity = encoder.finalize()
    try Task.checkCancellation()
  }
}
