// SPDX-License-Identifier: MIT
#if !arch(arm64)
  #error("VoxeliaMedical supports ARM64 only.")
#endif
#if !(os(macOS) || os(iOS) || os(tvOS) || os(visionOS))
  #error("VoxeliaMedical supports only macOS, iOS, tvOS and visionOS.")
#endif

import VoxeliaCore
import VoxeliaImaging

public enum MedicalSegmentationGenerationRefusal: String, CaseIterable, Error, Sendable {
  case valueDomainMismatch = "VOX-MED-GEN-001"
  case excludedSeed = "VOX-MED-GEN-002"
}

/// Reader-supplied numerical intent. The explicit domain prevents a threshold
/// stated in one unit from silently operating on another source value domain.
/// No anatomy, preset, threshold, tolerance or connectivity default is inferred.
public struct MedicalSegmentationGenerationIntent: Sendable {
  public let identifier: MedicalSemanticIdentifier
  public let selection: ScalarVoxelSelection
  public let valueDomain: ScalarValueDomainDescriptor
  public let provenanceIdentity: VoxeliaOpaqueIdentity

  public init(identifier: MedicalSemanticIdentifier, selection: ScalarVoxelSelection,
    valueDomain: ScalarValueDomainDescriptor, provenanceIdentity: VoxeliaOpaqueIdentity) {
    self.identifier = identifier
    self.selection = selection
    self.valueDomain = valueDomain
    self.provenanceIdentity = provenanceIdentity
  }
}

/// Source-resolution generation through Core's sole numerical implementation.
/// The original source pipeline supplies units, calibration/LUT and exclusion.
/// Display windowing and reduced presentation fields never participate.
public struct MedicalSegmentationGenerationPlan: Sendable {
  public let reference: MedicalSegmentationReference
  public let request: ScalarMaskGenerationRequest
  public let outputBytes: Int
  public let workingBytes: Int
  public let contentIdentity: VoxeliaDigest
  private let source: MedicalReformatSource
  private let intent: MedicalSegmentationGenerationIntent
  private let budget: ScalarMaskGenerationBudget

  public init(source: MedicalReformatSource, intent: MedicalSegmentationGenerationIntent,
    budget: ScalarMaskGenerationBudget) throws {
    try Task.checkCancellation()
    _ = try source.field.requireSourceVolume()
    guard intent.valueDomain == source.valuePipeline.outputDomain else {
      throw MedicalSegmentationGenerationRefusal.valueDomainMismatch
    }
    let request = try ScalarMaskGenerationRequest(field: source.field,
      values: .pipeline(source.valuePipeline), selection: intent.selection)
    let footprint = try ScalarMaskGeneration.preflight(request, budget: budget)
    let validationBytes = BinaryVoxelMask.packedByteCount(for: source.field.volume.geometry.dimensions)
    guard validationBytes <= budget.maximumWorkingBytes else { throw MedicalSegmentationRefusal.invalidLimits }
    self.source = source
    self.intent = intent
    self.budget = budget
    self.request = request
    reference = .init(source: source)
    outputBytes = footprint.outputBytes
    // Core scratch ends before Medical validates membership as an assessment subset.
    workingBytes = max(footprint.workingBytes, validationBytes)
    var encoder = CanonicalDigestEncoder(domain: try .init("voxelia.medical.segment-generation.v1"))
    reference.append(to: &encoder)
    encoder.append(request.contentIdentity)
    encoder.append(intent.identifier.rawValue)
    encoder.append(intent.provenanceIdentity.digest)
    contentIdentity = encoder.finalize()
  }

  /// Produces positive membership and explicit assessed coverage. Excluded input
  /// remains unassessed. A seed without an included numerical value refuses;
  /// an included seed outside a connected threshold yields a valid empty segment.
  /// The host owns asynchronous execution, cancellation, admission and publication.
  public func generate() throws -> MedicalBinarySegment {
    let result: ScalarMaskGenerationResult
    do { result = try ScalarMaskGeneration.execute(request, budget: budget) }
    catch ScalarMaskGenerationError.excludedSeed { throw MedicalSegmentationGenerationRefusal.excludedSeed }
    let seed: VoxelSelectionSeed?
    switch intent.selection {
    case .threshold: seed = nil
    case .connectedThreshold(_, let selected, _), .seedTolerance(_, let selected, _): seed = selected
    }
    if let seed, try result.included.contains(x: seed.x, y: seed.y, z: seed.z) == false {
      throw MedicalSegmentationGenerationRefusal.excludedSeed
    }
    return try MedicalBinarySegment(identifier: intent.identifier, reference: reference, source: source,
      mask: result.membership, coverage: .assessedVoxels(result.included),
      provenanceIdentity: intent.provenanceIdentity, maximumValidationBytes: budget.maximumWorkingBytes)
  }
}
