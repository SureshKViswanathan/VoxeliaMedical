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

public enum MedicalCenterlineRefusal: String, CaseIterable, Error, Sendable {
  case invalidSectionSampling = "VOX-MED-PATH-001"
  case sectionLimitExceeded = "VOX-MED-PATH-002"
  case stationOutOfBounds = "VOX-MED-PATH-003"
}

/// The selected station's normal/binormal plane, optionally rolled about its
/// tangent. Slab depth runs along the tangent, not a CPR ribbon's transverse
/// depth axis. Caller controls are explicit; no width, density or mode is inferred.
public struct MedicalCenterlineSectionRequest: Hashable, Sendable {
  public let stationIndex: Int
  public let halfWidthMM: Double
  public let samplesPerSide: Int
  public let rollRadians: Double
  public let slab: MedicalSlabPrescription
  public let interpolation: ScalarInterpolation

  public init(stationIndex: Int, halfWidthMM: Double, samplesPerSide: Int,
    maximumSamplesPerSide: Int, rollRadians: Double, slab: MedicalSlabPrescription,
    interpolation: ScalarInterpolation) throws {
    guard stationIndex >= 0, halfWidthMM.isFinite, halfWidthMM > 0,
      samplesPerSide >= 2, maximumSamplesPerSide >= 2, rollRadians.isFinite else {
      throw MedicalCenterlineRefusal.invalidSectionSampling
    }
    guard samplesPerSide <= maximumSamplesPerSide else { throw MedicalCenterlineRefusal.sectionLimitExceeded }
    self.stationIndex = stationIndex
    self.halfWidthMM = halfWidthMM
    self.samplesPerSide = samplesPerSide
    self.rollRadians = rollRadians == 0 ? 0 : rollRadians
    self.slab = slab
    self.interpolation = interpolation
  }
}

/// Immutable numerical planning evidence. Arc length locates this station along
/// the original centerline; it is not inferred from displayed pixel distance.
/// The centre is geometric even when excluded; slab output has no unique depth
/// witness merely because its centre location is available.
public struct MedicalCenterlineSection: Sendable {
  public let frameSequenceIdentity: VoxeliaDigest
  public let stationIndex: Int
  public let arcLengthMM: Double
  public let center: MedicalImageLocation
  public let plan: MedicalReformatPlan
  public let contentIdentity: VoxeliaDigest

  fileprivate init(frames: MedicalCenterlineFrames, request: MedicalCenterlineSectionRequest,
    center: MedicalImageLocation, plan: MedicalReformatPlan) throws {
    frameSequenceIdentity = frames.contentIdentity
    stationIndex = request.stationIndex
    arcLengthMM = frames.geometry.stations[stationIndex].distance
    self.center = center
    self.plan = plan
    var encoder = CanonicalDigestEncoder(domain: try .init("voxelia.medical.centerline-section.v1"))
    encoder.append(frameSequenceIdentity)
    encoder.append(UInt64(stationIndex))
    try encoder.append(arcLengthMM)
    encoder.append(plan.contentIdentity)
    contentIdentity = encoder.finalize()
  }
}

extension MedicalCenterlineFrames {
  public func crossSection(source: MedicalReformatSource, request: MedicalCenterlineSectionRequest) throws
    -> MedicalCenterlineSection {
    try Task.checkCancellation()
    try validate(source: source)
    guard geometry.stations.indices.contains(request.stationIndex) else { throw MedicalCenterlineRefusal.stationOutOfBounds }
    let station = geometry.stations[request.stationIndex]
    let imageGeometry = try MedicalImageGeometry(source: source)
    let center = try imageGeometry.centerlineStationLocation(at: station.frame.origin)
    let frame = try station.frame.rotatingAxes(around: station.frame.zAxis, angleRadians: request.rollRadians)
    let firstCenter = try center.position.adding(frame.xAxis.vector.scaled(by: -request.halfWidthMM))
      .adding(frame.yAxis.vector.scaled(by: -request.halfWidthMM))
    let spacing = 2 * request.halfWidthMM / Double(request.samplesPerSide - 1)
    let grid = try ScalarSamplingGrid(frame: .init(origin: firstCenter,
      xAxis: frame.xAxis, yAxis: frame.yAxis, zAxis: frame.zAxis, requiring: frame.handedness),
      columns: request.samplesPerSide, rows: request.samplesPerSide,
      columnSpacing: spacing, rowSpacing: spacing)
    let prescription = MedicalPlanePrescription(grid: grid,
      coordinateSpaceIdentity: coordinateSpaceIdentity, convention: convention)
    let plan = try MedicalReformatPlan(source: source, prescription: prescription,
      slab: request.slab, interpolation: request.interpolation)
    try Task.checkCancellation()
    return try MedicalCenterlineSection(frames: self, request: request, center: center, plan: plan)
  }
}
