// SPDX-License-Identifier: MIT
import Testing
import VoxeliaCore
import VoxeliaImaging
import VoxeliaSpatial
@testable import VoxeliaMedical

@Suite("Source-bound distance with total uncertainty")
struct MedicalImageFrameDistanceUncertaintyTests {
  @Test("anisotropic length preserves total uncertainty and calibration",
    arguments: [MedicalImageSpacingCalibration.sourceDeclared, .geometricCorrection, .referenceObjectCalibration])
  func calibratedDistance(calibration: MedicalImageSpacingCalibration) throws {
    let geometry = try geometry(calibration: calibration)
    let origin = try geometry.location(at: .zero)
    let end = try geometry.location(at: .init(x: 1, y: 1))
    for pair in [(origin, end), (end, origin)] {
      let measured = try geometry.distance(from: pair.0, to: pair.1, standardUncertaintyMM: 0.7)
      #expect(measured.measurement.value == 5 && measured.measurement.unit == .millimeter)
      #expect(measured.measurement.standardUncertainty == 0.7)
      #expect(measured.calibration == calibration && measured.sourceFrameIdentity == geometry.sourceFrameIdentity)
    }
    let coordinate = try geometry.distance(from: origin, to: end, coordinateStandardUncertaintyMM: 1)
    let total = try geometry.distance(from: origin, to: end, standardUncertaintyMM: 1)
    #expect(coordinate.measurement.standardUncertainty == Double(2).squareRoot())
    #expect(total.measurement.standardUncertainty == 1)
    #expect(try geometry.distance(from: origin, to: end).measurement.standardUncertainty == 0)
  }

  @Test("coincident endpoints keep supplied finite uncertainty without propagation or clamping")
  func coincidentEndpoints() throws {
    let geometry = try geometry()
    let point = try geometry.location(at: .init(x: 0.25, y: 0.5))
    for uncertainty in [0, 0.375, Double.leastNonzeroMagnitude, Double.greatestFiniteMagnitude] {
      let measured = try geometry.distance(from: point, to: point, standardUncertaintyMM: uncertainty)
      #expect(measured.measurement.value == 0)
      #expect(measured.measurement.standardUncertainty == uncertainty)
      #expect(measured.sourceFrameIdentity == geometry.sourceFrameIdentity)
    }
  }

  @Test("invalid uncertainty, foreign source/geometry and absent calibration refuse")
  func refusals() throws {
    let geometry = try geometry()
    let point = try geometry.location(at: .zero)
    #expect(throws: MedicalContractError.negativeUncertainty) {
      try geometry.distance(from: point, to: point, standardUncertaintyMM: -0.1)
    }
    for uncertainty in [Double.nan, Double.infinity, -Double.infinity] {
      #expect(throws: MedicalContractError.nonFiniteMeasurement) {
        try geometry.distance(from: point, to: point, standardUncertaintyMM: uncertainty)
      }
    }
    for foreign in [try self.geometry(identity: 2), try self.geometry(rowSpacing: 6)] {
      #expect(throws: MedicalImageFrameRefusal.sourceMismatch) {
        try geometry.distance(from: point, to: foreign.location(at: .zero), standardUncertaintyMM: 0.3)
      }
    }
    let uncalibrated = try self.geometry(calibrated: false)
    let unknown = try uncalibrated.location(at: .zero)
    #expect(throws: MedicalImageFrameRefusal.metricGeometryUnavailable) {
      try uncalibrated.distance(from: unknown, to: unknown, standardUncertaintyMM: 0.3)
    }
  }

  @MainActor @Test("cancelled total-uncertainty work cannot publish a result")
  func cancellation() async throws {
    let geometry = try geometry(), point = try geometry.location(at: .zero)
    let task = Task {
      try geometry.distance(from: point, to: point, standardUncertaintyMM: 0.4)
    }
    task.cancel()
    await #expect(throws: CancellationError.self) { try await task.value }
  }

  private func geometry(identity: UInt8 = 1, calibrated: Bool = true, rowSpacing: Double = 3,
    calibration: MedicalImageSpacingCalibration = .sourceDeclared) throws -> MedicalImageFrameGeometry {
    let identity = VoxeliaOpaqueIdentity(domain: try .init("voxelia.test.total-distance.v1"), canonicalPayload: [identity])
    let frame = try CartesianFrame3D(origin: .init(x: 0, y: 0, z: 0),
      xAxis: .init(x: 1, y: 0, z: 0), yAxis: .init(x: 0, y: 1, z: 0), zAxis: .init(x: 0, y: 0, z: 1))
    return try .init(frameIdentity: identity.digest,
      grid: .init(frame: frame, columns: 4, rows: 4, columnSpacing: 1, rowSpacing: 1),
      pixelSpacing: calibrated ? .init(rowMillimetres: rowSpacing, columnMillimetres: 4,
        calibration: calibration) : nil, patientPlane: nil, coordinateSpaceIdentity: nil)
  }
}
