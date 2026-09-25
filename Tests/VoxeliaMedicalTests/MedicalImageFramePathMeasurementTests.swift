// SPDX-License-Identifier: MIT
import Testing
import VoxeliaCore
import VoxeliaImaging
import VoxeliaSpatial
@testable import VoxeliaMedical

@Suite("Source-bound open paths and endplate angles")
struct MedicalImageFramePathMeasurementTests {
  @Test("open path length uses anisotropic spacing and retains uncertainty and calibration")
  func pathLength() throws {
    let geometry = try geometry()
    let points = try [(0.0, 0.0), (1.0, 0.0), (1.0, 1.0)].map {
      try geometry.location(at: .init(x: $0.0, y: $0.1))
    }
    let measured = try geometry.polylineLength(through: points, maximumPointCount: 3, standardUncertaintyMM: 0.4)
    #expect(measured.measurement.value == 3 && measured.measurement.unit == .millimeter)
    #expect(measured.measurement.standardUncertainty == 0.4 && measured.calibration == .sourceDeclared)
    #expect(measured.sourceFrameIdentity == geometry.sourceFrameIdentity)
    #expect(throws: SpatialPathRefusal.pointLimitExceeded) {
      try geometry.polylineLength(through: points, maximumPointCount: 2, standardUncertaintyMM: 0)
    }
    #expect(throws: SpatialPathRefusal.degenerateSegment) {
      try geometry.polylineLength(through: [points[0], points[0]], maximumPointCount: 2, standardUncertaintyMM: 0)
    }
  }

  @Test("Cobb result is acute and invariant under line order and endpoint reversal")
  func cobb() throws {
    let geometry = try geometry()
    let origin = try geometry.location(at: .zero)
    let horizontal = try geometry.location(at: .init(x: 1, y: 0))
    let diagonal = try geometry.location(at: .init(x: 1, y: 1))
    for endpoints in [[origin, diagonal, origin, horizontal], [diagonal, origin, horizontal, origin],
      [origin, horizontal, origin, diagonal]] {
      let measured = try geometry.cobbAngle(firstStart: endpoints[0], firstEnd: endpoints[1],
        secondStart: endpoints[2], secondEnd: endpoints[3], standardUncertaintyDegrees: 0.5)
      #expect(abs(measured.measurement.value - 63.43494882292201) < 1e-10)
      #expect(measured.measurement.unit == .degree && measured.measurement.standardUncertainty == 0.5)
    }
    let vertical = try geometry.location(at: .init(x: 0, y: 1))
    #expect(try geometry.cobbAngle(firstStart: origin, firstEnd: horizontal,
      secondStart: origin, secondEnd: vertical, standardUncertaintyDegrees: 0).measurement.value == 90)
    #expect(try geometry.cobbAngle(firstStart: origin, firstEnd: horizontal,
      secondStart: horizontal, secondEnd: origin, standardUncertaintyDegrees: 0).measurement.value == 0)
    #expect(throws: (any Error).self) {
      try geometry.cobbAngle(firstStart: origin, firstEnd: origin,
        secondStart: origin, secondEnd: horizontal, standardUncertaintyDegrees: 0)
    }
  }

  @Test("foreign points, absent calibration and invalid uncertainty cannot yield measurements")
  func refusals() throws {
    let geometry = try geometry(), other = try self.geometry(identity: 2)
    let start = try geometry.location(at: .zero), end = try geometry.location(at: .init(x: 1, y: 1))
    #expect(throws: MedicalImageFrameRefusal.sourceMismatch) {
      try geometry.polylineLength(through: [start, other.location(at: .init(x: 1, y: 1))],
        maximumPointCount: 2, standardUncertaintyMM: 0)
    }
    #expect(throws: MedicalContractError.negativeUncertainty) {
      try geometry.polylineLength(through: [start, end], maximumPointCount: 2, standardUncertaintyMM: -1)
    }
    let unknown = try self.geometry(calibrated: false)
    let point = try unknown.location(at: .zero)
    #expect(throws: MedicalImageFrameRefusal.metricGeometryUnavailable) {
      try unknown.polylineLength(through: [point, point], maximumPointCount: 2, standardUncertaintyMM: 0)
    }
    #expect(throws: MedicalImageFrameRefusal.metricGeometryUnavailable) {
      try unknown.cobbAngle(firstStart: point, firstEnd: point,
        secondStart: point, secondEnd: point, standardUncertaintyDegrees: 0)
    }
  }

  @MainActor @Test("cancelled work cannot produce a measurement", arguments: [false, true])
  func cancellation(cobb: Bool) async throws {
    let geometry = try geometry()
    let points = try [geometry.location(at: .zero), geometry.location(at: .init(x: 1, y: 1))]
    let work = Task {
      if cobb {
        return try geometry.cobbAngle(firstStart: points[0], firstEnd: points[1],
          secondStart: points[1], secondEnd: points[0], standardUncertaintyDegrees: 0)
      }
      return try geometry.polylineLength(through: points, maximumPointCount: 2, standardUncertaintyMM: 0)
    }
    work.cancel()
    await #expect(throws: CancellationError.self) { try await work.value }
  }

  private func geometry(identity: UInt8 = 1, calibrated: Bool = true) throws -> MedicalImageFrameGeometry {
    let identity = VoxeliaOpaqueIdentity(domain: try .init("voxelia.test.frame-path.v1"), canonicalPayload: [identity])
    let frame = try CartesianFrame3D(origin: .init(x: 0, y: 0, z: 0),
      xAxis: .init(x: 1, y: 0, z: 0), yAxis: .init(x: 0, y: 1, z: 0), zAxis: .init(x: 0, y: 0, z: 1))
    return try MedicalImageFrameGeometry(frameIdentity: identity.digest,
      grid: .init(frame: frame, columns: 4, rows: 4, columnSpacing: 1, rowSpacing: 1),
      pixelSpacing: calibrated ? .init(rowMillimetres: 2, columnMillimetres: 1, calibration: .sourceDeclared) : nil,
      patientPlane: nil, coordinateSpaceIdentity: nil)
  }
}
