// SPDX-License-Identifier: MIT

import VoxeliaCore
import VoxeliaImaging
import VoxeliaSpatial

#if !arch(arm64)
  #error("VoxeliaMedical supports ARM64 only.")
#endif
#if !(os(macOS) || os(iOS) || os(tvOS) || os(visionOS))
  #error("VoxeliaMedical supports only macOS, iOS, tvOS and visionOS.")
#endif

public enum MedicalFullDepthProjectionRefusal: String, Error, Sendable {
  case projectionModeRequired = "VOX-MED-FULL-001"
  case sourceMismatch = "VOX-MED-FULL-002"
}

/// Projection across the complete original sample-centre range of a Medical
/// reference stack. The centre can lie between reference planes. No half-voxel
/// padding, active slice, interpolation choice or device budget is invented.
/// Sampling spacing and count limits remain explicit; exceeding them refuses.
public struct MedicalFullDepthProjection: Hashable, Sendable {
  public let sourceFieldIdentity: VoxeliaDigest
  public let referenceStackIdentity: VoxeliaDigest
  public let prescription: MedicalPlanePrescription
  public let slab: MedicalSlabPrescription
  public let contentIdentity: VoxeliaDigest

  public init(
    stack: MedicalReferencePlaneStack, mode: MedicalReformatMode,
    maximumSampleSpacingMM: Double, maximumSamples: Int
  ) throws {
    guard mode != .slice else { throw MedicalFullDepthProjectionRefusal.projectionModeRequired }
    let first = stack.geometry.firstGrid
    let depth = stack.geometry.depth
    let thickness = depth.lastOffset - depth.firstOffset
    let centre = try first.point(column: 0, row: 0, depthOffset: depth.firstOffset + thickness / 2)
    let frame = try CartesianFrame3D(
      origin: centre, xAxis: first.frame.xAxis,
      yAxis: first.frame.yAxis, zAxis: first.frame.zAxis)
    let grid = try ScalarSamplingGrid(
      frame: frame, columns: first.columns, rows: first.rows,
      columnSpacing: first.columnSpacing, rowSpacing: first.rowSpacing)
    prescription = MedicalPlanePrescription(
      grid: grid,
      coordinateSpaceIdentity: stack.coordinateSpaceIdentity, convention: stack.convention)
    slab = try MedicalSlabPrescription(
      mode: mode, thicknessMM: thickness,
      maximumSampleSpacingMM: maximumSampleSpacingMM, maximumSamples: maximumSamples)
    sourceFieldIdentity = stack.sourceFieldIdentity
    referenceStackIdentity = stack.contentIdentity
    var encoder = CanonicalDigestEncoder(
      domain: try VoxeliaDigestDomain("voxelia.medical.full-depth-projection.v1"))
    encoder.append(sourceFieldIdentity)
    encoder.append(referenceStackIdentity)
    encoder.append(prescription.grid.contentIdentity)
    encoder.append(mode.rawValue)
    encoder.append(slab.depth.contentIdentity)
    try encoder.append(maximumSampleSpacingMM)
    encoder.append(UInt64(maximumSamples))
    contentIdentity = encoder.finalize()
  }

  public func plan(source: MedicalReformatSource, interpolation: ScalarInterpolation) throws
    -> MedicalReformatPlan
  {
    guard source.field.fieldIdentity == sourceFieldIdentity else {
      throw MedicalFullDepthProjectionRefusal.sourceMismatch
    }
    return try MedicalReformatPlan(
      source: source, prescription: prescription, slab: slab,
      interpolation: interpolation)
  }
}
