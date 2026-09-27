// SPDX-License-Identifier: MIT
import VoxeliaSpatial

extension MedicalImageFrameGeometry {
  /// Compact-support editing in the actual viewport's coordinate units. Original
  /// frame bounds and closed-path topology must both survive inverse mapping.
  public func deformed(_ points: [MedicalImageFrameLocation], in viewport: MedicalImageFrameViewport,
    from start: MedicalImageFrameLocation, to end: MedicalImageFrameLocation, radius: Double,
    maximumSegmentLength: Double, closed: Bool, maximumPointCount: Int) throws -> [MedicalImageFrameLocation] {
    try deform(points, start: start, end: end, radius: radius, maximumSegmentLength: maximumSegmentLength,
      closed: closed, maximumPointCount: maximumPointCount,
      project: { try project($0, into: viewport) },
      restore: { try location(at: viewport.geometry.referencePosition(at: $0)) })
  }

  public func deformed(_ points: [MedicalImageFrameLocation], in viewport: MedicalContinuousImageFrameViewport,
    from start: MedicalImageFrameLocation, to end: MedicalImageFrameLocation, radius: Double,
    maximumSegmentLength: Double, closed: Bool, maximumPointCount: Int) throws -> [MedicalImageFrameLocation] {
    guard sourceFrameIdentity == viewport.sourceFrameIdentity,
      contentIdentity == viewport.sourceGeometry.contentIdentity else { throw MedicalImageFrameRefusal.sourceMismatch }
    return try deform(points, start: start, end: end, radius: radius, maximumSegmentLength: maximumSegmentLength,
      closed: closed, maximumPointCount: maximumPointCount,
      project: viewport.project,
      restore: { try location(at: viewport.mapping.referencePosition(at: $0)) })
  }

  private func deform(_ points: [MedicalImageFrameLocation], start: MedicalImageFrameLocation,
    end: MedicalImageFrameLocation, radius: Double, maximumSegmentLength: Double, closed: Bool,
    maximumPointCount: Int, project: (MedicalImageFrameLocation) throws -> FinitePoint2D,
    restore: (FinitePoint2D) throws -> MedicalImageFrameLocation) throws -> [MedicalImageFrameLocation] {
    try Task.checkCancellation()
    guard maximumPointCount > 0, points.count >= (closed ? 3 : 2) else {
      throw PlanarPathDeformationError.invalidParameters
    }
    guard points.count <= maximumPointCount else { throw PlanarPathDeformationError.pointLimitExceeded }
    let center = try project(start), target = try project(end)
    let delta = try FinitePoint3D(x: center.x, y: center.y, z: 0)
      .displacement(to: .init(x: target.x, y: target.y, z: 0))
    let operation = try PlanarPathDeformation(center: center, translation: .init(x: delta.x, y: delta.y),
      radius: radius, maximumSegmentLength: maximumSegmentLength)
    let input = try points.map(project)
    let output = try operation.applying(to: input, closed: closed, maximumPointCount: maximumPointCount)
    let restored: [MedicalImageFrameLocation]
    if output == input { restored = points } else { restored = try output.map(restore) }
    if closed {
      _ = try SimplePolygon2D(vertices: restored.map(\.pixel), maximumVertexCount: maximumPointCount, boundaryTolerance: 0)
    }
    try Task.checkCancellation()
    return restored
  }
}
