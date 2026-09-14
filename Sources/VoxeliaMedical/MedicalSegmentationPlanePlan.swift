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

/// A slab's intensity reduction never implies a categorical reduction. In
/// particular, an overlay union does not claim the segment supplied the MIP
/// intensity winner. The host must expose the selected projection explicitly.
public enum MedicalSegmentationRasterProjection: String, CaseIterable, Hashable, Sendable {
  case referencePlane
  case anySampleInSlab
  case everySampleInSlab

  /// Zero-offset sample surface: planar for MPR, per-row transverse for CPR.
  public static var referenceSurface: Self { .referencePlane }
}

public typealias MedicalSegmentationPlaneProjection = MedicalSegmentationRasterProjection

/// Compiles source-bound Medical selection into Core's shared raster masking.
/// The plan owns no renderer, pixel conversion, GPU resource or active UI state.
/// Packed masks keep original geometry and are shared, never resampled here.
public struct MedicalSegmentationRasterPlan: Sendable {
  public let masking: RenderPlaneMasking
  public let projection: MedicalSegmentationPlaneProjection
  public let assessments: [MedicalSegmentAssessment]
  public let contentIdentity: VoxeliaDigest
  public let derivedMaskBytes: Int
  public let workingMaskBytes: Int

  public init(segmentation: MedicalSegmentation, reformat: MedicalReformatPlan,
    projection: MedicalSegmentationPlaneProjection, appearances: [MedicalSegmentAppearance],
    isolatedSegment: MedicalSemanticIdentifier?, maximumSelectedSegments: Int, maximumPackedBytes: Int) throws {
    try self.init(segmentation: segmentation, reformat: reformat, projection: projection,
      appearances: appearances, visibility: isolatedSegment.map { .inside([$0]) } ?? .all,
      maximumSelectedSegments: maximumSelectedSegments, maximumPackedBytes: maximumPackedBytes, maximumWorkingBytes: 0)
  }

  public init(segmentation: MedicalSegmentation, reformat: MedicalReformatPlan,
    projection: MedicalSegmentationPlaneProjection, appearances: [MedicalSegmentAppearance],
    visibility: MedicalSegmentationVisibility, maximumSelectedSegments: Int, maximumPackedBytes: Int,
    maximumWorkingBytes: Int) throws {
    let reference = MedicalSegmentationReference(sourceFieldIdentity: reformat.request.field.fieldIdentity,
      coordinateSpaceIdentity: reformat.prescription.coordinateSpaceIdentity,
      convention: reformat.prescription.convention)
    let display = try MedicalSegmentationDisplayPlan(segmentation: segmentation, reference: reference,
      appearances: appearances, visibility: visibility, maximumSelectedSegments: maximumSelectedSegments,
      maximumPackedBytes: maximumPackedBytes, maximumWorkingBytes: maximumWorkingBytes)
    try self.init(display: display, reformat: reformat, projection: projection)
  }

  /// Reuse prepared selection for another plane without allocating union data.
  public init(display: MedicalSegmentationDisplayPlan, reformat: MedicalReformatPlan,
    projection: MedicalSegmentationPlaneProjection) throws {
    let reference = MedicalSegmentationReference(sourceFieldIdentity: reformat.request.field.fieldIdentity,
      coordinateSpaceIdentity: reformat.prescription.coordinateSpaceIdentity,
      convention: reformat.prescription.convention)
    try self.init(display: display, reference: reference, slab: reformat.slab,
      planIdentity: reformat.contentIdentity, projection: projection,
      identityDomain: "voxelia.medical.segmentation-plane-plan.v1")
  }

  /// Prepared masks retain original geometry; Core applies the actual curved rows.
  /// This neither prepares another union nor identifies an intensity-winning segment.
  public init(display: MedicalSegmentationDisplayPlan, cpr: MedicalCPRPlan,
    projection: MedicalSegmentationRasterProjection) throws {
    let reference = MedicalSegmentationReference(sourceFieldIdentity: cpr.request.field.fieldIdentity,
      coordinateSpaceIdentity: cpr.frames.coordinateSpaceIdentity, convention: cpr.frames.convention)
    try self.init(display: display, reference: reference, slab: cpr.slab,
      planIdentity: cpr.contentIdentity, projection: projection,
      identityDomain: "voxelia.medical.segmentation-cpr-plan.v1")
  }

  public init(segmentation: MedicalSegmentation, cpr: MedicalCPRPlan,
    projection: MedicalSegmentationRasterProjection, appearances: [MedicalSegmentAppearance],
    visibility: MedicalSegmentationVisibility, maximumSelectedSegments: Int, maximumPackedBytes: Int,
    maximumWorkingBytes: Int) throws {
    let reference = MedicalSegmentationReference(sourceFieldIdentity: cpr.request.field.fieldIdentity,
      coordinateSpaceIdentity: cpr.frames.coordinateSpaceIdentity, convention: cpr.frames.convention)
    let display = try MedicalSegmentationDisplayPlan(segmentation: segmentation, reference: reference,
      appearances: appearances, visibility: visibility, maximumSelectedSegments: maximumSelectedSegments,
      maximumPackedBytes: maximumPackedBytes, maximumWorkingBytes: maximumWorkingBytes)
    try self.init(display: display, cpr: cpr, projection: projection)
  }

  private init(display: MedicalSegmentationDisplayPlan, reference: MedicalSegmentationReference,
    slab: MedicalSlabPrescription, planIdentity: VoxeliaDigest,
    projection: MedicalSegmentationRasterProjection, identityDomain: String) throws {
    try Task.checkCancellation()
    try display.preparedData.reference.validate(reference)
    let depth: ScalarSamplingDepth
    let reduction: RenderMaskDepthReduction
    switch projection {
    case .referencePlane:
      depth = try .init(firstOffset: 0, lastOffset: 0, sampleCount: 1)
      reduction = .any
    case .anySampleInSlab:
      depth = slab.depth
      reduction = .any
    case .everySampleInSlab:
      depth = slab.depth
      reduction = .all
    }
    masking = try .init(selection: display.masking, depth: depth, reduction: reduction)
    self.projection = projection
    assessments = display.assessments
    derivedMaskBytes = display.derivedMaskBytes
    workingMaskBytes = display.workingMaskBytes
    var encoder = CanonicalDigestEncoder(domain: try .init(identityDomain))
    encoder.append(display.preparedData.segmentationIdentity)
    encoder.append(planIdentity)
    encoder.append(projection.rawValue)
    encoder.append(masking.contentIdentity)
    encoder.append(UInt64(assessments.count))
    for assessment in assessments { encoder.append(assessment.identifier.rawValue) }
    contentIdentity = encoder.finalize()
    try Task.checkCancellation()
  }
}

/// Source-compatible planar name for the single raster planning implementation.
public typealias MedicalSegmentationPlanePlan = MedicalSegmentationRasterPlan
