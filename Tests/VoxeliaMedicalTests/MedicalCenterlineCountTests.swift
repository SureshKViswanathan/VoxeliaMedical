// SPDX-License-Identifier: MIT

import Testing
import VoxeliaCore
import VoxeliaImaging
import VoxeliaMedical
import VoxeliaSpatial
import VoxeliaStorage

@MainActor
@Suite("Source-bound exact centerline station counts")
struct MedicalCenterlineCountTests {
  @Test("explicit count preserves physical endpoints, source identity and calibrated CPR samples")
  func calibratedRows() throws {
    for reflected in [false, true] {
      let source = try source(reflected: reflected)
      let line = try line(source)
      let seed = try source.field.requireSourceVolume().geometry.frame.xAxis
      let frames = try line.frames(stationCount: 56, maximumStationCount: 56, initialNormal: seed)
      #expect(frames.geometry.stations.count == 56 && frames.geometry.length == 7)
      #expect(frames.centerlineIdentity == line.contentIdentity)
      #expect(frames.sourceFieldIdentity == source.field.fieldIdentity)
      #expect(frames.coordinateSpaceIdentity == source.coordinateSpaceIdentity && frames.convention == source.convention)
      let plan = try plan(source, frames)
      let result = try ScalarSampling.execute(plan.request,
        budget: .init(maximumOutputBytes: 100_000, maximumSampleCount: 1000))
      #expect(result.samples.count == 168)
      for row in 0..<56 {
        let z = 1 + Double(row) * 7 / 55
        let center = try plan.sampleCenterLocation(column: 1, row: row, source: source)
        #expect(abs(center.position.z - z) < 2e-15)
        #expect(abs(try plan.arcLengthMM(atRow: row) - (z - 1)) < 2e-15)
        for column in 0..<3 {
          let raw = Double(column + 3) + 40 + 100 * z
          #expect(abs(try #require(result.samples[row * 3 + column]).value - (1000 - 2 * raw)) < 1e-9)
        }
      }
    }
  }

  @Test("count and spacing share Medical identity when the actual station geometry agrees")
  func identity() throws {
    let source = try source()
    let line = try line(source)
    let seed = try UnitVector3D(x: 1, y: 0, z: 0)
    let spaced = try line.frames(maximumStationSpacingMM: 1, maximumStationCount: 8, initialNormal: seed)
    let counted = try line.frames(stationCount: 8, maximumStationCount: 8, initialNormal: seed)
    #expect(counted == spaced)
    let expanded = try line.frames(stationCount: 8, maximumStationCount: 128, initialNormal: seed)
    #expect(expanded.contentIdentity == counted.contentIdentity)
    #expect(try plan(source, spaced).contentIdentity == plan(source, counted).contentIdentity)
    let changed = try line.frames(stationCount: 56, maximumStationCount: 56, initialNormal: seed)
    #expect(changed.contentIdentity != counted.contentIdentity)
    #expect(try plan(source, changed).request.geometry.rows == 56)
  }

  @Test("frame counts do not weaken source, space or convention applicability")
  func applicability() throws {
    let source = try source()
    let frames = try line(source).frames(stationCount: 56, maximumStationCount: 56,
      initialNormal: .init(x: 1, y: 0, z: 0))
    #expect(throws: MedicalImageGeometryRefusal.sourceMismatch) { try plan(self.source(tag: 9), frames) }
    let foreignSpace = try MedicalReformatSource(field: source.field, coordinateSpaceIdentity: identity(8),
      convention: source.convention, valuePipeline: source.valuePipeline)
    #expect(throws: MedicalReformatRefusal.coordinateSpaceMismatch) { try plan(foreignSpace, frames) }
    let foreignConvention = try MedicalReformatSource(field: source.field, coordinateSpaceIdentity: source.coordinateSpaceIdentity,
      convention: .rightAnteriorSuperior, valuePipeline: source.valuePipeline)
    #expect(throws: MedicalReformatRefusal.coordinateConventionMismatch) { try plan(foreignConvention, frames) }
  }

  @Test("count ceilings and collapsed schedules refuse through Core before plan publication")
  func refusal() throws {
    let source = try source()
    let line = try line(source)
    let seed = try UnitVector3D(x: 1, y: 0, z: 0)
    #expect(throws: SpatialPathRefusal.invalidLimit) {
      try line.frames(stationCount: 1, maximumStationCount: 56, initialNormal: seed)
    }
    #expect(throws: SpatialPathRefusal.stationLimitExceeded) {
      try line.frames(stationCount: 56, maximumStationCount: 55, initialNormal: seed)
    }
    #expect(throws: SpatialPathRefusal.unrepresentableLength) {
      try line.frames(stationCount: Int.max, maximumStationCount: Int.max, initialNormal: seed)
    }
    #expect(try line.frames(stationCount: 56, maximumStationCount: 56, initialNormal: seed).geometry.stations.count == 56)
  }

  @Test("cancelled exact-count frame requests cannot publish a Medical identity")
  func cancellation() async throws {
    let line = try line(source())
    let task = Task { @MainActor in
      try line.frames(stationCount: 56, maximumStationCount: 56, initialNormal: .init(x: 1, y: 0, z: 0))
    }
    task.cancel()
    await #expect(throws: CancellationError.self) { try await task.value }
  }

  private func line(_ source: MedicalReformatSource) throws -> MedicalCenterline {
    let locations = try [1.0, 8.0].map { z in
      let sign = try source.field.requireSourceVolume().geometry.frame.xAxis.x
      let prescription = try MedicalPlanePrescription.radiological(.axial,
        firstCenter: .init(x: sign * 4, y: 4, z: z), columns: 1, rows: 1, columnSpacingMM: 1, rowSpacingMM: 1,
        coordinateSpaceIdentity: source.coordinateSpaceIdentity, convention: source.convention)
      return try MedicalImageGeometry(source: source).centerPlaneLocation(at: .init(x: 0, y: 0), in: prescription)
    }
    return try .init(source: source, locations: locations, maximumPointCount: 2)
  }

  private func plan(_ source: MedicalReformatSource, _ frames: MedicalCenterlineFrames) throws -> MedicalCPRPlan {
    try .init(source: source, frames: frames, prescription: .init(style: .straightened,
      halfWidthMM: 1, samplesAcross: 3, rollRadians: 0,
      slab: .init(mode: .slice, thicknessMM: 0, maximumSampleSpacingMM: 1, maximumSamples: 1),
      interpolation: .linear, maximumRowCount: 56, maximumPixelCount: 168))
  }

  private func identity(_ tag: UInt8) throws -> VoxeliaOpaqueIdentity {
    .init(domain: try .init("voxelia.validation.centerline-count.v1"), canonicalPayload: [tag])
  }

  private func source(tag: UInt8 = 1, reflected: Bool = false) throws -> MedicalReformatSource {
    let dimensions = try VolumeDimensions(x: 9, y: 9, z: 9)
    let bytes: [UInt8] = (0..<729).flatMap { index in
      let raw = index % 9 + 10 * (index / 9 % 9) + 100 * (index / 81)
      return [UInt8(raw & 255), UInt8(raw >> 8)]
    }
    let calibration = try LinearCalibration(slope: -2, intercept: 1000)
    let volume = try NativeScalarVolume(storage: ImmutableByteStorage(copying: bytes,
      budget: .init(maximumBytes: bytes.count)), layout: .init(dimensions: dimensions,
        encoding: .unsignedInteger16, components: [.scalar]), byteOrder: .littleEndian,
      significantBits: .fullWidth(for: .unsignedInteger16), calibration: calibration,
      polarity: .lowValuesDark, geometry: .init(dimensions: dimensions, origin: .init(x: 0, y: 0, z: 0),
        xDirection: .init(x: reflected ? -1 : 1, y: 0, z: 0),
        yDirection: .init(x: 0, y: 1, z: 0), zDirection: .init(x: 0, y: 0, z: 1),
        spacing: .init(x: 1, y: 1, z: 1)), sourceIdentity: identity(tag))
    let input = try ScalarValueDomainDescriptor(identity: .init(opaqueIdentity: identity(3)), unit: nil, provenance: nil)
    let output = try MedicalScalarValueIdentityLibrary.computedTomographyHounsfieldDescriptor(provenance: nil)
    return try .init(field: .init(sourceVolume: volume), coordinateSpaceIdentity: identity(4),
      convention: .leftPosteriorSuperior,
      valuePipeline: .init(inputDomain: input, outputDomain: output, transform: .affine(.init(calibration))))
  }
}
