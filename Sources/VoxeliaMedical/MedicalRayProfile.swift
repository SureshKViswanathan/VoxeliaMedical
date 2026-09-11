// SPDX-License-Identifier: MIT
#if !arch(arm64)
  #error("VoxeliaMedical supports ARM64 only.")
#endif
#if !(os(macOS) || os(iOS) || os(tvOS) || os(visionOS))
  #error("VoxeliaMedical supports only macOS, iOS, tvOS and visionOS.")
#endif

import VoxeliaCore
import VoxeliaImaging

public enum MedicalRayProfileRefusal: String, CaseIterable, Error, Sendable {
  case projectionRequired = "VOX-MED-RAY-001"
  case meanHasNoUniqueExtremum = "VOX-MED-RAY-002"
  case noIncludedSamples = "VOX-MED-RAY-003"
}

/// An original-source ray through an explicit projected plane pixel. The exact
/// reformat grid, slab depth and interpreted value pipeline enter Core unchanged.
/// This plan neither infers HU from a modality label nor samples display pixels.
public struct MedicalRayProfilePlan: Sendable {
  public let prescription: MedicalPlanePrescription
  public let slab: MedicalSlabPrescription
  public let request: ScalarRayProfileRequest
  public let outputValueDomain: ScalarValueDomainDescriptor
  public let footprint: ScalarRayProfileFootprint
  public let contentIdentity: VoxeliaDigest
  private let geometry: MedicalImageGeometry
  private let budget: ScalarGridSamplingBudget

  public init(source: MedicalReformatSource, prescription: MedicalPlanePrescription,
    slab: MedicalSlabPrescription, column: Int, row: Int, interpolation: ScalarInterpolation,
    budget: ScalarGridSamplingBudget) throws {
    try Task.checkCancellation()
    guard slab.mode != .slice else { throw MedicalRayProfileRefusal.projectionRequired }
    let reformat = try MedicalReformatPlan(source: source, prescription: prescription,
      slab: slab, interpolation: interpolation)
    request = try .init(field: reformat.request.field, component: reformat.request.component,
      grid: reformat.request.grid, column: column, row: row, depth: reformat.request.depth,
      interpolation: reformat.request.interpolation, values: reformat.request.values)
    footprint = try ScalarRayProfile.preflight(request, budget: budget)
    geometry = try MedicalImageGeometry(source: source)
    self.prescription = prescription
    self.slab = slab
    self.budget = budget
    outputValueDomain = reformat.outputValueDomain
    var encoder = CanonicalDigestEncoder(domain: try .init("voxelia.medical.source-ray-profile.v1"))
    encoder.append(reformat.contentIdentity)
    encoder.append(request.contentIdentity)
    contentIdentity = encoder.finalize()
  }

  /// Core owns traversal, exclusions, calibration, statistics and cancellation.
  /// Hosts own asynchronous execution, source lifetime and stale publication.
  public func profile() throws -> MedicalRayProfile {
    let numerical = try ScalarRayProfile.execute(request, budget: budget)
    try Task.checkCancellation()
    return .init(prescription: prescription, slab: slab, outputValueDomain: outputValueDomain,
      planIdentity: contentIdentity, numerical: numerical, geometry: geometry)
  }
}

/// A complete discrete source profile. Unavailable positions and partial
/// reconstruction coverage remain explicit. Statistics describe included samples
/// with equal weight: their mean is not the coverage-weighted AIP output, and
/// population standard deviation is not measurement uncertainty.
public struct MedicalRayProfile: Sendable {
  public let prescription: MedicalPlanePrescription
  public let slab: MedicalSlabPrescription
  public let outputValueDomain: ScalarValueDomainDescriptor
  public let planIdentity: VoxeliaDigest
  public let numerical: ScalarRayProfileResult
  fileprivate let geometry: MedicalImageGeometry

  /// First increasing-depth sample attaining the requested maximum/minimum.
  /// AIP has no unique contributing depth. The returned interpolated location is
  /// not a continuous extremum, an original voxel centre or a visible VR surface.
  /// This method does not recenter the slab that supplied the evidence.
  public func extremum() throws -> MedicalRayProfileExtremum {
    let index: Int?
    switch slab.mode {
    case .maximumIntensity: index = numerical.maximumIndex
    case .minimumIntensity: index = numerical.minimumIndex
    case .averageIntensity: throw MedicalRayProfileRefusal.meanHasNoUniqueExtremum
    case .slice: throw MedicalRayProfileRefusal.projectionRequired
    }
    guard let index, let sample = numerical.samples[index] else {
      throw MedicalRayProfileRefusal.noIncludedSamples
    }
    let location = try geometry.sampledLocation(at: numerical.point(at: index),
      sourceFieldIdentity: numerical.sourceFieldIdentity)
    return try .init(location: location, value: sample.value, coverage: sample.coverage,
      outputValueDomain: outputValueDomain,
      depthIndex: index, offsetMM: numerical.depth.offset(at: index),
      profileIdentity: numerical.contentIdentity, planIdentity: planIdentity)
  }
}

public struct MedicalRayProfileExtremum: Sendable {
  public let location: MedicalImageLocation
  public let value: Double
  public let coverage: Double
  public let outputValueDomain: ScalarValueDomainDescriptor
  public let depthIndex: Int
  public let offsetMM: Double
  public let profileIdentity: VoxeliaDigest
  public let planIdentity: VoxeliaDigest
}
