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

public enum MedicalImageGeometryRefusal: String, Error, Sendable {
  case sourceMismatch = "VOX-MED-GEO-001"
  case outsidePlane = "VOX-MED-GEO-002"
  case outsideSource = "VOX-MED-GEO-003"
  case ambiguousProjectionDepth = "VOX-MED-GEO-004"
}

/// A geometric position in millimetres, bound to an original field and its
/// interpreted coordinate space. It is not a scalar probe or proof of tissue
/// membership: positions in excluded/padding regions still have geometry.
public struct MedicalImageLocation: Hashable, Sendable {
  public let position: FinitePoint3D
  public let sourceFieldIdentity: VoxeliaDigest
  public let coordinateSpaceIdentity: VoxeliaOpaqueIdentity
  public let convention: MedicalCoordinateConvention

  fileprivate init(position: FinitePoint3D, geometry: MedicalImageGeometry) {
    self.position = position
    sourceFieldIdentity = geometry.sourceFieldIdentity
    coordinateSpaceIdentity = geometry.coordinateSpaceIdentity
    convention = geometry.convention
  }
}

/// Source applicability and medical units over Core's continuous geometry.
/// This value retains geometry and opaque identities, never source samples.
public struct MedicalImageGeometry: Sendable {
  public let sourceFieldIdentity: VoxeliaDigest
  public let coordinateSpaceIdentity: VoxeliaOpaqueIdentity
  public let convention: MedicalCoordinateConvention
  private let volume: VoxelCoordinateProjection

  public init(source: MedicalReformatSource) throws {
    volume = try VoxelCoordinateProjection(geometry: source.field.requireSourceVolume().geometry)
    sourceFieldIdentity = source.field.fieldIdentity
    coordinateSpaceIdentity = source.coordinateSpaceIdentity
    convention = source.convention
  }

  /// Navigation on the prescribed centre plane, including when viewing a slab.
  /// No assertion is made about which depth contributed a projected pixel.
  public func centerPlaneLocation(at pixel: FinitePoint2D,
      in prescription: MedicalPlanePrescription) throws -> MedicalImageLocation {
    try validate(prescription)
    let projection = try ScalarPlaneProjection(grid: prescription.grid)
    guard projection.contains(pixel) else { throw MedicalImageGeometryRefusal.outsidePlane }
    let position = try projection.worldPosition(at: pixel)
    guard try volume.contains(position) else { throw MedicalImageGeometryRefusal.outsideSource }
    return MedicalImageLocation(position: position, geometry: self)
  }

  /// A projected slab does not provide a unique anatomical depth. Without a
  /// depth witness, quantitative point selection requires zero thickness.
  public func measurementLocation(at pixel: FinitePoint2D,
      in prescription: MedicalPlanePrescription, slab: MedicalSlabPrescription) throws -> MedicalImageLocation {
    guard slab.thicknessMM == 0 else { throw MedicalImageGeometryRefusal.ambiguousProjectionDepth }
    return try centerPlaneLocation(at: pixel, in: prescription)
  }

  public func project(_ location: MedicalImageLocation,
      onto prescription: MedicalPlanePrescription) throws -> ScalarPlanePosition {
    try validate(location)
    try validate(prescription)
    return try ScalarPlaneProjection(grid: prescription.grid).planePosition(of: location.position)
  }

  /// Nearest reference centre for an already validated point in the original
  /// voxel support. Physical support can extend beyond the outer sample centre.
  public func nearestPlaneIndex(to location: MedicalImageLocation,
      in stack: MedicalReferencePlaneStack) throws -> Int {
    try validate(location)
    guard stack.sourceFieldIdentity == sourceFieldIdentity else { throw MedicalImageGeometryRefusal.sourceMismatch }
    try validate(stack.prescription(at: 0))
    return try stack.geometry.nearestPlaneIndex(to: location.position, clampingToEndpoints: true)
  }

  /// Physical Euclidean distance; the caller explicitly supplies coordinate
  /// uncertainty. No intensity calibration or assumed pixel spacing is used.
  public func distance(from start: MedicalImageLocation, to end: MedicalImageLocation,
      coordinateStandardUncertaintyMM: Double = 0) throws -> MedicalMeasurement {
    try validate(start)
    try validate(end)
    return try MedicalMeasurementAlgorithms.distance(from: start.position, to: end.position,
        coordinateStandardUncertainty: coordinateStandardUncertaintyMM)
  }

  private func validate(_ prescription: MedicalPlanePrescription) throws {
    guard prescription.coordinateSpaceIdentity == coordinateSpaceIdentity else {
      throw MedicalReformatRefusal.coordinateSpaceMismatch
    }
    guard prescription.convention == convention else { throw MedicalReformatRefusal.coordinateConventionMismatch }
  }

  private func validate(_ location: MedicalImageLocation) throws {
    guard location.sourceFieldIdentity == sourceFieldIdentity else { throw MedicalImageGeometryRefusal.sourceMismatch }
    guard location.coordinateSpaceIdentity == coordinateSpaceIdentity else { throw MedicalReformatRefusal.coordinateSpaceMismatch }
    guard location.convention == convention else { throw MedicalReformatRefusal.coordinateConventionMismatch }
    guard try volume.contains(location.position) else { throw MedicalImageGeometryRefusal.outsideSource }
  }
}

extension MedicalImageGeometry {
  /// All three points must belong to this original source and coordinate space.
  /// Picking applicability remains the responsibility of measurementLocation.
  public func angle(from start: MedicalImageLocation, at vertex: MedicalImageLocation,
    to end: MedicalImageLocation, standardUncertaintyDegrees: Double) throws -> MedicalMeasurement {
    try validate(start)
    try validate(vertex)
    try validate(end)
    return try MedicalMeasurementAlgorithms.angle(from: start.position, at: vertex.position,
      to: end.position, standardUncertaintyDegrees: standardUncertaintyDegrees)
  }
}

extension MedicalImageGeometry {
  /// Continuous centre of the original sample-centre box, including centres
  /// between reference slices. Core owns affine bounds and coordinate mapping.
  public func centerLocation() throws -> MedicalImageLocation {
    let projection = try VoxelGridProjection(geometry: volume.geometry, onto: volume.geometry.frame)
    let bounds = projection.sampleCenters
    let center = try bounds.minimum.adding(bounds.extent.scaled(by: 0.5))
    let location = MedicalImageLocation(position: try projection.projectedToWorld.transform(center), geometry: self)
    try validate(location)
    return location
  }

  /// Preserve in-plane coordinates while relocating to a prescribed centre
  /// plane. Outside-plane/source positions refuse; no voxel clamp is inferred.
  public func location(on prescription: MedicalPlanePrescription,
    preservingInPlanePositionOf location: MedicalImageLocation) throws -> MedicalImageLocation {
    let projected = try project(location, onto: prescription)
    return try centerPlaneLocation(at: projected.pixel, in: prescription)
  }
}

extension MedicalImageGeometry {
  /// Internal bridge from a completed source-sampling witness. Public callers
  /// cannot turn an arbitrary world point into a source-bound image location.
  func sampledLocation(at position: FinitePoint3D, sourceFieldIdentity: VoxeliaDigest) throws
    -> MedicalImageLocation {
    guard sourceFieldIdentity == self.sourceFieldIdentity else { throw MedicalImageGeometryRefusal.sourceMismatch }
    let location = MedicalImageLocation(position: position, geometry: self)
    try validate(location)
    return location
  }
}

extension MedicalImageGeometry {
  /// Internal path ingress reuses the complete original-location validation.
  func validateCenterlineLocation(_ location: MedicalImageLocation) throws {
    try validate(location)
  }

  /// Internal station admission after Core interpolates an admitted source path.
  /// No intensity or tissue membership is implied by geometric containment.
  func centerlineStationLocation(at position: FinitePoint3D) throws -> MedicalImageLocation {
    let location = MedicalImageLocation(position: position, geometry: self)
    try validate(location)
    return location
  }
}
