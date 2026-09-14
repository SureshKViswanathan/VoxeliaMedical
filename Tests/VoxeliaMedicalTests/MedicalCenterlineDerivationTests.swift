// SPDX-License-Identifier: MIT

import Testing
import VoxeliaCore
import VoxeliaImaging
import VoxeliaMedical
import VoxeliaSpatial
import VoxeliaStorage

@MainActor
@Suite("Medical authored and smoothed centerline binding")
struct MedicalCenterlineDerivationTests {
  @Test("derived curve retains authored geometry and has its own physical length")
  func authoredAndDerived() throws {
    for reflected in [false, true] {
      let source = try source(reflected: reflected)
      let line = try line(source)
      let derived = try MedicalCenterlineDerivation(source: source, authored: line,
        cornerCuttingPasses: 1, maximumPointCount: 6)
      #expect(derived.authored == line && line.path.points.count == 3 && line.path.length == 8)
      #expect(derived.derived.path.points.count == 6 && derived.cornerCuttingPasses == 1)
      #expect(abs(derived.derived.path.length - (6 + 2.0.squareRoot())) < 2e-15)
      #expect(derived.derived.path.points.first == line.path.points.first)
      #expect(derived.derived.path.points.last == line.path.points.last)
      let expected = try [(1.0, 1.0), (2, 1), (4, 1), (5, 2), (5, 4), (5, 5)].map {
        try location(source, x: $0.0, y: $0.1, z: 4).position
      }
      #expect(derived.derived.path.points == expected)
      #expect(derived.derived.sourceFieldIdentity == line.sourceFieldIdentity)
      #expect(derived.derived.coordinateSpaceIdentity == line.coordinateSpaceIdentity)
      #expect(derived.derived.convention == line.convention)
      #expect(derived.derived.contentIdentity != line.contentIdentity)
    }
  }

  @Test("zero passes preserve prior frame identity and larger ceilings do not change derivations")
  func identities() throws {
    let source = try source()
    let line = try line(source)
    let zero = try MedicalCenterlineDerivation(source: source, authored: line,
      cornerCuttingPasses: 0, maximumPointCount: 3)
    #expect(zero.authored == line && zero.derived == line)
    #expect(try frames(zero.derived) == frames(line))
    let one = try MedicalCenterlineDerivation(source: source, authored: line,
      cornerCuttingPasses: 1, maximumPointCount: 6)
    let two = try MedicalCenterlineDerivation(source: source, authored: line,
      cornerCuttingPasses: 2, maximumPointCount: 12)
    #expect(zero.contentIdentity != one.contentIdentity && one.contentIdentity != two.contentIdentity)
    for _ in 0..<100 {
      #expect(try MedicalCenterlineDerivation(source: source, authored: line,
        cornerCuttingPasses: 2, maximumPointCount: 4096) == two)
    }
    // An equivalent derived geometry admitted as authored must retain distinct
    // derivation provenance even though its rendering geometry can agree.
    let otherAuthorship = try MedicalCenterlineDerivation(source: source, authored: one.derived,
      cornerCuttingPasses: 0, maximumPointCount: 6)
    #expect(otherAuthorship.derived == one.derived)
    #expect(otherAuthorship.contentIdentity != one.contentIdentity)
  }

  @Test("smoothing uses the original calibrated source through shared CPR execution")
  func calibratedCPR() throws {
    for reflected in [false, true] {
      let source = try source(reflected: reflected)
      let derivation = try MedicalCenterlineDerivation(source: source, authored: line(source),
        cornerCuttingPasses: 2, maximumPointCount: 12)
      let plan = try plan(source, frames(derivation.derived))
      let result = try ScalarSampling.execute(plan.request,
        budget: .init(maximumOutputBytes: 100_000, maximumSampleCount: 1000))
      #expect(result.sourceFieldIdentity == source.field.fieldIdentity)
      #expect(plan.outputValueDomain == source.valuePipeline.outputDomain)
      #expect(result.samples.count == 27)
      for row in 0..<9 {
        let center = try plan.sampleCenterLocation(column: 1, row: row, source: source)
        let x = (reflected ? -1.0 : 1.0) * center.position.x
        let y = center.position.y
        #expect(abs(try plan.arcLengthMM(atRow: row)
          - Double(row) * derivation.derived.path.length / 8) < 2e-14)
        for column in 0..<3 {
          // The transported normal is the independent world Z axis. The
          // original integer ramp is x + 10y + 100z, calibrated exactly once.
          let z = center.position.z + 0.5 * Double(column - 1)
          let expected = 1000 - 2 * (x + 10 * y + 100 * z)
          #expect(abs(try #require(result.samples[row * 3 + column]).value - expected) < 1e-9)
        }
      }
    }
  }

  @Test("foreign fields, coordinate spaces and spoofed conventions refuse before derivation")
  func applicability() throws {
    let source = try source()
    let line = try line(source)
    let changedConvention = try MedicalCoordinateConvention(identifier: source.convention.identifier,
      positiveX: .right, positiveY: .anterior, positiveZ: .superior)
    let foreignSpace = try MedicalReformatSource(field: source.field, coordinateSpaceIdentity: identity(8),
      convention: source.convention, valuePipeline: source.valuePipeline)
    let foreignConvention = try MedicalReformatSource(field: source.field,
      coordinateSpaceIdentity: source.coordinateSpaceIdentity, convention: changedConvention,
      valuePipeline: source.valuePipeline)
    for passes in [0, 2] {
      #expect(throws: MedicalImageGeometryRefusal.sourceMismatch) {
        try MedicalCenterlineDerivation(source: self.source(tag: 9), authored: line,
          cornerCuttingPasses: passes, maximumPointCount: 12)
      }
      #expect(throws: MedicalReformatRefusal.coordinateSpaceMismatch) {
        try MedicalCenterlineDerivation(source: foreignSpace, authored: line,
          cornerCuttingPasses: passes, maximumPointCount: 12)
      }
      #expect(throws: MedicalReformatRefusal.coordinateConventionMismatch) {
        try MedicalCenterlineDerivation(source: foreignConvention, authored: line,
          cornerCuttingPasses: passes, maximumPointCount: 12)
      }
    }
  }

  @Test("Core count limits and geometry refusals survive the Medical boundary")
  func refusals() throws {
    let source = try source()
    let line = try line(source)
    #expect(throws: SpatialSmoothingRefusal.invalidPassCount) {
      try MedicalCenterlineDerivation(source: source, authored: line,
        cornerCuttingPasses: -1, maximumPointCount: 12)
    }
    #expect(throws: SpatialPathRefusal.pointLimitExceeded) {
      try MedicalCenterlineDerivation(source: source, authored: line,
        cornerCuttingPasses: 2, maximumPointCount: 11)
    }
    #expect(throws: SpatialPathRefusal.pointLimitExceeded) {
      try MedicalCenterlineDerivation(source: source, authored: line,
        cornerCuttingPasses: Int.max, maximumPointCount: Int.max)
    }
    let folded = try MedicalCenterline(source: source,
      locations: [location(source, x: 1, y: 1, z: 4), location(source, x: 5, y: 1, z: 4),
        location(source, x: 1, y: 1, z: 4)], maximumPointCount: 3)
    #expect(throws: SpatialPathRefusal.degenerateSegment) {
      try MedicalCenterlineDerivation(source: source, authored: folded,
        cornerCuttingPasses: 1, maximumPointCount: 6)
    }
    #expect(line.path.points.count == 3 && line.path.length == 8)
  }

  @Test("cancelled derivation cannot publish even with zero smoothing")
  func cancellation() async throws {
    let source = try source()
    let line = try line(source)
    for passes in [0, 2] {
      let pending = Task { @MainActor in
        try MedicalCenterlineDerivation(source: source, authored: line,
          cornerCuttingPasses: passes, maximumPointCount: 12)
      }
      pending.cancel()
      await #expect(throws: CancellationError.self) { try await pending.value }
    }
  }

  private func location(_ source: MedicalReformatSource, x: Double, y: Double, z: Double) throws -> MedicalImageLocation {
    let sign = try source.field.requireSourceVolume().geometry.frame.xAxis.x
    let prescription = try MedicalPlanePrescription.radiological(.axial,
      firstCenter: .init(x: sign * x, y: y, z: z), columns: 1, rows: 1, columnSpacingMM: 1, rowSpacingMM: 1,
      coordinateSpaceIdentity: source.coordinateSpaceIdentity, convention: source.convention)
    return try MedicalImageGeometry(source: source).centerPlaneLocation(at: .init(x: 0, y: 0), in: prescription)
  }

  private func line(_ source: MedicalReformatSource) throws -> MedicalCenterline {
    try .init(source: source, locations: [location(source, x: 1, y: 1, z: 4),
      location(source, x: 5, y: 1, z: 4), location(source, x: 5, y: 5, z: 4)], maximumPointCount: 3)
  }

  private func frames(_ line: MedicalCenterline) throws -> MedicalCenterlineFrames {
    try line.frames(stationCount: 9, maximumStationCount: 9, initialNormal: .init(x: 0, y: 0, z: 1))
  }

  private func plan(_ source: MedicalReformatSource, _ frames: MedicalCenterlineFrames) throws -> MedicalCPRPlan {
    try .init(source: source, frames: frames, prescription: .init(style: .straightened,
      halfWidthMM: 0.5, samplesAcross: 3, rollRadians: 0,
      slab: .init(mode: .slice, thicknessMM: 0, maximumSampleSpacingMM: 1, maximumSamples: 1),
      interpolation: .linear, maximumRowCount: 9, maximumPixelCount: 27))
  }

  private func identity(_ tag: UInt8) throws -> VoxeliaOpaqueIdentity {
    .init(domain: try .init("voxelia.validation.centerline-smoothing.v1"), canonicalPayload: [tag])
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
