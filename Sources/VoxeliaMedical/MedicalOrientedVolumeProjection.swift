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

public enum MedicalOrientedVolumeProjectionRefusal: String, CaseIterable, Error, Sendable {
  case projectionRequired = "VOX-MED-ORBIT-001"
  case sourceMismatch = "VOX-MED-ORBIT-002"
  case valuePipelineMismatch = "VOX-MED-ORBIT-003"
}

/// An oriented projection of the complete original voxel support. The input
/// prescription supplies axes and spatial meaning; its crop, pan and raster
/// density do not crop the original volume. Rotation is about an explicit world
/// direction in radians. Core owns rotation, bounds and raster count derivation.
///
/// Unlike MedicalFullDepthProjection's sample-centre interval, this contract
/// includes half-voxel physical support at both depth ends. Core sampling still
/// determines coverage: empty positions never contribute fabricated values.
/// The caller supplies every sampling limit. No automatic coarsening, renderer,
/// playback scheduling, active plane or source storage is owned here.
public struct MedicalOrientedVolumeProjection: Hashable, Sendable {
  public let sourceFieldIdentity: VoxeliaDigest
  public let valuePipelineIdentity: VoxeliaDigest
  public let prescription: MedicalPlanePrescription
  public let slab: MedicalSlabPrescription
  public let contentIdentity: VoxeliaDigest

  public init(
    source: MedicalReformatSource, orientation: MedicalPlanePrescription,
    rotationAxis: UnitVector3D, angleRadians: Double,
    mode: MedicalReformatMode, sampling: MedicalReferencePlaneSampling
  ) throws {
    guard mode != .slice else { throw MedicalOrientedVolumeProjectionRefusal.projectionRequired }
    guard source.coordinateSpaceIdentity == orientation.coordinateSpaceIdentity else {
      throw MedicalReformatRefusal.coordinateSpaceMismatch
    }
    guard source.convention == orientation.convention else {
      throw MedicalReformatRefusal.coordinateConventionMismatch
    }
    let original = try source.field.requireSourceVolume()
    let axes = try orientation.grid.frame.rotatingAxes(
      around: rotationAxis, angleRadians: angleRadians)
    // Rebase onto the source before fitting. Display translation must not lose
    // precision or alter complete-volume bounds during repeated interaction.
    let frame = try CartesianFrame3D(
      origin: original.geometry.frame.origin, xAxis: axes.xAxis,
      yAxis: axes.yAxis, zAxis: axes.zAxis, requiring: axes.handedness)
    let stack = try ScalarVolumePlaneStack(
      geometry: original.geometry, frame: frame,
      maximumSpacing: sampling.coreSpacing, maximumCounts: sampling.maximumCounts)
    let first = stack.firstGrid
    let centre = try first.point(column: 0, row: 0, depthOffset: stack.depth.lastOffset / 2)
    let grid = try ScalarSamplingGrid(
      frame: CartesianFrame3D(origin: centre, xAxis: frame.xAxis,
        yAxis: frame.yAxis, zAxis: frame.zAxis, requiring: frame.handedness),
      columns: first.columns, rows: first.rows,
      columnSpacing: first.columnSpacing, rowSpacing: first.rowSpacing)
    prescription = MedicalPlanePrescription(grid: grid,
      coordinateSpaceIdentity: source.coordinateSpaceIdentity, convention: source.convention)
    slab = try MedicalSlabPrescription(mode: mode,
      thicknessMM: stack.projection.voxelSupport.extent.z,
      maximumSampleSpacingMM: sampling.maximumThroughPlaneSpacingMM,
      maximumSamples: sampling.maximumCounts.z)
    sourceFieldIdentity = source.field.fieldIdentity
    valuePipelineIdentity = source.valuePipeline.contentIdentity
    var encoder = CanonicalDigestEncoder(
      domain: try .init("voxelia.medical.oriented-volume-projection.v1"))
    encoder.append(sourceFieldIdentity)
    encoder.append(valuePipelineIdentity)
    encoder.append(stack.contentIdentity)
    encoder.append(grid.contentIdentity)
    encoder.append(slab.depth.contentIdentity)
    encoder.append(mode.rawValue)
    encoder.append(source.coordinateSpaceIdentity.digest)
    encoder.append(source.convention.identifier.rawValue)
    encoder.append(source.convention.positiveX.rawValue)
    encoder.append(source.convention.positiveY.rawValue)
    encoder.append(source.convention.positiveZ.rawValue)
    contentIdentity = encoder.finalize()
  }

  public func plan(source: MedicalReformatSource, interpolation: ScalarInterpolation) throws
    -> MedicalReformatPlan
  {
    guard source.field.fieldIdentity == sourceFieldIdentity else {
      throw MedicalOrientedVolumeProjectionRefusal.sourceMismatch
    }
    guard source.valuePipeline.contentIdentity == valuePipelineIdentity else {
      throw MedicalOrientedVolumeProjectionRefusal.valuePipelineMismatch
    }
    return try MedicalReformatPlan(source: source, prescription: prescription,
      slab: slab, interpolation: interpolation)
  }
}
