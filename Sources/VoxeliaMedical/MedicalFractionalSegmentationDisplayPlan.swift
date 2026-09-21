// SPDX-License-Identifier: MIT

import VoxeliaCore
import VoxeliaImaging
import VoxeliaRendering

#if !arch(arm64)
  #error("VoxeliaMedical supports ARM64 only.")
#endif
#if !(os(macOS) || os(iOS) || os(tvOS) || os(visionOS))
  #error("VoxeliaMedical supports only macOS, iOS, tvOS and visionOS.")
#endif

/// Interpretation and assessment remain visible independently of display tint.
/// A zero value is not unknown, and tint opacity is not an uncertainty estimate.
public struct MedicalFractionalOverlayLegend: Hashable, Sendable {
  public let identifier: MedicalSemanticIdentifier
  public let meaning: MedicalFractionalSegmentationMeaning
  public let maximum: UInt16
  public let assessedVoxelCount: Int
  public let sourceVoxelCount: Int
}

/// Ordered continuous overlays at the reference surface, independent of the
/// background slab's reduction. Input order is back-to-front. Overlapping values
/// are not summed, thresholded, renormalized or interpreted as competing labels.
/// Only Core samples and renders; this plan shares the immutable original data.
public struct MedicalFractionalSegmentationDisplayPlan: Sendable {
  public let reference: MedicalSegmentationReference
  public let legends: [MedicalFractionalOverlayLegend]
  public let retainedPayloadBytes: Int
  public let contentIdentity: VoxeliaDigest
  private let preparedOverlays: RenderScalarPlaneOverlays

  public init(segmentation: MedicalFractionalSegmentation, reference: MedicalSegmentationReference,
    appearances: [MedicalSegmentAppearance], maximumSelectedSegments: Int,
    maximumRetainedPayloadBytes: Int) throws {
    try Task.checkCancellation()
    try segmentation.reference.validate(reference)
    guard maximumSelectedSegments >= 0, maximumRetainedPayloadBytes >= 0 else {
      throw MedicalSegmentationRefusal.invalidLimits
    }
    guard !appearances.isEmpty else { throw MedicalSegmentationDisplayRefusal.emptySelection }
    guard appearances.count <= maximumSelectedSegments else { throw MedicalSegmentationRefusal.segmentLimitExceeded }
    let segments = Dictionary(uniqueKeysWithValues: segmentation.segments.map { ($0.identifier, $0) })
    var selected = Set<MedicalSemanticIdentifier>()
    var layers: [RenderScalarPlaneOverlays.Layer] = []
    var legends: [MedicalFractionalOverlayLegend] = []
    var retained = 0
    for appearance in appearances {
      try Task.checkCancellation()
      guard selected.insert(appearance.identifier).inserted else { throw MedicalSegmentationDisplayRefusal.duplicateAppearance }
      guard let segment = segments[appearance.identifier] else { throw MedicalSegmentationDisplayRefusal.unknownSegment }
      let sum = retained.addingReportingOverflow(segment.retainedPayloadBytes)
      guard !sum.overflow, sum.partialValue <= maximumRetainedPayloadBytes else {
        throw MedicalFractionalSegmentationRefusal.retainedPayloadLimitExceeded
      }
      retained = sum.partialValue
      let assessment: BinaryVoxelMask?
      switch segment.coverage {
      case .completeSource: assessment = nil // Explicit upstream coverage assertion, not missing evidence.
      case .assessedVoxels(let mask): assessment = mask
      }
      let mapping = try WindowMapping(centre: Double(segment.maximum) / 2,
        width: Double(segment.maximum), function: .linearExact)
      layers.append(try .init(overlay: .init(volume: segment.numerators, component: 0,
        assessment: assessment, mapping: mapping, color: appearance.color,
        maximumRetainedBytes: maximumRetainedPayloadBytes), depthOffset: 0))
      legends.append(.init(identifier: segment.identifier, meaning: segment.meaning, maximum: segment.maximum,
        assessedVoxelCount: segment.assessedVoxelCount, sourceVoxelCount: segment.numerators.layout.voxelCount))
    }
    preparedOverlays = try .init(layers: layers, maximumLayers: maximumSelectedSegments,
      maximumRetainedBytes: maximumRetainedPayloadBytes)
    self.reference = reference
    self.legends = legends
    retainedPayloadBytes = retained
    var encoder = CanonicalDigestEncoder(domain: try .init("voxelia.medical.fractional-display-plan.v1"))
    encoder.append(segmentation.contentIdentity)
    reference.append(to: &encoder)
    encoder.append(preparedOverlays.contentIdentity)
    for legend in legends { encoder.append(legend.identifier.rawValue) }
    contentIdentity = encoder.finalize()
  }

  /// Reuse prepared data for another source-bound MPR view. Core applies its grid.
  public func overlays(for reformat: MedicalReformatPlan) throws -> RenderScalarPlaneOverlays {
    try Task.checkCancellation()
    try reference.validate(.init(sourceFieldIdentity: reformat.request.field.fieldIdentity,
      coordinateSpaceIdentity: reformat.prescription.coordinateSpaceIdentity,
      convention: reformat.prescription.convention))
    return preparedOverlays
  }

  /// The same zero-depth reference surface applies per CPR row, without slab union.
  public func overlays(for cpr: MedicalCPRPlan) throws -> RenderScalarPlaneOverlays {
    try Task.checkCancellation()
    try reference.validate(.init(sourceFieldIdentity: cpr.request.field.fieldIdentity,
      coordinateSpaceIdentity: cpr.frames.coordinateSpaceIdentity, convention: cpr.frames.convention))
    return preparedOverlays
  }
}
