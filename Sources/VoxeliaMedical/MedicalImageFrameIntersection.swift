// SPDX-License-Identifier: MIT

#if !arch(arm64)
  #error("VoxeliaMedical supports ARM64 only.")
#endif
#if !(os(macOS) || os(iOS) || os(tvOS) || os(visionOS))
  #error("VoxeliaMedical supports only macOS, iOS, tvOS and visionOS.")
#endif

import VoxeliaCore
import VoxeliaSpatial

public enum MedicalImageFrameIntersectionRefusal: String, CaseIterable, Error, Sendable {
  case duplicateFrame = "VOX-MED-LINK-001"
  case sourceMetricGeometryUnavailable = "VOX-MED-LINK-002"
  case targetMetricGeometryUnavailable = "VOX-MED-LINK-003"
  case sourcePatientGeometryUnavailable = "VOX-MED-LINK-004"
  case targetPatientGeometryUnavailable = "VOX-MED-LINK-005"
  case sourceCoordinateSpaceUnavailable = "VOX-MED-LINK-006"
  case targetCoordinateSpaceUnavailable = "VOX-MED-LINK-007"
  case coordinateSpaceMismatch = "VOX-MED-LINK-008"
  case coordinateConventionMismatch = "VOX-MED-LINK-009"
  case degenerateImageBounds = "VOX-MED-LINK-010"
}

public struct MedicalImageFrameIntersectionSegment: Hashable, Sendable {
  public let sourceStart: MedicalImageFrameLocation
  public let sourceEnd: MedicalImageFrameLocation
  public let targetStart: MedicalImageFrameLocation
  public let targetEnd: MedicalImageFrameLocation
}

public enum MedicalImageFrameIntersectionDecision: Hashable, Sendable {
  case segment(MedicalImageFrameIntersectionSegment)
  case parallel
  case disjoint
}

/// Bound to both exact source geometries even when no visible segment exists.
public struct MedicalImageFrameIntersectionResult: Hashable, Sendable {
  public let sourceFrameIdentity: VoxeliaDigest
  public let targetFrameIdentity: VoxeliaDigest
  public let sourceGeometryIdentity: VoxeliaDigest
  public let targetGeometryIdentity: VoxeliaDigest
  public let decision: MedicalImageFrameIntersectionDecision
  public let contentIdentity: VoxeliaDigest
}

public enum MedicalImageFrameIntersection {
  /// Matching interpreted coordinate spaces and conventions are mandatory; this
  /// operation supplies no registration. Core performs the bounded intersection.
  /// Caller lengths/tolerances are millimetres. Bounds are corner-pixel centres,
  /// not display-aspect extents or an inferred half-pixel field of view.
  public static func evaluate(source: MedicalImageFrameGeometry, target: MedicalImageFrameGeometry,
    limits: PlanarPatchIntersectionLimits) throws -> MedicalImageFrameIntersectionResult {
    guard source.sourceFrameIdentity != target.sourceFrameIdentity else {
      throw MedicalImageFrameIntersectionRefusal.duplicateFrame
    }
    guard let sourceSpacing = source.pixelSpacing else {
      throw MedicalImageFrameIntersectionRefusal.sourceMetricGeometryUnavailable
    }
    guard let targetSpacing = target.pixelSpacing else {
      throw MedicalImageFrameIntersectionRefusal.targetMetricGeometryUnavailable
    }
    guard let sourcePlane = source.patientPlane else {
      throw MedicalImageFrameIntersectionRefusal.sourcePatientGeometryUnavailable
    }
    guard let targetPlane = target.patientPlane else {
      throw MedicalImageFrameIntersectionRefusal.targetPatientGeometryUnavailable
    }
    guard let sourceSpace = source.coordinateSpaceIdentity else {
      throw MedicalImageFrameIntersectionRefusal.sourceCoordinateSpaceUnavailable
    }
    guard let targetSpace = target.coordinateSpaceIdentity else {
      throw MedicalImageFrameIntersectionRefusal.targetCoordinateSpaceUnavailable
    }
    guard sourceSpace == targetSpace else { throw MedicalImageFrameIntersectionRefusal.coordinateSpaceMismatch }
    guard sourcePlane.convention == targetPlane.convention else {
      throw MedicalImageFrameIntersectionRefusal.coordinateConventionMismatch
    }
    guard source.columns > 1, source.rows > 1, target.columns > 1, target.rows > 1 else {
      throw MedicalImageFrameIntersectionRefusal.degenerateImageBounds
    }
    let sourcePatch = try PlanarPatch3D(frame: sourcePlane.frame,
      width: Double(source.columns - 1) * sourceSpacing.columnMillimetres,
      height: Double(source.rows - 1) * sourceSpacing.rowMillimetres)
    let targetPatch = try PlanarPatch3D(frame: targetPlane.frame,
      width: Double(target.columns - 1) * targetSpacing.columnMillimetres,
      height: Double(target.rows - 1) * targetSpacing.rowMillimetres)
    let decision: MedicalImageFrameIntersectionDecision
    switch try PlanarPatchIntersection.evaluate(source: sourcePatch, target: targetPatch, limits: limits) {
    case .parallel: decision = .parallel
    case .disjoint: decision = .disjoint
    case .segment(let segment):
      func location(_ point: FinitePoint2D, in geometry: MedicalImageFrameGeometry,
        spacing: MedicalImagePixelSpacing) throws -> MedicalImageFrameLocation {
        try geometry.location(at: .init(x: point.x / spacing.columnMillimetres, y: point.y / spacing.rowMillimetres))
      }
      decision = try .segment(.init(
        sourceStart: location(segment.sourceStart, in: source, spacing: sourceSpacing),
        sourceEnd: location(segment.sourceEnd, in: source, spacing: sourceSpacing),
        targetStart: location(segment.targetStart, in: target, spacing: targetSpacing),
        targetEnd: location(segment.targetEnd, in: target, spacing: targetSpacing)))
    }
    var encoder = CanonicalDigestEncoder(
      domain: try VoxeliaDigestDomain("voxelia.medical.image-frame-intersection.v1"))
    encoder.append(source.contentIdentity)
    encoder.append(target.contentIdentity)
    try encoder.append(limits.minimumSineAngle)
    try encoder.append(limits.minimumSegmentLength)
    try encoder.append(limits.boundaryTolerance)
    switch decision {
    case .parallel: encoder.append("parallel")
    case .disjoint: encoder.append("disjoint")
    case .segment(let segment):
      encoder.append("segment")
      for point in [segment.sourceStart.pixel, segment.sourceEnd.pixel,
        segment.targetStart.pixel, segment.targetEnd.pixel] {
        try encoder.append(point.x)
        try encoder.append(point.y)
      }
    }
    return MedicalImageFrameIntersectionResult(sourceFrameIdentity: source.sourceFrameIdentity,
      targetFrameIdentity: target.sourceFrameIdentity, sourceGeometryIdentity: source.contentIdentity,
      targetGeometryIdentity: target.contentIdentity, decision: decision, contentIdentity: encoder.finalize())
  }
}
