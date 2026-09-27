// SPDX-License-Identifier: MIT
import Testing
import VoxeliaCore
import VoxeliaImaging
import VoxeliaSpatial
@testable import VoxeliaMedical

@Suite("Source-bound specialty frame constructions")
struct MedicalImageFrameSpecialtyTests {
  @Test("dynamic angle shares acute authority and retains explicit reflex uncertainty")
  func dynamic() throws {
    let geometry = try geometry()
    let points = try points([(0, 0), (1, 0), (0, 0), (1, 1)], geometry)
    let result = try geometry.dynamicAngle(firstStart: points[0], firstEnd: points[1],
      secondStart: points[2], secondEnd: points[3], standardUncertaintyDegrees: 0.3)
    #expect(abs(result.primary.measurement.value - 63.43494882292201) < 1e-10)
    #expect(result.primary.measurement.value + result.reflex.measurement.value == 360)
    #expect(result.reflex.measurement.standardUncertainty == 0.3 && result.reflex.measurement.unit == .degree)
    #expect(result.reflex.sourceFrameIdentity == geometry.sourceFrameIdentity)
    #expect(throws: MedicalContractError.negativeUncertainty) {
      try geometry.dynamicAngle(firstStart: points[0], firstEnd: points[1],
        secondStart: points[2], secondEnd: points[3], standardUncertaintyDegrees: -1)
    }
  }

  @Test("axis guide uses edge midpoints without inventing metric evidence")
  func axis() throws {
    let geometry = try geometry(calibrated: false)
    let corners = try points([(0, 0), (2, 0), (2, 2), (0, 2)], geometry)
    let guide = try geometry.axisGuide(corners: corners)
    #expect(guide.firstStart.pixel == (try .init(x: 1, y: 0)))
    #expect(guide.firstEnd.pixel == (try .init(x: 1, y: 2)))
    #expect(guide.secondStart.pixel == (try .init(x: 0, y: 1)))
    #expect(guide.secondEnd.pixel == (try .init(x: 2, y: 1)))
    #expect(guide.firstStart.geometryIdentity == geometry.contentIdentity)
    #expect(throws: SpatialClippingError.invalidPolygon) {
      try geometry.axisGuide(corners: [corners[0], corners[2], corners[1], corners[3]])
    }
    #expect(throws: SpatialClippingError.invalidPolygon) { try geometry.axisGuide(corners: Array(corners.prefix(3))) }
  }

  @Test("TA-GT projects perpendicular arms in physical space and reports all four distances")
  func perpendicular() throws {
    let geometry = try geometry()
    let controls = try points([(0, 0), (2, 1), (0, 2), (2, 0)], geometry)
    let result = try evaluate(controls, geometry)
    #expect(abs(result.firstFoot.x - 2) < 1e-10 && abs(result.firstFoot.y - 1) < 1e-10)
    #expect(abs(result.secondFoot.x - 1) < 1e-10 && abs(result.secondFoot.y - 0.5) < 1e-10)
    #expect(abs(result.mainLine.measurement.value - Double(8).squareRoot()) < 1e-10)
    #expect(abs(result.firstArm.measurement.value - Double(8).squareRoot()) < 1e-10)
    #expect(abs(result.secondArm.measurement.value - Double(2).squareRoot()) < 1e-10)
    #expect(abs(result.betweenFeet.measurement.value - Double(2).squareRoot()) < 1e-10)
    #expect(result.mainLine.measurement.standardUncertainty == 0.2)
    #expect(result.geometryIdentity == geometry.contentIdentity)
    let reversed = try evaluate([controls[1], controls[0], controls[2], controls[3]], geometry)
    #expect(abs(reversed.firstArm.measurement.value - result.firstArm.measurement.value) < 1e-10)
    let external = try evaluate(points([(1, 0), (2, 1), (3, 3), (1, 1)], geometry), geometry)
    #expect(external.firstFoot.x > 3.5)
    #expect(throws: MedicalImageFrameRefusal.outsideImage) { try geometry.location(at: external.firstFoot) }
  }

  @Test("foreign controls, zero baseline and absent calibration refuse")
  func refusals() throws {
    let geometry = try geometry(), other = try self.geometry(identity: 2)
    let controls = try points([(0, 0), (1, 0), (1, 1), (0, 1)], geometry)
    #expect(throws: MedicalImageFrameRefusal.sourceMismatch) {
      try geometry.axisGuide(corners: [other.location(at: .zero)] + Array(controls.dropFirst()))
    }
    #expect(throws: MedicalImageFrameRefusal.sourceMismatch) {
      try evaluate([controls[0], controls[1], other.location(at: .zero), controls[3]], geometry)
    }
    #expect(throws: SpatialContractError.zeroLengthVector) {
      try evaluate([controls[0], controls[0], controls[2], controls[3]], geometry)
    }
    let unknown = try self.geometry(calibrated: false)
    #expect(throws: MedicalImageFrameRefusal.metricGeometryUnavailable) {
      try evaluate(points([(0, 0), (1, 0), (1, 1), (0, 1)], unknown), unknown)
    }
  }

  @MainActor @Test("cancelled constructions refuse", arguments: [0, 1, 2])
  func cancellation(kind: Int) async throws {
    let geometry = try geometry()
    let controls = try points([(0, 0), (1, 0), (1, 1), (0, 1)], geometry)
    let task = Task {
      if kind == 0 { _ = try geometry.axisGuide(corners: controls) }
      else if kind == 1 { _ = try evaluate(controls, geometry) }
      else {
        _ = try geometry.dynamicAngle(firstStart: controls[0], firstEnd: controls[1],
          secondStart: controls[2], secondEnd: controls[3], standardUncertaintyDegrees: 0)
      }
    }
    task.cancel()
    await #expect(throws: CancellationError.self) { try await task.value }
  }

  private func evaluate(_ controls: [MedicalImageFrameLocation], _ geometry: MedicalImageFrameGeometry) throws
    -> MedicalImageFramePerpendicularLines {
    try geometry.perpendicularLines(mainStart: controls[0], mainEnd: controls[1],
      firstArmEnd: controls[2], secondArmEnd: controls[3], standardUncertaintyMM: 0.2)
  }

  private func points(_ coordinates: [(Double, Double)], _ geometry: MedicalImageFrameGeometry) throws
    -> [MedicalImageFrameLocation] {
    try coordinates.map { try geometry.location(at: .init(x: $0.0, y: $0.1)) }
  }

  private func geometry(identity: UInt8 = 1, calibrated: Bool = true) throws -> MedicalImageFrameGeometry {
    let identity = VoxeliaOpaqueIdentity(domain: try .init("voxelia.test.frame-specialty.v1"), canonicalPayload: [identity])
    let frame = try CartesianFrame3D(origin: .init(x: 0, y: 0, z: 0),
      xAxis: .init(x: 1, y: 0, z: 0), yAxis: .init(x: 0, y: 1, z: 0), zAxis: .init(x: 0, y: 0, z: 1))
    return try MedicalImageFrameGeometry(frameIdentity: identity.digest,
      grid: .init(frame: frame, columns: 4, rows: 4, columnSpacing: 1, rowSpacing: 1),
      pixelSpacing: calibrated ? .init(rowMillimetres: 2, columnMillimetres: 1, calibration: .sourceDeclared) : nil,
      patientPlane: nil, coordinateSpaceIdentity: nil)
  }
}
