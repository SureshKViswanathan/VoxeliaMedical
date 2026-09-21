// SPDX-License-Identifier: MIT
import VoxeliaCore
import VoxeliaImaging
import VoxeliaSpatial

/// Exact fractional intent on an explicitly prescribed slice. Core owns stroke
/// rasterization; Medical validates source, prescription and independent assessment.
/// Neither zero nor a positive numerator may implicitly expand assessment.
public struct MedicalFractionalSegmentationBrushPlan: Sendable {
  public let reference: MedicalSegmentationReference
  public let segmentContentIdentity: VoxeliaDigest
  public let retainedPathBytes: Int
  private let geometry: VoxelCenterGeometry
  private let coverage: MedicalSegmentationCoverage
  private let maximum: UInt16
  private let stroke: PlanarVoxelBrushStroke
  private let limits: MedicalSegmentationBrushLimits

  /// maximumEditBytes admits simultaneous Core coordinate intent and exact-value
  /// output. Caller input and retained path payload are additional to that peak.
  public init(source: MedicalReformatSource, segment: MedicalFractionalSegment,
    prescription: MedicalPlanePrescription, slab: MedicalSlabPrescription,
    points: [FinitePoint2D], radiusMM: Double, depthMM: Double,
    limits: MedicalSegmentationBrushLimits) throws {
    try Task.checkCancellation()
    let stride = MemoryLayout<VoxelMembershipEdit>.stride + MemoryLayout<VoxelByteEdit>.stride
    guard limits.maximumEdits <= limits.maximumEditBytes / stride else {
      throw MedicalSegmentationBrushRefusal.editStorageLimitExceeded
    }
    guard !points.isEmpty, points.count <= limits.maximumPoints else {
      throw PlanarVoxelBrushError.invalidParameters
    }
    guard slab.mode == .slice, slab.thicknessMM == 0 else {
      throw MedicalPlaneStatisticsRefusal.projectedDepthUnsupported
    }
    guard depthMM.isFinite, depthMM >= 0, depthMM == 0 || depthMM / 2 > 0 else {
      throw MedicalSegmentationBrushRefusal.invalidDepth
    }
    let reference = MedicalSegmentationReference(source: source)
    try segment.reference.validate(reference)
    let geometry = try source.field.requireSourceVolume().geometry
    guard segment.numerators.geometry == geometry else { throw MedicalSegmentationRefusal.geometryMismatch }
    let imageGeometry = try MedicalImageGeometry(source: source)
    var physical: [FinitePoint2D] = []
    physical.reserveCapacity(points.count)
    for (index, point) in points.enumerated() {
      if index.isMultiple(of: 256) { try Task.checkCancellation() }
      _ = try imageGeometry.measurementLocation(at: point, in: prescription, slab: slab)
      physical.append(try .init(x: point.x * prescription.grid.columnSpacing,
        y: point.y * prescription.grid.rowSpacing))
    }
    stroke = try .init(frame: prescription.grid.frame, points: physical,
      radius: radiusMM, halfDepth: depthMM / 2, maximumPointCount: limits.maximumPoints)
    self.reference = reference; segmentContentIdentity = segment.contentIdentity
    retainedPathBytes = points.count * MemoryLayout<FinitePoint2D>.stride
    self.geometry = geometry; coverage = segment.coverage; maximum = segment.maximum
    self.limits = limits
    try Task.checkCancellation()
  }

  public func assignments(numerator: UInt8) throws -> [VoxelByteEdit] {
    try Task.checkCancellation()
    guard UInt16(numerator) <= maximum else {
      throw MedicalFractionalSegmentationRefusal.numeratorExceedsMaximum
    }
    // Membership here is only Core's existing geometric coordinate carrier.
    // No fractional samples are read, thresholded or converted to a binary mask.
    let coordinates = try stroke.assignments(in: geometry, included: true,
      maximumTests: limits.maximumTests, maximumEdits: limits.maximumEdits)
    var result: [VoxelByteEdit] = []
    result.reserveCapacity(coordinates.count)
    for (index, coordinate) in coordinates.enumerated() {
      if index.isMultiple(of: 256) { try Task.checkCancellation() }
      if case .assessedVoxels(let assessment) = coverage {
        guard try assessment.contains(x: coordinate.voxel.x, y: coordinate.voxel.y, z: coordinate.voxel.z) else {
          throw MedicalSegmentationRefusal.selectionOutsideCoverage
        }
      }
      result.append(.init(voxel: coordinate.voxel, value: numerator))
    }
    try Task.checkCancellation()
    return result
  }
}
