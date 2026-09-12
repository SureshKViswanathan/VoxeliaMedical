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

/// An ordered path in millimetres admitted from original-source image locations.
/// Points in padding retain geometry; admission does not assert vessel or tissue
/// membership. Core owns lengths, resampling and frame transport. This value
/// retains geometry and opaque identities, never source samples or an extractor.
public struct MedicalCenterline: Hashable, Sendable {
  public let sourceFieldIdentity: VoxeliaDigest
  public let coordinateSpaceIdentity: VoxeliaOpaqueIdentity
  public let convention: MedicalCoordinateConvention
  public let path: Polyline3D
  public let contentIdentity: VoxeliaDigest

  public init(source: MedicalReformatSource, locations: [MedicalImageLocation],
    maximumPointCount: Int) throws {
    try Task.checkCancellation()
    guard maximumPointCount >= 2 else { throw SpatialPathRefusal.invalidLimit }
    guard locations.count <= maximumPointCount else { throw SpatialPathRefusal.pointLimitExceeded }
    let geometry = try MedicalImageGeometry(source: source)
    for (index, location) in locations.enumerated() {
      if index.isMultiple(of: 128) { try Task.checkCancellation() }
      try geometry.validateCenterlineLocation(location)
    }
    path = try Polyline3D(points: locations.map(\.position), maximumPointCount: maximumPointCount)
    sourceFieldIdentity = source.field.fieldIdentity
    coordinateSpaceIdentity = source.coordinateSpaceIdentity
    convention = source.convention
    var encoder = CanonicalDigestEncoder(domain: try .init("voxelia.medical.centerline.v1"))
    encoder.append(sourceFieldIdentity)
    encoder.append(coordinateSpaceIdentity.digest)
    encoder.append(convention.identifier.rawValue)
    encoder.append(convention.positiveX.rawValue)
    encoder.append(convention.positiveY.rawValue)
    encoder.append(convention.positiveZ.rawValue)
    encoder.append(UInt64(path.points.count))
    for (index, point) in path.points.enumerated() {
      if index.isMultiple(of: 128) { try Task.checkCancellation() }
      try encoder.append(point.x)
      try encoder.append(point.y)
      try encoder.append(point.z)
    }
    try Task.checkCancellation()
    contentIdentity = encoder.finalize()
  }

  /// Exactly the requested number of endpoint-inclusive physical arc stations.
  /// Core owns the count schedule and transport; the count ceiling never changes
  /// successful geometry or the source-bound Medical identity.
  public func frames(stationCount: Int, maximumStationCount: Int,
    initialNormal: UnitVector3D) throws -> MedicalCenterlineFrames {
    try MedicalCenterlineFrames(centerline: self, geometry: PolylineFrameField3D(path: path,
      stationCount: stationCount, maximumStationCount: maximumStationCount,
      initialNormal: initialNormal))
  }

  public func frames(maximumStationSpacingMM: Double, maximumStationCount: Int,
    initialNormal: UnitVector3D) throws -> MedicalCenterlineFrames {
    try MedicalCenterlineFrames(centerline: self, geometry: PolylineFrameField3D(path: path,
      maximumSpacing: maximumStationSpacingMM, maximumStationCount: maximumStationCount,
      initialNormal: initialNormal))
  }
}

/// A frame sequence bound to its ordered source centerline. Geometry is
/// independent of scalar calibration. Each cross-section plan captures the
/// explicitly supplied source value pipeline through MedicalReformatPlan.
public struct MedicalCenterlineFrames: Hashable, Sendable {
  public let centerlineIdentity: VoxeliaDigest
  public let sourceFieldIdentity: VoxeliaDigest
  public let coordinateSpaceIdentity: VoxeliaOpaqueIdentity
  public let convention: MedicalCoordinateConvention
  public let geometry: PolylineFrameField3D
  public let contentIdentity: VoxeliaDigest

  fileprivate init(centerline: MedicalCenterline, geometry: PolylineFrameField3D) throws {
    centerlineIdentity = centerline.contentIdentity
    sourceFieldIdentity = centerline.sourceFieldIdentity
    coordinateSpaceIdentity = centerline.coordinateSpaceIdentity
    convention = centerline.convention
    self.geometry = geometry
    var encoder = CanonicalDigestEncoder(domain: try .init("voxelia.medical.centerline-frames.v1"))
    encoder.append(centerlineIdentity)
    encoder.append(UInt64(geometry.stations.count))
    for (index, station) in geometry.stations.enumerated() {
      if index.isMultiple(of: 128) { try Task.checkCancellation() }
      let frame = station.frame
      for value in [station.distance, frame.origin.x, frame.origin.y, frame.origin.z,
        frame.xAxis.x, frame.xAxis.y, frame.xAxis.z, frame.yAxis.x, frame.yAxis.y,
        frame.yAxis.z, frame.zAxis.x, frame.zAxis.y, frame.zAxis.z] {
        try encoder.append(value)
      }
    }
    try Task.checkCancellation()
    contentIdentity = encoder.finalize()
  }

  func validate(source: MedicalReformatSource) throws {
    guard source.field.fieldIdentity == sourceFieldIdentity else { throw MedicalImageGeometryRefusal.sourceMismatch }
    guard source.coordinateSpaceIdentity == coordinateSpaceIdentity else { throw MedicalReformatRefusal.coordinateSpaceMismatch }
    guard source.convention == convention else { throw MedicalReformatRefusal.coordinateConventionMismatch }
  }
}
