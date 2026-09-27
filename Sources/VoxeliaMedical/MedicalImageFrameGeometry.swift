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

/// Already-interpreted spacing provenance. Source-declared spacing alone does
/// not establish magnification correction or measurement suitability.
public enum MedicalImageSpacingCalibration: String, Hashable, Sendable {
  case sourceDeclared
  case geometricCorrection
  case referenceObjectCalibration
}

public struct MedicalImagePixelSpacing: Hashable, Sendable {
  public let rowMillimetres: Double
  public let columnMillimetres: Double
  public let calibration: MedicalImageSpacingCalibration

  /// Zero is retained for a singleton dimension; the frame binding validates
  /// which dimension is singleton. It grants no width for that dimension.
  public init(rowMillimetres: Double, columnMillimetres: Double,
    calibration: MedicalImageSpacingCalibration) throws {
    guard rowMillimetres.isFinite, columnMillimetres.isFinite,
      rowMillimetres >= 0, columnMillimetres >= 0
    else { throw MedicalImageFrameRefusal.invalidPixelSpacing }
    self.rowMillimetres = rowMillimetres == 0 ? 0 : rowMillimetres
    self.columnMillimetres = columnMillimetres == 0 ? 0 : columnMillimetres
    self.calibration = calibration
  }
}

/// First pixel centre in patient millimetres and increasing column/row axes.
/// This locates a plane; pixel spacing and cross-image registration are separate.
public struct MedicalPatientImagePlane: Hashable, Sendable {
  public let frame: CartesianFrame3D
  public let convention: MedicalCoordinateConvention

  public init(frame: CartesianFrame3D, convention: MedicalCoordinateConvention) {
    self.frame = frame
    self.convention = convention
  }
}

public struct MedicalImageFrameLocation: Hashable, Sendable {
  public let pixel: FinitePoint2D
  public let sourceFrameIdentity: VoxeliaDigest
  public let geometryIdentity: VoxeliaDigest
}

/// Patient position without invented registration. Comparing positions from
/// different frames requires additional matching coordinate-space evidence.
public struct MedicalImagePatientPosition: Hashable, Sendable {
  public let position: FinitePoint3D
  public let sourceFrameIdentity: VoxeliaDigest
  public let coordinateSpaceIdentity: VoxeliaOpaqueIdentity?
  public let convention: MedicalCoordinateConvention
}

public struct MedicalImagePlaneMeasurement: Hashable, Sendable {
  public let measurement: MedicalMeasurement
  public let calibration: MedicalImageSpacingCalibration
  public let sourceFrameIdentity: VoxeliaDigest
}

public struct MedicalImageFrameEdgeLabels: Hashable, Sendable {
  public let right: MedicalDirectionLabel
  public let bottom: MedicalDirectionLabel
}

/// Bound geometric evidence, retaining no samples. Display aspect never enters
/// this metric or anatomical contract. Missing spacing, orientation and space
/// identity remain distinct; a successful display does not fill any of them in.
public struct MedicalImageFrameGeometry: Sendable {
  public let sourceFrameIdentity: VoxeliaDigest
  public let pixelSpacing: MedicalImagePixelSpacing?
  public let patientPlane: MedicalPatientImagePlane?
  public let coordinateSpaceIdentity: VoxeliaOpaqueIdentity?
  public let contentIdentity: VoxeliaDigest
  private let projection: ScalarPlaneProjection

  public var columns: Int { projection.grid.columns }
  public var rows: Int { projection.grid.rows }

  init(frameIdentity: VoxeliaDigest, grid: ScalarSamplingGrid,
    pixelSpacing: MedicalImagePixelSpacing?, patientPlane: MedicalPatientImagePlane?,
    coordinateSpaceIdentity: VoxeliaOpaqueIdentity?) throws {
    if let pixelSpacing {
      guard (pixelSpacing.rowMillimetres != 0 || grid.rows == 1),
        (pixelSpacing.columnMillimetres != 0 || grid.columns == 1)
      else { throw MedicalImageFrameRefusal.invalidPixelSpacing }
    }
    sourceFrameIdentity = frameIdentity
    self.pixelSpacing = pixelSpacing
    self.patientPlane = patientPlane
    self.coordinateSpaceIdentity = coordinateSpaceIdentity
    projection = try ScalarPlaneProjection(grid: grid)
    var encoder = CanonicalDigestEncoder(
      domain: try VoxeliaDigestDomain("voxelia.medical.image-frame-geometry.v1"))
    encoder.append(frameIdentity)
    encoder.append(grid.contentIdentity)
    if let pixelSpacing {
      encoder.append("metric")
      try encoder.append(pixelSpacing.rowMillimetres)
      try encoder.append(pixelSpacing.columnMillimetres)
      encoder.append(pixelSpacing.calibration.rawValue)
    } else { encoder.append("no-metric") }
    if let patientPlane {
      encoder.append("patient-plane")
      let frame = patientPlane.frame
      for value in [frame.origin.x, frame.origin.y, frame.origin.z,
        frame.xAxis.x, frame.xAxis.y, frame.xAxis.z,
        frame.yAxis.x, frame.yAxis.y, frame.yAxis.z,
        frame.zAxis.x, frame.zAxis.y, frame.zAxis.z] { try encoder.append(value) }
      encoder.append(patientPlane.convention.identifier.rawValue)
      encoder.append(patientPlane.convention.positiveX.rawValue)
      encoder.append(patientPlane.convention.positiveY.rawValue)
      encoder.append(patientPlane.convention.positiveZ.rawValue)
    } else { encoder.append("no-patient-plane") }
    if let coordinateSpaceIdentity {
      encoder.append("coordinate-space")
      encoder.append(coordinateSpaceIdentity.digest)
    } else { encoder.append("no-coordinate-space") }
    contentIdentity = encoder.finalize()
  }

  public func location(at pixel: FinitePoint2D) throws -> MedicalImageFrameLocation {
    guard projection.contains(pixel) else { throw MedicalImageFrameRefusal.outsideImage }
    return MedicalImageFrameLocation(pixel: pixel, sourceFrameIdentity: sourceFrameIdentity,
      geometryIdentity: contentIdentity)
  }

  public func location(at viewportPixel: FinitePoint2D,
    in viewport: MedicalImageFrameViewport) throws -> MedicalImageFrameLocation {
    try validate(viewport)
    guard try ScalarPlaneProjection(grid: viewport.geometry.grid).contains(viewportPixel) else {
      throw MedicalImageFrameRefusal.outsideImage
    }
    return try location(at: viewport.geometry.referencePosition(at: viewportPixel))
  }

  public func project(_ location: MedicalImageFrameLocation,
    into viewport: MedicalImageFrameViewport) throws -> FinitePoint2D {
    try validate(location)
    try validate(viewport)
    return try viewport.geometry.viewportPosition(for: location.pixel)
  }

  public func patientPosition(at location: MedicalImageFrameLocation) throws -> MedicalImagePatientPosition {
    try validate(location)
    guard let patientPlane else { throw MedicalImageFrameRefusal.patientGeometryUnavailable }
    let metric = try metricPoint(location.pixel)
    let position = try patientPlane.frame.origin
      .adding(patientPlane.frame.xAxis.vector.scaled(by: metric.x))
      .adding(patientPlane.frame.yAxis.vector.scaled(by: metric.y))
    return MedicalImagePatientPosition(position: position, sourceFrameIdentity: sourceFrameIdentity,
      coordinateSpaceIdentity: coordinateSpaceIdentity, convention: patientPlane.convention)
  }

  public func distance(from start: MedicalImageFrameLocation, to end: MedicalImageFrameLocation,
    coordinateStandardUncertaintyMM: Double = 0) throws -> MedicalImagePlaneMeasurement {
    try validate(start)
    try validate(end)
    guard let pixelSpacing else { throw MedicalImageFrameRefusal.metricGeometryUnavailable }
    let result = try MedicalMeasurementAlgorithms.distance(from: metricPoint(start.pixel), to: metricPoint(end.pixel),
      coordinateStandardUncertainty: coordinateStandardUncertaintyMM)
    return MedicalImagePlaneMeasurement(measurement: result, calibration: pixelSpacing.calibration,
      sourceFrameIdentity: sourceFrameIdentity)
  }

  /// Labels follow the actual output axes, including flips and quarter turns.
  /// No label is available without interpreted patient directions.
  public func edgeLabels(in viewport: MedicalImageFrameViewport) throws -> MedicalImageFrameEdgeLabels? {
    try validate(viewport)
    guard let patientPlane else { return nil }
    func label(_ axis: UnitVector3D) throws -> MedicalDirectionLabel {
      let source = viewport.geometry.referenceGrid.frame
      let column = try axis.vector.dot(source.xAxis.vector)
      let row = try axis.vector.dot(source.yAxis.vector)
      let x = try patientPlane.frame.xAxis.vector.scaled(by: column)
      let y = try patientPlane.frame.yAxis.vector.scaled(by: row)
      let direction = try FiniteVector3D(x: x.x + y.x, y: x.y + y.y, z: x.z + y.z).normalized()
      return MedicalOrientationAlgorithms.label(for: direction, convention: patientPlane.convention)
    }
    return try MedicalImageFrameEdgeLabels(right: label(viewport.geometry.grid.frame.xAxis),
      bottom: label(viewport.geometry.grid.frame.yAxis))
  }

  private func metricPoint(_ pixel: FinitePoint2D) throws -> FinitePoint3D {
    guard let pixelSpacing else { throw MedicalImageFrameRefusal.metricGeometryUnavailable }
    guard (pixelSpacing.columnMillimetres != 0 || pixel.x == 0),
      (pixelSpacing.rowMillimetres != 0 || pixel.y == 0)
    else { throw MedicalImageFrameRefusal.singletonExtentUnknown }
    return try FinitePoint3D(x: pixel.x * pixelSpacing.columnMillimetres,
      y: pixel.y * pixelSpacing.rowMillimetres, z: 0)
  }

  private func validate(_ viewport: MedicalImageFrameViewport) throws {
    guard viewport.sourceFrameIdentity == sourceFrameIdentity else {
      throw MedicalImageFrameRefusal.sourceMismatch
    }
  }

  private func validate(_ location: MedicalImageFrameLocation) throws {
    guard location.sourceFrameIdentity == sourceFrameIdentity, location.geometryIdentity == contentIdentity else {
      throw MedicalImageFrameRefusal.sourceMismatch
    }
    guard projection.contains(location.pixel) else { throw MedicalImageFrameRefusal.outsideImage }
  }
}

extension MedicalImageFrameGeometry {
  /// Angles use calibrated row/column spacing, never display pixel aspect.
  /// Patient-plane orientation is not needed for a within-frame angle.
  public func angle(from start: MedicalImageFrameLocation, at vertex: MedicalImageFrameLocation,
    to end: MedicalImageFrameLocation, standardUncertaintyDegrees: Double) throws -> MedicalImagePlaneMeasurement {
    try validate(start)
    try validate(vertex)
    try validate(end)
    guard let pixelSpacing else { throw MedicalImageFrameRefusal.metricGeometryUnavailable }
    let result = try MedicalMeasurementAlgorithms.angle(from: metricPoint(start.pixel),
      at: metricPoint(vertex.pixel), to: metricPoint(end.pixel), standardUncertaintyDegrees: standardUncertaintyDegrees)
    return MedicalImagePlaneMeasurement(measurement: result, calibration: pixelSpacing.calibration,
      sourceFrameIdentity: sourceFrameIdentity)
  }
}

extension MedicalImageFrameGeometry {
  /// Open calibrated path length. The caller provides total length uncertainty;
  /// no independence or correlation model is inferred for shared vertices.
  public func polylineLength(through points: [MedicalImageFrameLocation], maximumPointCount: Int,
    standardUncertaintyMM: Double) throws -> MedicalImagePlaneMeasurement {
    try Task.checkCancellation()
    guard maximumPointCount >= 2 else { throw SpatialPathRefusal.invalidLimit }
    guard points.count >= 2 else { throw SpatialPathRefusal.insufficientPoints }
    guard points.count <= maximumPointCount else { throw SpatialPathRefusal.pointLimitExceeded }
    guard let pixelSpacing else { throw MedicalImageFrameRefusal.metricGeometryUnavailable }
    let metric = try points.enumerated().map { index, point in
      if index.isMultiple(of: 128) { try Task.checkCancellation() }
      try validate(point)
      return try metricPoint(point.pixel)
    }
    let path = try Polyline3D(points: metric, maximumPointCount: maximumPointCount)
    let result = try MedicalMeasurement(value: path.length,
      standardUncertainty: standardUncertaintyMM, unit: .millimeter)
    return MedicalImagePlaneMeasurement(measurement: result, calibration: pixelSpacing.calibration,
      sourceFrameIdentity: sourceFrameIdentity)
  }

  /// The acute, endpoint-order-independent angle between two endplate lines.
  /// Core evaluates the vector angle; Medical selects its unoriented clinical
  /// interpretation and applies the caller's explicit angular uncertainty.
  public func cobbAngle(firstStart: MedicalImageFrameLocation, firstEnd: MedicalImageFrameLocation,
    secondStart: MedicalImageFrameLocation, secondEnd: MedicalImageFrameLocation,
    standardUncertaintyDegrees: Double) throws -> MedicalImagePlaneMeasurement {
    try Task.checkCancellation()
    for point in [firstStart, firstEnd, secondStart, secondEnd] { try validate(point) }
    guard let pixelSpacing else { throw MedicalImageFrameRefusal.metricGeometryUnavailable }
    let first = try metricPoint(firstStart.pixel).displacement(to: metricPoint(firstEnd.pixel))
    let second = try metricPoint(secondStart.pixel).displacement(to: metricPoint(secondEnd.pixel))
    let degrees = try first.angleRadians(to: second) * (180 / Double.pi)
    let result = try MedicalMeasurement(value: min(degrees, 180 - degrees),
      standardUncertainty: standardUncertaintyDegrees, unit: .degree)
    return MedicalImagePlaneMeasurement(measurement: result, calibration: pixelSpacing.calibration,
      sourceFrameIdentity: sourceFrameIdentity)
  }
}


extension MedicalImageFrameGeometry {
  /// Primary is acute and endpoint-order independent; reflex is 360 minus that
  /// primary value. Both carry the caller's explicit angular uncertainty.
  public func dynamicAngle(firstStart: MedicalImageFrameLocation, firstEnd: MedicalImageFrameLocation,
    secondStart: MedicalImageFrameLocation, secondEnd: MedicalImageFrameLocation,
    standardUncertaintyDegrees: Double) throws -> MedicalImageFrameDynamicAngle {
    let primary = try cobbAngle(firstStart: firstStart, firstEnd: firstEnd,
      secondStart: secondStart, secondEnd: secondEnd, standardUncertaintyDegrees: standardUncertaintyDegrees)
    let reflex = try MedicalMeasurement(value: 360 - primary.measurement.value,
      standardUncertainty: standardUncertaintyDegrees, unit: .degree)
    return MedicalImageFrameDynamicAngle(primary: primary,
      reflex: .init(measurement: reflex, calibration: primary.calibration, sourceFrameIdentity: sourceFrameIdentity))
  }

  /// Four ordered corners of a simple quadrilateral. Core validates the outline
  /// and interpolates edge midpoints. Spacing is not required for a guide.
  public func axisGuide(corners: [MedicalImageFrameLocation]) throws -> MedicalImageFrameAxisGuide {
    try Task.checkCancellation()
    guard corners.count == 4 else { throw SpatialClippingError.invalidPolygon }
    for point in corners { try validate(point) }
    _ = try SimplePolygon2D(vertices: corners.map(\.pixel), maximumVertexCount: 4, boundaryTolerance: 0)
    func midpoint(_ first: Int, _ second: Int) throws -> MedicalImageFrameLocation {
      let points = try [corners[first], corners[second]].map {
        try FinitePoint3D(x: $0.pixel.x, y: $0.pixel.y, z: 0)
      }
      let stations = try Polyline3D(points: points, maximumPointCount: 2)
        .stations(count: 3, maximumStationCount: 3)
      return try location(at: .init(x: stations[1].point.x, y: stations[1].point.y))
    }
    return try MedicalImageFrameAxisGuide(firstStart: midpoint(0, 1), firstEnd: midpoint(2, 3),
      secondStart: midpoint(0, 3), secondEnd: midpoint(1, 2))
  }

  /// Four independent controls: baseline A start/end and arm B/C endpoints.
  /// Project in physical space using Core's plane-coordinate mapping, never in
  /// display pixels. Feet are derived on the infinite baseline, without clamping.
  /// Each returned length uses the caller's explicit total standard uncertainty.
  public func perpendicularLines(mainStart: MedicalImageFrameLocation, mainEnd: MedicalImageFrameLocation,
    firstArmEnd: MedicalImageFrameLocation, secondArmEnd: MedicalImageFrameLocation,
    standardUncertaintyMM: Double) throws -> MedicalImageFramePerpendicularLines {
    try Task.checkCancellation()
    for point in [mainStart, mainEnd, firstArmEnd, secondArmEnd] { try validate(point) }
    guard let spacing = pixelSpacing else { throw MedicalImageFrameRefusal.metricGeometryUnavailable }
    guard spacing.rowMillimetres > 0, spacing.columnMillimetres > 0 else {
      throw MedicalImageFrameRefusal.singletonExtentUnknown
    }
    let start = try metricPoint(mainStart.pixel), end = try metricPoint(mainEnd.pixel)
    let first = try metricPoint(firstArmEnd.pixel), second = try metricPoint(secondArmEnd.pixel)
    let direction = try start.displacement(to: end).normalized()
    let normal = try UnitVector3D(x: 0, y: 0, z: 1)
    let frame = try CartesianFrame3D(origin: start, xAxis: direction,
      yAxis: normal.vector.cross(direction.vector).normalized(), zAxis: normal)
    let baseline = try ScalarPlaneProjection(grid: .init(frame: frame,
      columns: 1, rows: 1, columnSpacing: 1, rowSpacing: 1))
    func foot(_ point: FinitePoint3D) throws -> FinitePoint3D {
      let coordinate = try baseline.planePosition(of: point).pixel.x
      return try baseline.worldPosition(at: .init(x: coordinate, y: 0))
    }
    func length(_ first: FinitePoint3D, _ second: FinitePoint3D) throws -> MedicalImagePlaneMeasurement {
      let value = try first.displacement(to: second).magnitude()
      return try .init(measurement: .init(value: value, standardUncertainty: standardUncertaintyMM, unit: .millimeter),
        calibration: spacing.calibration, sourceFrameIdentity: sourceFrameIdentity)
    }
    func pixel(_ point: FinitePoint3D) throws -> FinitePoint2D {
      try .init(x: point.x / spacing.columnMillimetres, y: point.y / spacing.rowMillimetres)
    }
    let firstFoot = try foot(first), secondFoot = try foot(second)
    return try MedicalImageFramePerpendicularLines(sourceFrameIdentity: sourceFrameIdentity,
      geometryIdentity: contentIdentity, firstFoot: pixel(firstFoot), secondFoot: pixel(secondFoot),
      mainLine: length(start, end), firstArm: length(firstFoot, first), secondArm: length(secondFoot, second),
      betweenFeet: length(firstFoot, secondFoot))
  }
}
