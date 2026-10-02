// SPDX-License-Identifier: MIT

import VoxeliaCore
import VoxeliaImaging
import VoxeliaRendering

/// Already-interpreted applicability supplied by the source or semantic owner.
/// An integral-source promise is not a promise about reconstructed values.
public enum MedicalPlanePresentationInput: String, Hashable, Sendable {
  case continuousScalar
  case integralSourceSamples
  /// The semantic owner requires unreconstructed calibrated source samples,
  /// without asserting that those values are integral.
  case sourceSamples
}

public enum MedicalPlanePresentationRefusal: String, CaseIterable, Error, Sendable {
  case sourceMismatch = "VOX-MED-PLN-001"
  case valuePipelineMismatch = "VOX-MED-PLN-002"
  case normalizedPresentationOutputRequired = "VOX-MED-PLN-003"
  case integralReformatInputUnproven = "VOX-MED-PLN-004"
  case sourceSampleInputUnproven = "VOX-MED-PLN-005"
}

/// Explicit interpretation of normalized presentation output. This preview
/// response maps it directly to grayscale codes in the chosen color encoding.
/// It is not GSDF, a measured display calibration, or a diagnostic display claim.
public enum MedicalPlaneDisplayResponse: Hashable, Sendable {
  case uncalibratedGrayscale(RenderColorEncoding)
  case uncalibratedPalette(MedicalPlaneColorPalette)
}

/// Source-bound, immutable alternative; it does not select an active option.
/// The composition host must bind the already-interpreted mapping and its input
/// contract to this source. Medical never parses source-format attributes.
public struct MedicalPlanePresentation: Hashable, Sendable {
  public let sourceFieldIdentity: VoxeliaDigest
  public let sourceFrameIdentity: VoxeliaDigest?
  public let valuePipelineIdentity: VoxeliaDigest
  public let inputValueDomain: ScalarValueDomainDescriptor
  public let pipeline: ScalarDisplayPipeline
  public let inputContract: MedicalPlanePresentationInput
  public let contentIdentity: VoxeliaDigest

  public init(
    source: MedicalReformatSource, pipeline: ScalarDisplayPipeline,
    inputContract: MedicalPlanePresentationInput
  ) throws {
    try self.init(
      sourceFieldIdentity: source.field.fieldIdentity,
      valuePipelineIdentity: source.valuePipeline.contentIdentity,
      inputValueDomain: source.valuePipeline.outputDomain,
      pipeline: pipeline, inputContract: inputContract)
  }

  /// Explicit windowing needs source value authority and output behavior, even
  /// when no source VOI alternative exists. This selects no default window.
  public init(
    source: MedicalReformatSource, windowLevel: MedicalWindowLevel,
    outputStyle: MedicalPlaneOutputStyle
  ) throws {
    try self.init(
      source: source, pipeline: outputStyle.pipeline(windowLevel: windowLevel),
      inputContract: .continuousScalar)
  }

  public init(
    source: MedicalImageFrameSource, pipeline: ScalarDisplayPipeline,
    inputContract: MedicalPlanePresentationInput
  ) throws {
    try self.init(
      sourceFieldIdentity: source.frame.plane.field.fieldIdentity,
      valuePipelineIdentity: source.valuePipeline.contentIdentity,
      inputValueDomain: source.valuePipeline.outputDomain, pipeline: pipeline,
      inputContract: inputContract, sourceFrameIdentity: source.frame.contentIdentity)
  }

  public init(
    source: MedicalImageFrameSource, windowLevel: MedicalWindowLevel,
    outputStyle: MedicalPlaneOutputStyle
  ) throws {
    try self.init(
      source: source, pipeline: outputStyle.pipeline(windowLevel: windowLevel),
      inputContract: .continuousScalar)
  }

  private init(
    sourceFieldIdentity: VoxeliaDigest, valuePipelineIdentity: VoxeliaDigest,
    inputValueDomain: ScalarValueDomainDescriptor, pipeline: ScalarDisplayPipeline,
    inputContract: MedicalPlanePresentationInput, sourceFrameIdentity: VoxeliaDigest? = nil
  ) throws {
    guard pipeline.outputRange == .normalized else {
      throw MedicalPlanePresentationRefusal.normalizedPresentationOutputRequired
    }
    self.sourceFieldIdentity = sourceFieldIdentity
    self.sourceFrameIdentity = sourceFrameIdentity
    self.valuePipelineIdentity = valuePipelineIdentity
    self.inputValueDomain = inputValueDomain
    self.pipeline = pipeline
    self.inputContract = inputContract
    var encoder = CanonicalDigestEncoder(
      domain: try VoxeliaDigestDomain("voxelia.medical.plane-presentation.v1"))
    encoder.append(sourceFieldIdentity)
    encoder.append(valuePipelineIdentity)
    encoder.append(pipeline.contentIdentity)
    encoder.append(inputContract.rawValue)
    if let sourceFrameIdentity {
      encoder.append("image-frame")
      encoder.append(sourceFrameIdentity)
    }
    contentIdentity = encoder.finalize()
  }

  /// The window expressed in this alternative's already-calibrated input domain.
  /// A lookup/transfer alternative does not imply window/level values.
  public var windowLevel: MedicalWindowLevel? {
    guard case .window(let window) = pipeline.mapping else { return nil }
    return MedicalWindowLevel(window)
  }

  /// An immutable reader-selected presentation change. A new window replaces
  /// only the scalar classification stage; output lookup and source binding
  /// remain intact. Inversion applies once at the final output stage.
  public func applying(_ adjustment: MedicalPlanePresentationAdjustment) throws -> Self {
    if adjustment == .identity { return self }
    return try Self(
      sourceFieldIdentity: sourceFieldIdentity,
      valuePipelineIdentity: valuePipelineIdentity, inputValueDomain: inputValueDomain,
      pipeline: adjustment.applying(to: pipeline),
      inputContract: adjustment.windowLevel == nil ? inputContract : .continuousScalar,
      sourceFrameIdentity: sourceFrameIdentity)
  }

  /// Conservative applicability proof. Nearest reconstruction and extrema
  /// preserve source samples, including an established integral source domain.
  /// Linear interpolation and multi-sample means do not. No sampling policy
  /// is changed here.
  public func resolve(for plan: MedicalReformatPlan, response: MedicalPlaneDisplayResponse) throws
    -> MedicalResolvedPlanePresentation
  {
    try resolve(
      request: plan.request.samplingRequest, outputValueDomain: plan.outputValueDomain,
      frameIdentity: nil, planIdentity: plan.contentIdentity, response: response)
  }

  public func resolve(for plan: MedicalImageFramePlan, response: MedicalPlaneDisplayResponse) throws
    -> MedicalResolvedPlanePresentation
  {
    try resolve(
      request: plan.request.samplingRequest, outputValueDomain: plan.outputValueDomain,
      frameIdentity: plan.sourceFrameIdentity, planIdentity: plan.contentIdentity,
      response: response)
  }

  /// Continuous image display retains the actual raster, frame and interpreted
  /// value pipeline. Existing integral-input and response checks remain shared.
  public func resolve(
    for plan: MedicalContinuousImageFramePlan, response: MedicalPlaneDisplayResponse
  ) throws
    -> MedicalResolvedPlanePresentation
  {
    try resolve(
      request: plan.request, outputValueDomain: plan.outputValueDomain,
      frameIdentity: plan.sourceFrameIdentity, planIdentity: plan.contentIdentity,
      response: response)
  }

  /// Resolves against the actual curved request and immutable Medical plan.
  /// A source integrality promise still cannot authorize fractional reconstruction.
  public func resolve(for plan: MedicalCPRPlan, response: MedicalPlaneDisplayResponse) throws
    -> MedicalResolvedPlanePresentation
  {
    try resolve(
      request: plan.request, outputValueDomain: plan.outputValueDomain,
      frameIdentity: nil, planIdentity: plan.contentIdentity, response: response)
  }

  private func resolve(
    request: ScalarSamplingRequest, outputValueDomain: ScalarValueDomainDescriptor,
    frameIdentity: VoxeliaDigest?, planIdentity: VoxeliaDigest,
    response: MedicalPlaneDisplayResponse
  ) throws -> MedicalResolvedPlanePresentation {
    guard request.field.fieldIdentity == sourceFieldIdentity, frameIdentity == sourceFrameIdentity
    else {
      throw MedicalPlanePresentationRefusal.sourceMismatch
    }
    guard case .pipeline(let values) = request.values,
      values.contentIdentity == valuePipelineIdentity,
      outputValueDomain == inputValueDomain
    else {
      throw MedicalPlanePresentationRefusal.valuePipelineMismatch
    }
    if inputContract == .integralSourceSamples || inputContract == .sourceSamples {
      let sourcePreservingReduction =
        request.depth.sampleCount == 1
        || request.reduction == .maximum || request.reduction == .minimum
      guard request.interpolation == .nearest, sourcePreservingReduction else {
        throw inputContract == .integralSourceSamples
          ? MedicalPlanePresentationRefusal.integralReformatInputUnproven
          : MedicalPlanePresentationRefusal.sourceSampleInputUnproven
      }
    }
    let encoding: RenderColorEncoding
    let mapping: ScalarPlaneMapping
    switch response {
    case .uncalibratedGrayscale(let value):
      encoding = value
      mapping = .intensity(pipeline)
    case .uncalibratedPalette(let palette):
      encoding = palette.colorEncoding
      mapping = .rgb(try palette.mapping(after: pipeline))
    }
    return MedicalResolvedPlanePresentation(
      definitionIdentity: contentIdentity, planIdentity: planIdentity,
      sourceFieldIdentity: sourceFieldIdentity, inputValueDomain: inputValueDomain,
      mapping: mapping, mappingColorEncoding: encoding)
  }
}

/// A mapping resolved for one immutable plan. Core executes its mathematics;
/// callers retain this receipt's source/plan binding when publishing a result.
public struct MedicalResolvedPlanePresentation: Hashable, Sendable {
  public let definitionIdentity: VoxeliaDigest
  public let planIdentity: VoxeliaDigest
  public let sourceFieldIdentity: VoxeliaDigest
  public let inputValueDomain: ScalarValueDomainDescriptor
  public let mapping: ScalarPlaneMapping
  public let mappingColorEncoding: RenderColorEncoding
}
