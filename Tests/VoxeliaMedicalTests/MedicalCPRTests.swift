// SPDX-License-Identifier: MIT

import Testing
import VoxeliaCore
import VoxeliaImaging
import VoxeliaMedical
import VoxeliaSpatial
import VoxeliaStorage

@MainActor
@Suite("Source-bound straightened and stretched CPR plans")
struct MedicalCPRTests {
  @Test("straightened rows retain source stations and independently calibrated values")
  func straightened() throws {
    for reflected in [false, true] {
      let source = try source(reflected: reflected)
      let frames = try frames(source)
      for interpolation in [ScalarInterpolation.nearest, .linear] {
        let plan = try makePlan(source, frames, interpolation: interpolation)
        let output = try execute(plan)
        #expect(plan.request.field.fieldIdentity == source.field.fieldIdentity)
        #expect(plan.request.geometry.rows == 5 && plan.request.geometry.columns == 5)
        for row in 0..<5 {
          #expect(try plan.arcLengthMM(atRow: row) == Double(row) * 4)
          for column in 0..<5 {
            let raw = Double(column + 2 + 40 + 100 * (row + 2))
            let sample = try #require(output.samples[row * 5 + column])
            #expect(abs(sample.value - (1000 - 2 * raw)) < 1e-9)
            #expect(sample.coverage > 0.999999999)
            let picked = try plan.sampleCenterLocation(column: column, row: row, source: source)
            let expected = try location(source, Double(column + 2), 4, Double(row + 2))
            #expect(try MedicalImageGeometry(source: source).distance(from: picked, to: expected).value < 1e-10)
          }
        }
        #expect(plan.outputValueDomain == source.valuePipeline.outputDomain)
      }
    }
  }

  @Test("CPR slab depth is transverse and negative calibration precedes every reducer")
  func transverseSlabs() throws {
    for reflected in [false, true] {
      let source = try source(reflected: reflected)
      let frames = try frames(source)
      for (mode, delta) in [(MedicalReformatMode.maximumIntensity, 20.0),
        (.minimumIntensity, -20), (.averageIntensity, 0)] {
        let plan = try makePlan(source, frames, mode: mode, thickness: 6)
        let values = try execute(plan).samples
        for row in 0..<5 {
          let expected = 1000 - 2 * Double(4 + 40 + 100 * (row + 2)) + delta
          #expect(abs(try #require(values[row * 5 + 2]).value - expected) < 1e-9)
        }
        #expect(throws: MedicalImageGeometryRefusal.ambiguousProjectionDepth) {
          try plan.sampleCenterLocation(column: 2, row: 2, source: source)
        }
      }
    }
  }

  @Test("curved stretched directions use an independent perpendicular projection and actual row world map")
  func curvedStretched() throws {
    let source = try source()
    let locations = try [location(source, 2, 3, 2), location(source, 3, 5, 3),
      location(source, 5, 4, 4), location(source, 4, 3, 6)]
    let centerline = try MedicalCenterline(source: source, locations: locations, maximumPointCount: 4)
    let frames = try centerline.frames(maximumStationSpacingMM: 2, maximumStationCount: 32,
      initialNormal: .init(x: 1, y: 0, z: 0))
    let reference = try UnitVector3D(x: 0, y: 1, z: 0)
    let plan = try makePlan(source, frames, style: .stretched(referenceDirection: reference), width: 1)
    let values = try execute(plan).samples
    guard case .rows(let rows) = plan.request.geometry else { Issue.record("CPR became planar"); return }
    for (row, station) in frames.geometry.stations.enumerated() {
      let t = station.frame.zAxis
      let along = t.y
      let components = [-along * t.x, 1 - along * t.y, -along * t.z]
      let length = components.reduce(0) { $0 + $1 * $1 }.squareRoot()
      let n = components.map { $0 / length }
      #expect(abs(rows.frames[row].xAxis.x - n[0]) < 1e-12)
      #expect(abs(rows.frames[row].xAxis.y - n[1]) < 1e-12)
      #expect(abs(rows.frames[row].xAxis.z - n[2]) < 1e-12)
      for column in 0..<5 {
        let offset = Double(column) * 0.5 - 1
        let p = station.frame.origin
        let dx = p.x + n[0] * offset - 10
        let dy = p.y + n[1] * offset + 20
        let dz = p.z + n[2] * offset - 30
        // Independent inverse of the explicitly generated oblique source.
        let raw = (0.6 * dx + 0.8 * dy) / 2 + 10 * (-0.8 * dx + 0.6 * dy) / 3 + 100 * dz / 4
        #expect(abs(try #require(values[row * 5 + column]).value - (1000 - 2 * raw)) < 1e-9)
      }
      #expect(try plan.arcLengthMM(atRow: row) == station.distance)
    }
    #expect(plan.contentIdentity != (try self.makePlan(source, frames, width: 1)).contentIdentity)
  }

  @Test("roll rotates the transverse ribbon without changing stations or longitudinal distance")
  func roll() throws {
    let source = try source()
    let frames = try frames(source)
    let plan = try makePlan(source, frames, width: 6, roll: .pi / 2)
    let values = try execute(plan).samples
    for row in 0..<5 {
      for column in 0..<5 {
        let expected = 1000 - 2 * Double(4 + 10 * (column + 2) + 100 * (row + 2))
        #expect(abs(try #require(values[row * 5 + column]).value - expected) < 1e-9)
      }
    }
    #expect(plan.frames == frames)
  }

  @Test("source exclusions remain missing and partial coverage never becomes background tissue")
  func missingCoverage() throws {
    let source = try source(constant: true, exclusion: .init(inclusiveLowerBound: 7, upperBound: 7))
    let frames = try frames(source)
    let plan = try makePlan(source, frames, width: 20, columns: 33)
    let values = try execute(plan).samples
    #expect(values.contains { $0 == nil })
    #expect(values.compactMap { $0 }.allSatisfy { abs($0.value - 916) < 1e-9 })
    #expect(values.compactMap { $0 }.contains { $0.coverage > 0 && $0.coverage < 0.999999999 })
    #expect(throws: MedicalImageGeometryRefusal.outsideSource) {
      try plan.sampleCenterLocation(column: 0, row: 2, source: source)
    }
  }

  @Test("each plan captures its explicit value pipeline while geometry remains reusable")
  func pipelineAndUnits() throws {
    let source = try source()
    let frames = try frames(source)
    let changed = try MedicalReformatSource(field: source.field,
      coordinateSpaceIdentity: source.coordinateSpaceIdentity, convention: source.convention,
      valuePipeline: .init(inputDomain: source.valuePipeline.inputDomain,
        outputDomain: source.valuePipeline.inputDomain,
        transform: .affine(.init(LinearCalibration(slope: 1, intercept: 0)))))
    let before = try makePlan(source, frames)
    let after = try makePlan(changed, frames)
    #expect(after.contentIdentity != before.contentIdentity)
    #expect(after.request.geometry == before.request.geometry)
    #expect(after.outputValueDomain.unit == nil)
    #expect(abs(try #require(execute(after).samples[12]).value - 444) < 1e-9)
    #expect(abs(try #require(execute(before).samples[12]).value - 112) < 1e-9)
  }

  @Test("foreign source, space and full convention refuse at planning and localization")
  func binding() throws {
    let original = try source()
    let frames = try frames(original)
    let plan = try makePlan(original, frames)
    let foreign = try source(tag: 99)
    #expect(throws: MedicalImageGeometryRefusal.sourceMismatch) { try self.makePlan(foreign, frames) }
    #expect(throws: MedicalImageGeometryRefusal.sourceMismatch) {
      try plan.sampleCenterLocation(column: 2, row: 2, source: foreign)
    }
    let otherSpace = try MedicalReformatSource(field: original.field, coordinateSpaceIdentity: identity(99),
      convention: original.convention, valuePipeline: original.valuePipeline)
    #expect(throws: MedicalReformatRefusal.coordinateSpaceMismatch) { try self.makePlan(otherSpace, frames) }
    let convention = try MedicalCoordinateConvention(identifier: original.convention.identifier,
      positiveX: .right, positiveY: .anterior, positiveZ: .superior)
    let otherConvention = try MedicalReformatSource(field: original.field,
      coordinateSpaceIdentity: original.coordinateSpaceIdentity, convention: convention,
      valuePipeline: original.valuePipeline)
    #expect(throws: MedicalReformatRefusal.coordinateConventionMismatch) { try self.makePlan(otherConvention, frames) }
  }

  @Test("unsafe controls, undefined stretched directions and exact output limits refuse")
  func limits() throws {
    let source = try source()
    let frames = try frames(source)
    for width in [Double.nan, .infinity, 0, -1] {
      #expect(throws: MedicalCPRRefusal.invalidSampling) { try makePlan(source, frames, width: width) }
    }
    #expect(throws: MedicalCPRRefusal.invalidSampling) { try makePlan(source, frames, roll: .nan) }
    #expect(throws: MedicalCPRRefusal.samplingLimitExceeded) { try makePlan(source, frames, maximumRows: 4) }
    #expect(throws: MedicalCPRRefusal.samplingLimitExceeded) { try makePlan(source, frames, maximumPixels: 24) }
    #expect(throws: MedicalCPRRefusal.samplingLimitExceeded) {
      try makePlan(source, frames, columns: Int.max, maximumPixels: Int.max)
    }
    #expect(throws: SpatialPathRefusal.ambiguousTransport) {
      try makePlan(source, frames, style: .stretched(referenceDirection: .init(x: 0, y: 0, z: 1)))
    }
    let plan = try makePlan(source, frames, maximumRows: 5, maximumPixels: 25)
    #expect(throws: MedicalCPRRefusal.rowOutOfBounds) { try plan.arcLengthMM(atRow: -1) }
    #expect(throws: MedicalCPRRefusal.rowOutOfBounds) { try plan.arcLengthMM(atRow: 5) }
    #expect(throws: ImagingContractError.self) {
      try ScalarSampling.execute(plan.request, budget: .init(maximumOutputBytes: 0, maximumSampleCount: 0))
    }
  }

  @Test("expanded ceilings and one hundred repeats preserve complete plan and sampling identity")
  func repeatedPlans() throws {
    let source = try source()
    let frames = try frames(source)
    let reference = try makePlan(source, frames, maximumRows: 5, maximumPixels: 25)
    let expected = try execute(reference)
    for _ in 0..<100 {
      let repeated = try makePlan(source, frames)
      #expect(repeated.contentIdentity == reference.contentIdentity)
      #expect(repeated.request.contentIdentity == reference.request.contentIdentity)
      #expect(try execute(repeated).samples == expected.samples)
    }
  }

  @Test("cancelled planning cannot publish even a complete prior frame sequence")
  func cancellation() async throws {
    let source = try source()
    let frames = try frames(source)
    let task = Task { @MainActor in try makePlan(source, frames) }
    task.cancel()
    do { _ = try await task.value; Issue.record("Cancelled CPR planning published") }
    catch { #expect(error is CancellationError) }
  }

  private func makePlan(_ source: MedicalReformatSource, _ frames: MedicalCenterlineFrames,
    style: MedicalCPRStyle = .straightened, width: Double = 4, columns: Int = 5,
    roll: Double = 0, mode: MedicalReformatMode = .slice, thickness: Double = 0,
    interpolation: ScalarInterpolation = .linear, maximumRows: Int = 128,
    maximumPixels: Int = 1_000_000) throws -> MedicalCPRPlan {
    try .init(source: source, frames: frames, prescription: .init(style: style,
      halfWidthMM: width, samplesAcross: columns, rollRadians: roll,
      slab: .init(mode: mode, thicknessMM: thickness, maximumSampleSpacingMM: 3, maximumSamples: 32),
      interpolation: interpolation, maximumRowCount: maximumRows, maximumPixelCount: maximumPixels))
  }

  private func frames(_ source: MedicalReformatSource) throws -> MedicalCenterlineFrames {
    let line = try MedicalCenterline(source: source,
      locations: [location(source, 4, 4, 2), location(source, 4, 4, 6)], maximumPointCount: 2)
    return try line.frames(maximumStationSpacingMM: 4, maximumStationCount: 5,
      initialNormal: source.field.requireSourceVolume().geometry.frame.xAxis)
  }

  private func execute(_ plan: MedicalCPRPlan) throws -> ScalarSamplingResult {
    try ScalarSampling.execute(plan.request,
      budget: .init(maximumOutputBytes: 1_000_000, maximumSampleCount: 1_000_000))
  }

  private func location(_ source: MedicalReformatSource, _ x: Double, _ y: Double, _ z: Double) throws -> MedicalImageLocation {
    let frame = try source.field.requireSourceVolume().geometry.frame
    let point = try FinitePoint3D(x: 10 + frame.xAxis.x * x * 2 + frame.yAxis.x * y * 3,
      y: -20 + frame.xAxis.y * x * 2 + frame.yAxis.y * y * 3, z: 30 + z * 4)
    let grid = try ScalarSamplingGrid(frame: .init(origin: point, xAxis: frame.xAxis, yAxis: frame.yAxis,
      zAxis: frame.zAxis), columns: 1, rows: 1, columnSpacing: 1, rowSpacing: 1)
    return try MedicalImageGeometry(source: source).centerPlaneLocation(at: .init(x: 0, y: 0),
      in: .init(grid: grid, coordinateSpaceIdentity: source.coordinateSpaceIdentity, convention: source.convention))
  }

  private func identity(_ byte: UInt8) throws -> VoxeliaOpaqueIdentity {
    .init(domain: try .init("voxelia.validation.cpr.v1"), canonicalPayload: [byte])
  }

  private func source(tag: UInt8 = 1, reflected: Bool = false, constant: Bool = false,
    exclusion: ScalarStoredValueExclusion = .none) throws -> MedicalReformatSource {
    let dimensions = try VolumeDimensions(x: 9, y: 9, z: 9)
    var bytes: [UInt8] = []
    for z in 0..<9 {
      for y in 0..<9 {
        for x in 0..<9 {
          let raw = constant ? (x == 4 && y == 4 && z == 4 ? 7 : 42) : x + 10 * y + 100 * z
          bytes += [UInt8(raw & 255), UInt8(raw >> 8)]
        }
      }
    }
    let calibration = try LinearCalibration(slope: -2, intercept: 1000)
    let sign = reflected ? -1.0 : 1.0
    let volume = try NativeScalarVolume(storage: ImmutableByteStorage(copying: bytes,
      budget: .init(maximumBytes: bytes.count)), layout: .init(dimensions: dimensions,
        encoding: .unsignedInteger16, components: [.scalar]), byteOrder: .littleEndian,
      significantBits: .fullWidth(for: .unsignedInteger16), calibration: calibration,
      polarity: .lowValuesDark, geometry: .init(dimensions: dimensions, origin: .init(x: 10, y: -20, z: 30),
        xDirection: .init(x: sign * 0.6, y: sign * 0.8, z: 0),
        yDirection: .init(x: -0.8, y: 0.6, z: 0), zDirection: .init(x: 0, y: 0, z: 1),
        spacing: .init(x: 2, y: 3, z: 4)), sourceIdentity: identity(tag), storedValueExclusion: exclusion)
    let input = try ScalarValueDomainDescriptor(identity: .init(opaqueIdentity: identity(3)), unit: nil, provenance: nil)
    let output = try MedicalScalarValueIdentityLibrary.computedTomographyHounsfieldDescriptor(provenance: nil)
    return try .init(field: .init(sourceVolume: volume), coordinateSpaceIdentity: identity(4),
      convention: .leftPosteriorSuperior,
      valuePipeline: .init(inputDomain: input, outputDomain: output, transform: .affine(.init(calibration))))
  }
}
