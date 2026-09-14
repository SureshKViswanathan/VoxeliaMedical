// SPDX-License-Identifier: MIT
#if !arch(arm64)
  #error("VoxeliaMedical supports ARM64 only.")
#endif
#if !(os(macOS) || os(iOS) || os(tvOS) || os(visionOS))
  #error("VoxeliaMedical supports only macOS, iOS, tvOS and visionOS.")
#endif

import VoxeliaCore
import VoxeliaImaging
import VoxeliaSpatial

public enum MedicalCenterlineExtractionRefusal: String, CaseIterable, Error, Sendable {
  case incompleteAssessment = "VOX-MED-EXTRACT-001"
  case coincidentSeeds = "VOX-MED-EXTRACT-002"
  case excludedSeed = "VOX-MED-EXTRACT-003"
  case invalidBudget = "VOX-MED-EXTRACT-004"
  case payloadLimitExceeded = "VOX-MED-EXTRACT-005"
}

/// Picked locations remain distinct from the selected voxel centres. No clinical
/// accuracy or lumen-membership claim follows from a reader's chosen segment.
/// Connectivity and distance preference are explicit; no default is inferred.
public struct MedicalCenterlineExtractionIntent: Sendable {
  public let start: MedicalImageLocation
  public let end: MedicalImageLocation
  public let connectivity: VoxelConnectivity
  public let distancePreference: Double

  public init(start: MedicalImageLocation, end: MedicalImageLocation,
    connectivity: VoxelConnectivity, distancePreference: Double) throws {
    guard distancePreference.isFinite, distancePreference >= 0 else {
      throw WeightedVoxelPathRefusal.invalidPreference
    }
    self.start = start; self.end = end; self.connectivity = connectivity
    self.distancePreference = distancePreference == 0 ? 0 : distancePreference
  }
}

/// All three phases share one admitted peak array-payload allowance. This excludes
/// existing immutable source/segment inputs, fixed scalar/digest state and allocator
/// metadata. Path ceilings are reserved conservatively before a distance field
/// exists. The host owns scheduling, reservation against other work and cancellation.
public struct MedicalCenterlineExtractionBudget: Sendable {
  public let distance: BinaryMaskDistanceBudget
  public let path: WeightedVoxelPathBudget
  public let maximumArrayPayloadBytes: Int

  public init(distance: BinaryMaskDistanceBudget, path: WeightedVoxelPathBudget,
    maximumArrayPayloadBytes: Int) throws {
    guard path.maximumPathCount >= 2, maximumArrayPayloadBytes > 0 else {
      throw MedicalCenterlineExtractionRefusal.invalidBudget
    }
    self.distance = distance; self.path = path
    self.maximumArrayPayloadBytes = maximumArrayPayloadBytes
  }
}

public struct MedicalCenterlineExtractionFootprint: Hashable, Sendable {
  public let distancePhaseBytes: Int
  public let pathPhaseBytes: Int
  public let conversionPhaseBytes: Int
  public var peakArrayPayloadBytes: Int { max(distancePhaseBytes, max(pathPhaseBytes, conversionPhaseBytes)) }
}

/// Source-bound path suggestion. Locations are original voxel centres; the picked
/// endpoints remain in intent. Core's weighted cost is not an anatomical length
/// or radius. Physical path length is centerline.path.length in millimetres.
/// No implicit smoothing, decimation, review acceptance or frame publication occurs.
public struct MedicalCenterlineExtraction: Sendable {
  public let centerline: MedicalCenterline
  public let locations: [MedicalImageLocation]
  public let intent: MedicalCenterlineExtractionIntent
  public let startVoxel: VoxelSelectionSeed
  public let endVoxel: VoxelSelectionSeed
  public let segmentIdentity: VoxeliaDigest
  public let weightedPathIdentity: VoxeliaDigest
  public let weightedCost: Double
  public let contentIdentity: VoxeliaDigest
  public let footprint: MedicalCenterlineExtractionFootprint
}

/// Medical applicability around Core's sole distance/path implementations. Unknown
/// assessment cannot masquerade as a wall: this operation requires every source
/// voxel assessed. Core still uses only in-grid background and refuses full masks.
public struct MedicalCenterlineExtractionPlan: Sendable {
  public let startVoxel: VoxelSelectionSeed
  public let endVoxel: VoxelSelectionSeed
  public let contentIdentity: VoxeliaDigest
  public let footprint: MedicalCenterlineExtractionFootprint
  private let source: MedicalReformatSource
  private let segment: MedicalBinarySegment
  private let intent: MedicalCenterlineExtractionIntent
  private let budget: MedicalCenterlineExtractionBudget

  public init(source: MedicalReformatSource, segment: MedicalBinarySegment,
    intent: MedicalCenterlineExtractionIntent, budget: MedicalCenterlineExtractionBudget) throws {
    try Task.checkCancellation()
    try segment.reference.validate(.init(source: source))
    let volume = try source.field.requireSourceVolume()
    guard segment.mask.geometry == volume.geometry else { throw MedicalSegmentationRefusal.geometryMismatch }
    guard segment.assessedVoxelCount == volume.geometry.dimensions.voxelCount else {
      throw MedicalCenterlineExtractionRefusal.incompleteAssessment
    }
    let geometry = try MedicalImageGeometry(source: source)
    try geometry.validateCenterlineLocation(intent.start)
    try geometry.validateCenterlineLocation(intent.end)
    let sampler = try ScalarVolumeSampler(volume: volume)
    startVoxel = try Self.seed(intent.start, sampler: sampler, mask: segment.mask)
    endVoxel = try Self.seed(intent.end, sampler: sampler, mask: segment.mask)
    guard startVoxel != endVoxel else { throw MedicalCenterlineExtractionRefusal.coincidentSeeds }
    let distance = try BinaryMaskDistanceTransform.preflight(segment.mask, budget: budget.distance)
    let distancePhase = try Self.add(distance.outputBytes, distance.workingBytes)
    let pathPhase = try Self.add(distance.outputBytes,
      Self.add(budget.path.maximumOutputBytes, budget.path.maximumWorkingBytes))
    let count = min(segment.mask.selectedVoxelCount, budget.path.maximumPathCount)
    let conversion = try Self.multiply(count,
      MemoryLayout<MedicalImageLocation>.stride + MemoryLayout<FinitePoint3D>.stride + MemoryLayout<Double>.stride)
    let conversionPhase = try Self.add(distance.outputBytes, Self.add(budget.path.maximumOutputBytes, conversion))
    footprint = .init(distancePhaseBytes: distancePhase, pathPhaseBytes: pathPhase, conversionPhaseBytes: conversionPhase)
    guard footprint.peakArrayPayloadBytes <= budget.maximumArrayPayloadBytes else {
      throw MedicalCenterlineExtractionRefusal.payloadLimitExceeded
    }
    self.source = source; self.segment = segment; self.intent = intent; self.budget = budget
    var encoder = CanonicalDigestEncoder(domain: try .init("voxelia.medical.centerline-extraction-plan.v1"))
    segment.reference.append(to: &encoder)
    encoder.append(segment.contentIdentity)
    for (location, seed) in [(intent.start, startVoxel), (intent.end, endVoxel)] {
      try encoder.append(location.position.x); try encoder.append(location.position.y); try encoder.append(location.position.z)
      encoder.append(UInt64(seed.x)); encoder.append(UInt64(seed.y)); encoder.append(UInt64(seed.z))
    }
    encoder.append(intent.connectivity.rawValue); try encoder.append(intent.distancePreference)
    try Task.checkCancellation()
    contentIdentity = encoder.finalize()
  }

  public func extract() throws -> MedicalCenterlineExtraction {
    try Task.checkCancellation()
    let distance = try BinaryMaskDistanceTransform.execute(segment.mask, budget: budget.distance)
    let request = try WeightedVoxelPathRequest(mask: segment.mask, distanceField: distance,
      start: startVoxel, end: endVoxel, connectivity: intent.connectivity, distancePreference: intent.distancePreference)
    let path = try WeightedVoxelPathExtraction.execute(request, budget: budget.path)
    let geometry = try MedicalImageGeometry(source: source)
    var locations: [MedicalImageLocation] = []
    locations.reserveCapacity(path.indices.count)
    for index in path.indices {
      try Task.checkCancellation()
      let point = try path.geometry.worldCenter(x: index.x, y: index.y, z: index.z)
      locations.append(try geometry.centerlineStationLocation(at: point))
    }
    let centerline = try MedicalCenterline(source: source, locations: locations,
      maximumPointCount: budget.path.maximumPathCount)
    var encoder = CanonicalDigestEncoder(domain: try .init("voxelia.medical.centerline-extraction.v1"))
    encoder.append(contentIdentity); encoder.append(path.requestIdentity); encoder.append(centerline.contentIdentity)
    try Task.checkCancellation()
    return .init(centerline: centerline, locations: locations, intent: intent,
      startVoxel: startVoxel, endVoxel: endVoxel, segmentIdentity: segment.contentIdentity,
      weightedPathIdentity: path.requestIdentity, weightedCost: path.totalCost,
      contentIdentity: encoder.finalize(), footprint: footprint)
  }

  private static func seed(_ location: MedicalImageLocation, sampler: ScalarVolumeSampler,
    mask: BinaryVoxelMask) throws -> VoxelSelectionSeed {
    let selected = sampler.nearestVoxelIndices(atWorldPoint: location.position)
    guard let x = selected.x, let y = selected.y, let z = selected.z else {
      throw MedicalImageGeometryRefusal.outsideSource
    }
    guard try mask.contains(x: x, y: y, z: z) else { throw MedicalCenterlineExtractionRefusal.excludedSeed }
    return .init(x: x, y: y, z: z)
  }

  private static func add(_ first: Int, _ second: Int) throws -> Int {
    let result = first.addingReportingOverflow(second)
    guard !result.overflow else { throw MedicalCenterlineExtractionRefusal.payloadLimitExceeded }
    return result.partialValue
  }

  private static func multiply(_ first: Int, _ second: Int) throws -> Int {
    let result = first.multipliedReportingOverflow(by: second)
    guard !result.overflow else { throw MedicalCenterlineExtractionRefusal.payloadLimitExceeded }
    return result.partialValue
  }
}
