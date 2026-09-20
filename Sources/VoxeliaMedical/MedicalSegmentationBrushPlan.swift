// SPDX-License-Identifier: MIT
#if !arch(arm64)
  #error("VoxeliaMedical supports ARM64 only.")
#endif
#if !(os(macOS) || os(iOS) || os(tvOS) || os(visionOS))
  #error("VoxeliaMedical supports only Apple operating systems.")
#endif

import VoxeliaCore
import VoxeliaImaging
import VoxeliaSpatial

public enum MedicalSegmentationBrushRefusal: String, CaseIterable, Error, Sendable {
  case editStorageLimitExceeded = "VOX-MED-BRUSH-001"
  case invalidDepth = "VOX-MED-BRUSH-002"
}

public struct MedicalSegmentationBrushLimits: Sendable {
  public let maximumPoints: Int
  public let maximumTests: Int
  public let maximumEdits: Int
  public let maximumEditBytes: Int

  public init(maximumPoints: Int, maximumTests: Int, maximumEdits: Int, maximumEditBytes: Int) throws {
    guard maximumPoints > 0, maximumPoints <= Int.max / MemoryLayout<FinitePoint2D>.stride,
      maximumTests >= 0, maximumEdits >= 0, maximumEditBytes >= 0 else {
      throw MedicalSegmentationRefusal.invalidLimits
    }
    guard maximumEdits <= maximumEditBytes / MemoryLayout<VoxelMembershipEdit>.stride else {
      throw MedicalSegmentationBrushRefusal.editStorageLimitExceeded
    }
    self.maximumPoints = maximumPoints; self.maximumTests = maximumTests
    self.maximumEdits = maximumEdits; self.maximumEditBytes = maximumEditBytes
  }
}

/// Source-bound brush intent on a single prescribed slice. Input points are
/// continuous plane-pixel positions, not screen coordinates. Radius/depth are
/// explicit millimetres; this plan never infers assessment or an editing depth
/// from the displayed slab. Core owns all geometric rasterization.
public struct MedicalSegmentationBrushPlan: Sendable {
  public let reference: MedicalSegmentationReference
  public let segmentContentIdentity: VoxeliaDigest
  /// Logical retained point payload, excluding caller input, allocator overhead
  /// and shared source/coverage storage. Hosts must account for those separately.
  public let retainedPathBytes: Int
  private let geometry: VoxelCenterGeometry
  private let coverage: MedicalSegmentationCoverage
  private let stroke: PlanarVoxelBrushStroke
  private let limits: MedicalSegmentationBrushLimits

  public init(source: MedicalReformatSource, segment: MedicalBinarySegment,
    prescription: MedicalPlanePrescription, slab: MedicalSlabPrescription,
    points: [FinitePoint2D], radiusMM: Double, depthMM: Double,
    limits: MedicalSegmentationBrushLimits) throws {
    try Task.checkCancellation()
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
    guard segment.mask.geometry == geometry else { throw MedicalSegmentationRefusal.geometryMismatch }
    let imageGeometry = try MedicalImageGeometry(source: source)
    retainedPathBytes = points.count * MemoryLayout<FinitePoint2D>.stride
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
    self.geometry = geometry; coverage = segment.coverage; self.limits = limits
  }

  /// Caller input and retained path storage are additional to the edit-array
  /// payload budget. Returns ordered intent only: no source, mask or coverage is
  /// changed. The host still admits/cancels/commits its editing transaction.
  public func assignments(included: Bool) throws -> [VoxelMembershipEdit] {
    try Task.checkCancellation()
    let edits = try stroke.assignments(in: geometry, included: included,
      maximumTests: limits.maximumTests, maximumEdits: limits.maximumEdits)
    if included, case .assessedVoxels(let assessment) = coverage {
      for (index, edit) in edits.enumerated() {
        if index.isMultiple(of: 256) { try Task.checkCancellation() }
        guard try assessment.contains(x: edit.voxel.x, y: edit.voxel.y, z: edit.voxel.z) else {
          throw MedicalSegmentationRefusal.selectionOutsideCoverage
        }
      }
    }
    try Task.checkCancellation()
    return edits
  }
}
