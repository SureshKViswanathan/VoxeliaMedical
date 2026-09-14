// SPDX-License-Identifier: MIT
#if !arch(arm64)
  #error("VoxeliaMedical supports ARM64 only.")
#endif
#if !(os(macOS) || os(iOS) || os(tvOS) || os(visionOS))
  #error("VoxeliaMedical supports Apple operating systems only.")
#endif

import VoxeliaCore
import VoxeliaImaging

public enum MedicalPlaneStatisticsSampling: String, Sendable {
  case originalImagePixelCentres
  case reconstructedPlaneCentres
}

/// Source applicability and quantitative meaning over Core region execution.
/// Image-frame analysis uses exact native pixel centres. Reformat analysis is
/// equal-weight reconstructed-centre statistics on one explicit non-slab plane.
public struct MedicalPlaneStatisticsPlan: Sendable {
  public let region: MedicalPlaneRegion
  public let request: ScalarPlaneStatisticsRequest
  public let outputValueDomain: ScalarValueDomainDescriptor
  public let sampling: MedicalPlaneStatisticsSampling
  public let footprint: ScalarPlaneStatisticsFootprint
  public let contentIdentity: VoxeliaDigest
  private let budget: ScalarPlaneStatisticsBudget

  public init(source: MedicalReformatSource, region: MedicalPlaneRegion,
    slab: MedicalSlabPrescription, interpolation: ScalarInterpolation,
    valueDomain: ScalarValueDomainDescriptor, budget: ScalarPlaneStatisticsBudget) throws {
    try Task.checkCancellation()
    _ = try source.field.requireSourceVolume()
    guard case .volume(let reference) = region.reference else {
      throw MedicalPlaneStatisticsRefusal.sourceMismatch
    }
    try MedicalSegmentationReference(source: source).validate(reference)
    guard slab.mode == .slice, slab.thicknessMM == 0 else {
      throw MedicalPlaneStatisticsRefusal.projectedDepthUnsupported
    }
    guard valueDomain == source.valuePipeline.outputDomain else {
      throw MedicalPlaneStatisticsRefusal.valueDomainMismatch
    }
    try self.init(region: region, request: .init(field: source.field, grid: region.grid,
      region: region.shape, interpolation: interpolation, values: .pipeline(source.valuePipeline)),
      outputValueDomain: valueDomain, sampling: .reconstructedPlaneCentres, budget: budget)
  }

  public init(source: MedicalImageFrameSource, region: MedicalPlaneRegion,
    valueDomain: ScalarValueDomainDescriptor, budget: ScalarPlaneStatisticsBudget) throws {
    try Task.checkCancellation()
    _ = try source.frame.plane.field.requireSourceVolume()
    guard region.reference == .imageFrame(frameIdentity: source.frame.contentIdentity,
      geometryIdentity: source.geometry.contentIdentity), region.grid == source.nativeGrid else {
      throw MedicalPlaneStatisticsRefusal.sourceMismatch
    }
    guard valueDomain == source.valuePipeline.outputDomain else {
      throw MedicalPlaneStatisticsRefusal.valueDomainMismatch
    }
    try self.init(region: region, request: .init(field: source.frame.plane.field, grid: source.nativeGrid,
      region: region.shape, interpolation: .nearest, values: .pipeline(source.valuePipeline)),
      outputValueDomain: valueDomain, sampling: .originalImagePixelCentres, budget: budget)
  }

  private init(region: MedicalPlaneRegion, request: ScalarPlaneStatisticsRequest,
    outputValueDomain: ScalarValueDomainDescriptor, sampling: MedicalPlaneStatisticsSampling,
    budget: ScalarPlaneStatisticsBudget) throws {
    footprint = try ScalarPlaneStatistics.preflight(request, budget: budget)
    self.region = region
    self.request = request
    self.outputValueDomain = outputValueDomain
    self.sampling = sampling
    self.budget = budget
    var encoder = CanonicalDigestEncoder(domain: try .init("voxelia.medical.plane-statistics.v1"))
    encoder.append(region.contentIdentity)
    encoder.append(request.contentIdentity)
    encoder.append(sampling.rawValue)
    contentIdentity = encoder.finalize()
  }

  /// Hosts own asynchronous work, source lifetime and publication. Core owns all
  /// sample traversal, exclusions and numerical arithmetic. Empty inclusion stays
  /// absent with counts; descriptive spread supplies no measurement uncertainty.
  public func summarize() throws -> MedicalPlaneStatistics {
    let numerical = try ScalarPlaneStatistics.execute(request, budget: budget)
    try Task.checkCancellation()
    return .init(region: region, outputValueDomain: outputValueDomain, sampling: sampling,
      planIdentity: contentIdentity, numerical: numerical)
  }
}

public struct MedicalPlaneStatistics: Sendable {
  public let region: MedicalPlaneRegion
  public let outputValueDomain: ScalarValueDomainDescriptor
  public let sampling: MedicalPlaneStatisticsSampling
  public let planIdentity: VoxeliaDigest
  public let numerical: ScalarPlaneStatisticsResult
}
