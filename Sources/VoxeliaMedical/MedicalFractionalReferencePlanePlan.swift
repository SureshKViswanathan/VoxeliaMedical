// SPDX-License-Identifier: MIT

import VoxeliaCore
import VoxeliaImaging
import VoxeliaRendering

/// A dedicated exact-value reference plane, not a categorical overlay or slab
/// reduction. Both numerator and assessment use Core nearest sampling at zero
/// depth. Pair sampling WITH masking in render requests: unassessed placeholders
/// in the scalar field are not numerical evidence or visible background values.
/// Hosts choose mapping, output, resource limits and active presentation.
public struct MedicalFractionalReferencePlanePlan: Sendable {
  public let sampling: ScalarGridSamplingRequest
  public let masking: RenderPlaneMasking?
  public let reference: MedicalSegmentationReference
  public let segmentIdentity: VoxeliaDigest
  public let meaning: MedicalFractionalSegmentationMeaning
  public let maximum: UInt16
  public let retainedPayloadBytes: Int
  public let contentIdentity: VoxeliaDigest

  public init(segment: MedicalFractionalSegment, reformat: MedicalReformatPlan,
    maximumRetainedPayloadBytes: Int) throws {
    try Task.checkCancellation()
    let reference = MedicalSegmentationReference(
      sourceFieldIdentity: reformat.request.field.fieldIdentity,
      coordinateSpaceIdentity: reformat.prescription.coordinateSpaceIdentity,
      convention: reformat.prescription.convention)
    try segment.reference.validate(reference)
    guard maximumRetainedPayloadBytes >= 0 else { throw MedicalSegmentationRefusal.invalidLimits }
    guard segment.retainedPayloadBytes <= maximumRetainedPayloadBytes else {
      throw MedicalFractionalSegmentationRefusal.retainedPayloadLimitExceeded
    }
    let depth = try ScalarSamplingDepth(firstOffset: 0, lastOffset: 0, sampleCount: 1)
    sampling = try .init(field: .init(sourceVolume: segment.numerators),
      grid: reformat.prescription.grid, depth: depth, interpolation: .nearest,
      values: .stored, reduction: .mean)
    switch segment.coverage {
    case .completeSource: masking = nil
    case let .assessedVoxels(assessment):
      let data = try RenderVolumeMaskData(masks: [assessment],
        maximumMaskCount: 1, maximumPackedBytes: assessment.storage.count)
      masking = try .init(selection: .init(data: data, visibilityMaskIndex: 0,
        visibleOutsideMask: false, appearances: [], maximumAppearanceCount: 0),
        depth: depth, reduction: .any)
    }
    self.reference = reference
    segmentIdentity = segment.contentIdentity
    meaning = segment.meaning
    maximum = segment.maximum
    retainedPayloadBytes = segment.retainedPayloadBytes
    var encoder = CanonicalDigestEncoder(domain: try .init("voxelia.medical.fractional-reference-plane.v1"))
    encoder.append(segment.contentIdentity)
    encoder.append(sampling.contentIdentity)
    encoder.append(masking != nil)
    if let masking { encoder.append(masking.contentIdentity) }
    contentIdentity = encoder.finalize()
    try Task.checkCancellation()
  }

  /// Keeps assessment attached while Core owns mapping, sampling and compositing.
  /// Mapping consumes stored numerators; maximum/meaning must remain in the legend.
  public func renderRequest(mapping: ScalarPlaneMapping, mappingColorEncoding: RenderColorEncoding,
    background: RenderLinearRGBA, outputProfile: RenderOutputProfile,
    outputIntent: RenderOutputIntent) throws -> ScalarPlaneRenderRequest {
    try .init(sampling: sampling, mapping: mapping, mappingColorEncoding: mappingColorEncoding,
      coverage: .includedOpaque, background: background, outputProfile: outputProfile,
      outputIntent: outputIntent, masking: masking)
  }
}
