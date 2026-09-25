// SPDX-License-Identifier: MIT
import VoxeliaSpatial

extension MedicalImageFrameGeometry {
  /// Move authored controls by a source-bound pointer displacement. Core owns
  /// translation arithmetic; Medical admits the complete result without clamping.
  /// No metric evidence or scalar sampling is required for graphical intent.
  public func translated(_ points: [MedicalImageFrameLocation],
    from start: MedicalImageFrameLocation, to end: MedicalImageFrameLocation,
    maximumPointCount: Int) throws -> [MedicalImageFrameLocation] {
    try Task.checkCancellation()
    guard maximumPointCount > 0 else { throw SpatialPathRefusal.invalidLimit }
    guard !points.isEmpty else { throw SpatialPathRefusal.insufficientPoints }
    guard points.count <= maximumPointCount else { throw SpatialPathRefusal.pointLimitExceeded }
    let origin = try translationPoint(start)
    let displacement = try origin.displacement(to: translationPoint(end))
    let result = try points.enumerated().map { index, point in
      if index.isMultiple(of: 128) { try Task.checkCancellation() }
      let moved = try translationPoint(point).adding(displacement)
      return try location(at: .init(x: moved.x, y: moved.y))
    }
    try Task.checkCancellation()
    return result
  }

  private func translationPoint(_ point: MedicalImageFrameLocation) throws -> FinitePoint3D {
    guard point.sourceFrameIdentity == sourceFrameIdentity, point.geometryIdentity == contentIdentity else {
      throw MedicalImageFrameRefusal.sourceMismatch
    }
    _ = try location(at: point.pixel)
    return try .init(x: point.pixel.x, y: point.pixel.y, z: 0)
  }
}
