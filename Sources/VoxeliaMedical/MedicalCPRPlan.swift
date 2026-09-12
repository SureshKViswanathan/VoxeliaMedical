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

public enum MedicalCPRStyle: Hashable, Sendable {
  /// Each row follows the centerline's transported transverse normal.
  case straightened
  /// Each row follows one explicit world direction projected perpendicular to
  /// its tangent. This is the retained legacy fixed-reference interpretation;
  /// it does not assert a perspective projection or a unique anatomical axis.
  case stretched(referenceDirection: UnitVector3D)
}

public enum MedicalCPRRefusal: String, CaseIterable, Error, Sendable {
  case invalidSampling = "VOX-MED-CPR-001"
  case samplingLimitExceeded = "VOX-MED-CPR-002"
  case rowOutOfBounds = "VOX-MED-CPR-003"
}

/// Explicit numerical prescription. Row/pixel ceilings bound planning before
/// row allocation; Core separately admits output bytes and execution work.
/// Limits never coarsen the accepted geometry or become successful identity.
public struct MedicalCPRRequest: Hashable, Sendable {
  public let style: MedicalCPRStyle
  public let halfWidthMM: Double
  public let samplesAcross: Int
  public let rollRadians: Double
  public let slab: MedicalSlabPrescription
  public let interpolation: ScalarInterpolation
  public let maximumRowCount: Int
  public let maximumPixelCount: Int

  public init(style: MedicalCPRStyle, halfWidthMM: Double, samplesAcross: Int,
    rollRadians: Double, slab: MedicalSlabPrescription, interpolation: ScalarInterpolation,
    maximumRowCount: Int, maximumPixelCount: Int) throws {
    guard halfWidthMM.isFinite, halfWidthMM > 0, samplesAcross >= 2,
      rollRadians.isFinite, maximumRowCount >= 2, maximumPixelCount >= 4 else {
      throw MedicalCPRRefusal.invalidSampling
    }
    guard samplesAcross <= maximumPixelCount else { throw MedicalCPRRefusal.samplingLimitExceeded }
    self.style = style
    self.halfWidthMM = halfWidthMM
    self.samplesAcross = samplesAcross
    self.rollRadians = rollRadians == 0 ? 0 : rollRadians
    self.slab = slab
    self.interpolation = interpolation
    self.maximumRowCount = maximumRowCount
    self.maximumPixelCount = maximumPixelCount
  }
}

/// A curved raster is an explicit map into the original source, never an
/// original planar image. Each row retains its actual arc station and full world
/// frame. CPR slab depth follows the transverse binormal, unlike a cross-section
/// slab whose depth follows the centerline tangent. All scalar execution remains
/// in Core, using the captured interpreted pipeline exactly once.
public struct MedicalCPRPlan: Sendable {
  public let frames: MedicalCenterlineFrames
  public let style: MedicalCPRStyle
  public let slab: MedicalSlabPrescription
  public let request: ScalarSamplingRequest
  public let outputValueDomain: ScalarValueDomainDescriptor
  public let contentIdentity: VoxeliaDigest

  public init(source: MedicalReformatSource, frames: MedicalCenterlineFrames,
    prescription: MedicalCPRRequest) throws {
    try Task.checkCancellation()
    try frames.validate(source: source)
    let rowCount = frames.geometry.stations.count
    let (pixels, overflow) = rowCount.multipliedReportingOverflow(by: prescription.samplesAcross)
    guard rowCount <= prescription.maximumRowCount, !overflow,
      pixels <= prescription.maximumPixelCount else { throw MedicalCPRRefusal.samplingLimitExceeded }
    let spacing = 2 * prescription.halfWidthMM / Double(prescription.samplesAcross - 1)
    guard spacing.isFinite, spacing > 0 else { throw MedicalCPRRefusal.invalidSampling }
    let imageGeometry = try MedicalImageGeometry(source: source)
    var rows: [CartesianFrame3D] = []
    rows.reserveCapacity(rowCount)
    for (index, station) in frames.geometry.stations.enumerated() {
      if index.isMultiple(of: 128) { try Task.checkCancellation() }
      _ = try imageGeometry.centerlineStationLocation(at: station.frame.origin)
      let transverse: CartesianFrame3D
      switch prescription.style {
      case .straightened:
        transverse = station.frame
      case .stretched(let reference):
        transverse = try .init(origin: station.frame.origin, tangent: station.frame.zAxis,
          transverseReference: reference)
      }
      let rolled = try transverse.rotatingAxes(around: transverse.zAxis, angleRadians: prescription.rollRadians)
      let origin = try rolled.origin.adding(rolled.xAxis.vector.scaled(by: -prescription.halfWidthMM))
      // The rows representation uses only x for across and z for depth.
      // Its y completes the right-handed frame; it is not an inferred row step.
      let oppositeTangent = try rolled.zAxis.vector.scaled(by: -1).normalized()
      rows.append(try .init(origin: origin, xAxis: rolled.xAxis,
        yAxis: oppositeTangent, zAxis: rolled.yAxis, requiring: .rightHanded))
    }
    let geometry = try ScalarSamplingRows(frames: rows, columns: prescription.samplesAcross,
      columnSpacing: spacing, maximumRowCount: prescription.maximumRowCount)
    request = try .init(field: source.field, geometry: .rows(geometry), depth: prescription.slab.depth,
      interpolation: prescription.interpolation, values: .pipeline(source.valuePipeline),
      reduction: prescription.slab.mode.reduction)
    self.frames = frames
    style = prescription.style
    slab = prescription.slab
    outputValueDomain = source.valuePipeline.outputDomain
    var encoder = CanonicalDigestEncoder(domain: try .init("voxelia.medical.cpr-calibrated-coverage.v1"))
    encoder.append(frames.contentIdentity)
    encoder.append(request.contentIdentity)
    encoder.append(slab.mode.rawValue)
    switch style {
    case .straightened: encoder.append("straightened")
    case .stretched(let direction):
      encoder.append("stretched-fixed-reference")
      try encoder.append(direction.x)
      try encoder.append(direction.y)
      try encoder.append(direction.z)
    }
    try encoder.append(prescription.rollRadians)
    try Task.checkCancellation()
    contentIdentity = encoder.finalize()
  }

  /// Distance along the original path, including sampled bends. No Euclidean
  /// distance, row chord or diagonal pixel distance is substituted for arc length.
  public func arcLengthMM(atRow row: Int) throws -> Double {
    guard frames.geometry.stations.indices.contains(row) else { throw MedicalCPRRefusal.rowOutOfBounds }
    return frames.geometry.stations[row].distance
  }

  /// Geometric location of a zero-thickness sample centre in this exact plan.
  /// Product callers must bind the plan to the frame actually presented. A slab
  /// needs a separate sampled-depth witness; its centre is not a selected voxel.
  /// Source exclusion/tissue membership is not established by this location.
  public func sampleCenterLocation(column: Int, row: Int, source: MedicalReformatSource) throws
    -> MedicalImageLocation {
    try frames.validate(source: source)
    guard slab.thicknessMM == 0 else { throw MedicalImageGeometryRefusal.ambiguousProjectionDepth }
    let position = try request.geometry.point(column: column, row: row)
    return try MedicalImageGeometry(source: source).centerlineStationLocation(at: position)
  }
}
