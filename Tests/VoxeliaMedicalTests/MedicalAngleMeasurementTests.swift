// SPDX-License-Identifier: MIT

import Testing
import VoxeliaCore
import VoxeliaImaging
import VoxeliaSpatial
import VoxeliaStorage
@testable import VoxeliaMedical

@Suite("Source-bound medical angle measurements")
struct MedicalAngleMeasurementTests {
  @Test("physical angle and explicit degree uncertainty")
  func physicalAngle() throws {
    let zero = try FinitePoint3D(x: 0, y: 0, z: 0)
    let x = try FinitePoint3D(x: 2, y: 0, z: 0)
    let y = try FinitePoint3D(x: 0, y: 3, z: 0)
    let result = try MedicalMeasurementAlgorithms.angle(from: x, at: zero, to: y,
      standardUncertaintyDegrees: 0.25)
    #expect(result.value == 90 && result.unit == .degree && result.standardUncertainty == 0.25)
    #expect(throws: SpatialContractError.zeroLengthVector) {
      try MedicalMeasurementAlgorithms.angle(from: zero, at: zero, to: y, standardUncertaintyDegrees: 0)
    }
    #expect(throws: MedicalContractError.negativeUncertainty) {
      try MedicalMeasurementAlgorithms.angle(from: x, at: zero, to: y, standardUncertaintyDegrees: -1)
    }
    #expect(throws: MedicalContractError.nonFiniteMeasurement) {
      try MedicalMeasurementAlgorithms.angle(from: x, at: zero, to: y, standardUncertaintyDegrees: .nan)
    }
  }

  @Test("each vertex is source-bound and anisotropic geometry determines the angle")
  func volumeSourceBinding() throws {
    let original = try source(spacing: .init(x: 2, y: 1, z: 1))
    let geometry = try MedicalImageGeometry(source: original)
    let stack = try MedicalReferencePlaneStack(source: original, orientation: .axial, sampling: sampling())
    let plane = try stack.prescription(at: 0)
    let vertex = try geometry.centerPlaneLocation(at: .zero, in: plane)
    let start = try geometry.centerPlaneLocation(at: .init(x: 1, y: 0), in: plane)
    let end = try geometry.centerPlaneLocation(at: .init(x: 1, y: 1), in: plane)
    #expect(try abs(geometry.angle(from: start, at: vertex, to: end,
      standardUncertaintyDegrees: 0).value - 45) < 1e-12)
    let foreignSource = try source(sourceIdentifier: 8)
    let foreignGeometry = try MedicalImageGeometry(source: foreignSource)
    let foreignStack = try MedicalReferencePlaneStack(source: foreignSource, orientation: .axial, sampling: sampling())
    let foreign = try foreignGeometry.centerPlaneLocation(at: .zero, in: foreignStack.prescription(at: 0))
    for points in [(foreign, vertex, end), (start, foreign, end), (start, vertex, foreign)] {
      #expect(throws: MedicalImageGeometryRefusal.sourceMismatch) {
        try geometry.angle(from: points.0, at: points.1, to: points.2, standardUncertaintyDegrees: 0)
      }
    }
  }

  @Test("frame angles require metric spacing and preserve its calibration witness")
  func frameCalibration() throws {
    let grid = try ScalarSamplingGrid(frame: .init(origin: .init(x: 0, y: 0, z: 0),
      xAxis: .init(x: 1, y: 0, z: 0), yAxis: .init(x: 0, y: 1, z: 0), zAxis: .init(x: 0, y: 0, z: 1)),
      columns: 2, rows: 2, columnSpacing: 1, rowSpacing: 1)
    let geometry = try MedicalImageFrameGeometry(frameIdentity: identity(10).digest, grid: grid,
      pixelSpacing: .init(rowMillimetres: 1, columnMillimetres: 2, calibration: .geometricCorrection),
      patientPlane: nil, coordinateSpaceIdentity: nil)
    let vertex = try geometry.location(at: .zero)
    let start = try geometry.location(at: .init(x: 1, y: 0))
    let end = try geometry.location(at: .init(x: 1, y: 1))
    let result = try geometry.angle(from: start, at: vertex, to: end, standardUncertaintyDegrees: 0)
    #expect(abs(result.measurement.value - 26.56505117707799) < 1e-12)
    #expect(result.calibration == .geometricCorrection && result.sourceFrameIdentity == geometry.sourceFrameIdentity)
    let uncalibrated = try MedicalImageFrameGeometry(frameIdentity: identity(10).digest, grid: grid,
      pixelSpacing: nil, patientPlane: nil, coordinateSpaceIdentity: nil)
    let point = try uncalibrated.location(at: .zero)
    #expect(throws: MedicalImageFrameRefusal.metricGeometryUnavailable) {
      try uncalibrated.angle(from: point, at: point, to: point, standardUncertaintyDegrees: 0)
    }
    #expect(throws: MedicalImageFrameRefusal.sourceMismatch) {
      try geometry.angle(from: point, at: vertex, to: end, standardUncertaintyDegrees: 0)
    }
  }

  private func sampling(maximumColumns: Int = 64) throws -> MedicalReferencePlaneSampling {
    try .init(maximumInPlaneSpacingMM: 1, maximumThroughPlaneSpacingMM: 1,
        maximumColumns: maximumColumns, maximumRows: 64, maximumPlanes: 64)
  }

  private func identity(_ value: UInt8) throws -> VoxeliaOpaqueIdentity {
    VoxeliaOpaqueIdentity(domain: try VoxeliaDigestDomain("voxelia.validation.medical-reference-stack.v1"),
        canonicalPayload: [value])
  }

  private func source(convention: MedicalCoordinateConvention? = nil, dimensions: VolumeDimensions? = nil,
                      origin: FinitePoint3D? = nil, spacing: VoxelSpacing3D? = nil,
                      sourceIdentifier: UInt8 = 0) throws -> MedicalReformatSource {
    let dimensions = try dimensions ?? VolumeDimensions(x: 2, y: 2, z: 2)
    var bytes: [UInt8] = []
    for z in 0..<dimensions.z {
      for y in 0..<dimensions.y {
        for x in 0..<dimensions.x {
          let value = UInt16(x + 10 * y + 100 * z)
          bytes += [UInt8(truncatingIfNeeded: value), UInt8(truncatingIfNeeded: value >> 8)]
        }
      }
    }
    let calibration = try LinearCalibration(slope: 2, intercept: -1000)
    let volume = try NativeScalarVolume(storage: ImmutableByteStorage(copying: bytes,
        budget: .init(maximumBytes: bytes.count)),
        layout: .init(dimensions: dimensions, encoding: .unsignedInteger16, components: [.scalar]),
        byteOrder: .littleEndian, significantBits: .fullWidth(for: .unsignedInteger16), calibration: calibration,
        polarity: .lowValuesDark, geometry: .init(dimensions: dimensions, origin: origin ?? .init(x: 0, y: 0, z: 0),
          xDirection: .init(x: 1, y: 0, z: 0), yDirection: .init(x: 0, y: 1, z: 0), zDirection: .init(x: 0, y: 0, z: 1),
          spacing: spacing ?? .init(x: 1, y: 1, z: 1)), sourceIdentity: identity(sourceIdentifier))
    let input = try ScalarValueDomainDescriptor(identity: .init(opaqueIdentity: identity(3)), unit: nil, provenance: nil)
    let output = try MedicalScalarValueIdentityLibrary.computedTomographyHounsfieldDescriptor(provenance: nil)
    let pipeline = try ScalarValuePipeline(inputDomain: input, outputDomain: output, transform: .affine(.init(calibration)))
    return try MedicalReformatSource(field: .init(sourceVolume: volume), coordinateSpaceIdentity: identity(1),
        convention: convention ?? .leftPosteriorSuperior, valuePipeline: pipeline)
  }
}
