// SPDX-License-Identifier: MIT

import Foundation
import Testing
import VoxeliaCore
import VoxeliaImaging
import VoxeliaMedical
import VoxeliaSpatial
import VoxeliaStorage

@MainActor
@Suite("Source-bound medical centerlines and cross-sections")
struct MedicalCenterlineTests {
  @Test("original point order, source binding and physical arc stations are explicit")
  func pathGeometry() throws {
    let source = try source()
    let locations = try [location(source, x: 2, y: 2, z: 1), location(source, x: 2, y: 2, z: 3)]
    let line = try MedicalCenterline(source: source, locations: locations, maximumPointCount: 2)
    #expect(line.path.points == locations.map(\.position))
    #expect(line.path.length == 8)
    #expect(line.sourceFieldIdentity == source.field.fieldIdentity)
    #expect(line.coordinateSpaceIdentity == source.coordinateSpaceIdentity && line.convention == source.convention)
    let frames = try frames(line, source: source)
    #expect(frames.geometry.stations.map(\.distance) == [0, 4, 8])
    #expect(frames.geometry.stations.first?.frame.origin == locations.first?.position)
    #expect(frames.geometry.stations.last?.frame.origin == locations.last?.position)
    let section = try frames.crossSection(source: source, request: request())
    #expect(section.arcLengthMM == 4 && section.frameSequenceIdentity == frames.contentIdentity)
    #expect(section.center == (try location(source, x: 2, y: 2, z: 2)))
    let rebuilt = try MedicalImageGeometry(source: source).measurementLocation(at: .init(x: 2, y: 2),
      in: section.plan.prescription, slab: section.plan.slab)
    #expect(try MedicalImageGeometry(source: source).distance(from: rebuilt, to: section.center).value < 1e-10)
  }

  @Test("anisotropic oblique and reflected sections match an independent calibrated ramp with roll")
  func analyticSections() throws {
    for reflected in [false, true] {
      for ras in [false, true] {
        let source = try source(reflected: reflected, ras: ras)
        let frames = try frames(line(source), source: source)
        for interpolation in [ScalarInterpolation.nearest, .linear] {
          for rolled in [false, true] {
            let section = try frames.crossSection(source: source,
              request: request(roll: rolled ? .pi / 2 : 0, interpolation: interpolation))
            let result = try execute(section)
            let sign = reflected ? -1.0 : 1.0
            for row in 0..<5 {
              for column in 0..<5 {
                let x = rolled ? 2 - Double(row - 2) : 2 + Double(column - 2)
                let y = 2 + sign * Double((rolled ? column : row) - 2) * 2 / 3
                let raw = interpolation == .nearest ? x.rounded() + 10 * y.rounded() + 200 : x + 10 * y + 200
                let sample = try #require(result.samples[column + row * 5])
                #expect(abs(sample.value - (1000 - 2 * raw)) < 1e-9)
                #expect(sample.coverage > 0.999999999)
              }
            }
            #expect(result.sourceFieldIdentity == source.field.fieldIdentity)
            #expect(section.plan.outputValueDomain == source.valuePipeline.outputDomain)
            #expect(section.plan.prescription.convention == source.convention)
          }
        }
      }
    }
  }

  @Test("curved source paths produce oblique sections through the shared calibrated world sampler")
  func curvedSections() throws {
    let source = try source()
    let line = try MedicalCenterline(source: source,
      locations: [location(source, x: 1, y: 1, z: 1), location(source, x: 2, y: 2, z: 2),
        location(source, x: 3, y: 1, z: 3)], maximumPointCount: 3)
    let frames = try line.frames(maximumStationSpacingMM: 4, maximumStationCount: 4,
      initialNormal: source.field.requireSourceVolume().geometry.frame.xAxis)
    #expect(frames.geometry.stations.count == 4)
    for index in frames.geometry.stations.indices {
      let section = try frames.crossSection(source: source, request: request(index: index, width: 0.5, count: 3))
      let result = try execute(section)
      let frame = section.plan.prescription.grid.frame
      #expect(try frame.zAxis.vector.dot(frames.geometry.stations[index].frame.zAxis.vector) > 0.99999999999)
      for row in 0..<3 {
        for column in 0..<3 {
          // Independent orthonormal inverse of the explicitly generated source.
          let dx = frame.origin.x + frame.xAxis.x * Double(column) * 0.5
            + frame.yAxis.x * Double(row) * 0.5 - 10
          let dy = frame.origin.y + frame.xAxis.y * Double(column) * 0.5
            + frame.yAxis.y * Double(row) * 0.5 + 20
          let dz = frame.origin.z + frame.xAxis.z * Double(column) * 0.5
            + frame.yAxis.z * Double(row) * 0.5 - 30
          let raw = (0.6 * dx + 0.8 * dy) / 2 + 10 * (-0.8 * dx + 0.6 * dy) / 3 + 100 * dz / 4
          #expect(abs(try #require(result.samples[column + row * 3]).value - (1000 - 2 * raw)) < 1e-9)
        }
      }
    }
  }

  @Test("slab depth follows the tangent and calibration precedes every reducer exactly once")
  func slabReducers() throws {
    let source = try source()
    let frames = try frames(line(source), source: source)
    for (mode, expected) in [(MedicalReformatMode.maximumIntensity, 756.0), (.minimumIntensity, 356),
      (.averageIntensity, 556)] {
      for interpolation in [ScalarInterpolation.nearest, .linear] {
        let section = try frames.crossSection(source: source,
          request: request(mode: mode, thickness: 8, interpolation: interpolation))
        #expect(section.plan.slab.depth.sampleCount == 3)
        #expect(abs(try #require(execute(section).samples[12]).value - expected) < 1e-9)
        #expect(throws: MedicalImageGeometryRefusal.ambiguousProjectionDepth) {
          try MedicalImageGeometry(source: source).measurementLocation(at: .init(x: 2, y: 2),
            in: section.plan.prescription, slab: section.plan.slab)
        }
      }
    }
  }

  @Test("outside support and padding stay missing while partial coverage and unknown units survive")
  func coverageAndExclusion() throws {
    for excluded in [false, true] {
      // A distinct excluded centre creates partial interpolation coverage.
      // Outside physical support remains nil; edge replication is not padding.
      let source = try source(constant: true, unknownUnit: true, paddedCenter: true,
        exclusion: .init(inclusiveLowerBound: 7, upperBound: excluded ? 42 : 7))
      let frames = try frames(line(source), source: source)
      let section = try frames.crossSection(source: source, request: request(width: 7, count: 9))
      let result = try execute(section)
      #expect(section.plan.outputValueDomain.unit == nil)
      #expect(section.center.sourceFieldIdentity == source.field.fieldIdentity)
      if excluded {
        #expect(result.samples.allSatisfy { $0 == nil })
      } else {
        let included = result.samples.compactMap { $0 }
        #expect(!included.isEmpty && result.samples.contains { $0 == nil })
        #expect(included.contains { $0.coverage > 0 && $0.coverage < 0.999999 })
        #expect(included.allSatisfy { abs($0.value - 916) < 1e-9 })
      }
    }
  }

  @Test("foreign source, coordinate space and full convention refuse at ingress and section planning")
  func sourceBinding() throws {
    let original = try source()
    let line = try line(original)
    let frames = try frames(line, source: original)
    let changedConvention = try MedicalCoordinateConvention(identifier: original.convention.identifier,
      positiveX: .right, positiveY: .anterior, positiveZ: .superior)
    let alternatives: [(MedicalReformatSource, any Error)] = [
      (try source(tag: 2), MedicalImageGeometryRefusal.sourceMismatch),
      (try .init(field: original.field, coordinateSpaceIdentity: identity(77), convention: original.convention,
        valuePipeline: original.valuePipeline), MedicalReformatRefusal.coordinateSpaceMismatch),
      (try .init(field: original.field, coordinateSpaceIdentity: original.coordinateSpaceIdentity,
        convention: changedConvention, valuePipeline: original.valuePipeline), MedicalReformatRefusal.coordinateConventionMismatch)
    ]
    let locations = try [location(original, x: 2, y: 2, z: 1), location(original, x: 2, y: 2, z: 3)]
    for (foreign, expected) in alternatives {
      do {
        _ = try MedicalCenterline(source: foreign, locations: locations, maximumPointCount: 2)
        Issue.record("Foreign source accepted original locations")
      } catch {
        #expect(ObjectIdentifier(type(of: error)) == ObjectIdentifier(type(of: expected)))
        #expect(String(describing: error) == String(describing: expected))
      }
      do {
        _ = try frames.crossSection(source: foreign, request: request())
        Issue.record("Foreign source accepted original frames")
      } catch {
        #expect(ObjectIdentifier(type(of: error)) == ObjectIdentifier(type(of: expected)))
        #expect(String(describing: error) == String(describing: expected))
      }
    }
  }

  @Test("geometry is reusable but each plan captures its explicit value pipeline")
  func pipelineCapture() throws {
    let original = try source()
    let line = try line(original)
    let frames = try frames(line, source: original)
    let pipeline = try ScalarValuePipeline(inputDomain: original.valuePipeline.inputDomain,
      outputDomain: original.valuePipeline.inputDomain, transform: .affine(.init(LinearCalibration(slope: 1, intercept: 0))))
    let changed = try MedicalReformatSource(field: original.field,
      coordinateSpaceIdentity: original.coordinateSpaceIdentity, convention: original.convention, valuePipeline: pipeline)
    #expect(try self.line(changed).contentIdentity == line.contentIdentity)
    let before = try frames.crossSection(source: original, request: request())
    let after = try frames.crossSection(source: changed, request: request())
    #expect(before.contentIdentity != after.contentIdentity)
    #expect(before.frameSequenceIdentity == after.frameSequenceIdentity)
    #expect(abs(try #require(execute(before).samples[12]).value - 556) < 1e-9)
    #expect(abs(try #require(execute(after).samples[12]).value - 222) < 1e-9)
    #expect(after.plan.outputValueDomain.unit == nil)
  }

  @Test("limits, degenerate paths and unsafe section controls refuse without coarsening")
  func limits() throws {
    let source = try source()
    let location = try location(source, x: 2, y: 2, z: 1)
    #expect(throws: SpatialPathRefusal.degenerateSegment) {
      try MedicalCenterline(source: source, locations: [location, location], maximumPointCount: 2)
    }
    #expect(throws: SpatialPathRefusal.pointLimitExceeded) {
      try MedicalCenterline(source: source, locations: [location, location, location], maximumPointCount: 2)
    }
    let line = try line(source)
    #expect(throws: SpatialPathRefusal.stationLimitExceeded) {
      try line.frames(maximumStationSpacingMM: 1, maximumStationCount: 8, initialNormal: .init(x: 1, y: 0, z: 0))
    }
    let frames = try frames(line, source: source)
    for width in [Double.nan, .infinity, 0, -1] {
      #expect(throws: MedicalCenterlineRefusal.invalidSectionSampling) { try request(width: width) }
    }
    for roll in [Double.nan, .infinity] {
      #expect(throws: MedicalCenterlineRefusal.invalidSectionSampling) { try request(roll: roll) }
    }
    #expect(throws: MedicalCenterlineRefusal.invalidSectionSampling) { try request(index: -1) }
    #expect(throws: MedicalCenterlineRefusal.invalidSectionSampling) { try request(count: 1) }
    #expect(throws: MedicalCenterlineRefusal.sectionLimitExceeded) { try request(count: 10, maximum: 9) }
    #expect(throws: MedicalCenterlineRefusal.stationOutOfBounds) {
      try frames.crossSection(source: source, request: request(index: 3))
    }
    #expect(throws: ImagingContractError.samplingWorkOverflow) {
      try frames.crossSection(source: source, request: request(count: Int.max, maximum: Int.max))
    }
    let section = try frames.crossSection(source: source, request: request())
    #expect(throws: ImagingContractError.self) {
      try ScalarGridSampling.execute(section.plan.request, budget: .init(maximumOutputBytes: 0, maximumSampleCount: 0))
    }
  }

  @Test("one hundred plans retain identities and expanded admission ceilings do not change output")
  func repeats() throws {
    let source = try source()
    let line = try line(source)
    let expectedFrames = try frames(line, source: source)
    let expected = try expectedFrames.crossSection(source: source, request: request())
    for _ in 0..<100 {
      let repeated = try frames(self.line(source), source: source)
      #expect(repeated == expectedFrames)
      #expect(try repeated.crossSection(source: source, request: request()).contentIdentity == expected.contentIdentity)
    }
    let expanded = try line.frames(maximumStationSpacingMM: 4, maximumStationCount: 1000,
      initialNormal: source.field.requireSourceVolume().geometry.frame.xAxis)
    #expect(expanded == expectedFrames)
    #expect(try expanded.crossSection(source: source, request: request(maximum: 1000)).contentIdentity == expected.contentIdentity)
    let reversed = try MedicalCenterline(source: source,
      locations: [location(source, x: 2, y: 2, z: 3), location(source, x: 2, y: 2, z: 1)], maximumPointCount: 2)
    #expect(reversed.contentIdentity != line.contentIdentity)
  }

  @Test("cancelled admission, frame building and section planning cannot publish")
  func cancellation() async throws {
    let source = try source()
    let line = try line(source)
    let frames = try frames(line, source: source)
    for operation in 0..<3 {
      let task = Task { @MainActor in
        if operation == 0 { _ = try self.line(source) }
        if operation == 1 { _ = try self.frames(line, source: source) }
        if operation == 2 { _ = try frames.crossSection(source: source, request: request()) }
      }
      task.cancel()
      do { try await task.value; Issue.record("Cancelled Medical path request published") }
      catch { #expect(error is CancellationError) }
    }
  }

  private func line(_ source: MedicalReformatSource) throws -> MedicalCenterline {
    try .init(source: source, locations: [location(source, x: 2, y: 2, z: 1), location(source, x: 2, y: 2, z: 3)],
      maximumPointCount: 2)
  }

  private func frames(_ line: MedicalCenterline, source: MedicalReformatSource) throws -> MedicalCenterlineFrames {
    try line.frames(maximumStationSpacingMM: 4, maximumStationCount: 3,
      initialNormal: source.field.requireSourceVolume().geometry.frame.xAxis)
  }

  private func request(index: Int = 1, width: Double = 4, count: Int = 5, maximum: Int = 128,
    roll: Double = 0, mode: MedicalReformatMode = .slice, thickness: Double = 0,
    interpolation: ScalarInterpolation = .linear) throws -> MedicalCenterlineSectionRequest {
    try .init(stationIndex: index, halfWidthMM: width, samplesPerSide: count,
      maximumSamplesPerSide: maximum, rollRadians: roll,
      slab: .init(mode: mode, thicknessMM: thickness, maximumSampleSpacingMM: 4, maximumSamples: 32),
      interpolation: interpolation)
  }

  private func execute(_ section: MedicalCenterlineSection) throws -> ScalarGridSamplingResult {
    try ScalarGridSampling.execute(section.plan.request,
      budget: .init(maximumOutputBytes: 1_000_000, maximumSampleCount: 1_000_000))
  }

  private func location(_ source: MedicalReformatSource, x: Double, y: Double, z: Double) throws -> MedicalImageLocation {
    let geometry = try source.field.requireSourceVolume().geometry
    let origin = geometry.frame.origin
    let frame = geometry.frame
    // Independent affine source-coordinate expansion; no inverse or path helper.
    let point = try FinitePoint3D(
      x: origin.x + frame.xAxis.x * x * 2 + frame.yAxis.x * y * 3,
      y: origin.y + frame.xAxis.y * x * 2 + frame.yAxis.y * y * 3,
      z: origin.z + z * 4)
    let grid = try ScalarSamplingGrid(frame: .init(origin: point, xAxis: frame.xAxis,
      yAxis: frame.yAxis, zAxis: frame.zAxis), columns: 1, rows: 1, columnSpacing: 1, rowSpacing: 1)
    return try MedicalImageGeometry(source: source).centerPlaneLocation(at: .init(x: 0, y: 0),
      in: .init(grid: grid, coordinateSpaceIdentity: source.coordinateSpaceIdentity, convention: source.convention))
  }

  private func identity(_ byte: UInt8) throws -> VoxeliaOpaqueIdentity {
    .init(domain: try .init("voxelia.validation.centerline.v1"), canonicalPayload: [byte])
  }

  private func source(tag: UInt8 = 1, reflected: Bool = false, ras: Bool = false,
    constant: Bool = false, unknownUnit: Bool = false, paddedCenter: Bool = false,
    exclusion: ScalarStoredValueExclusion = .none) throws -> MedicalReformatSource {
    let dimensions = try VolumeDimensions(x: 5, y: 5, z: 5)
    var bytes: [UInt8] = []
    for z in 0..<5 {
      for y in 0..<5 {
        for x in 0..<5 {
          let value = constant ? (paddedCenter && x == 2 && y == 2 && z == 2 ? 7 : 42) : x + 10 * y + 100 * z
          bytes += [UInt8(value & 255), UInt8(value >> 8)]
        }
      }
    }
    let calibration = try LinearCalibration(slope: -2, intercept: 1000)
    let sign = reflected ? -1.0 : 1.0
    let volume = try NativeScalarVolume(storage: ImmutableByteStorage(copying: bytes,
      budget: .init(maximumBytes: bytes.count)),
      layout: .init(dimensions: dimensions, encoding: .unsignedInteger16, components: [.scalar]),
      byteOrder: .littleEndian, significantBits: .fullWidth(for: .unsignedInteger16), calibration: calibration,
      polarity: .lowValuesDark,
      geometry: .init(dimensions: dimensions, origin: .init(x: 10, y: -20, z: 30),
        xDirection: .init(x: sign * 0.6, y: sign * 0.8, z: 0),
        yDirection: .init(x: -0.8, y: 0.6, z: 0), zDirection: .init(x: 0, y: 0, z: 1),
        spacing: .init(x: 2, y: 3, z: 4)), sourceIdentity: identity(tag), storedValueExclusion: exclusion)
    let input = try ScalarValueDomainDescriptor(identity: .init(opaqueIdentity: identity(3)), unit: nil, provenance: nil)
    let output = try unknownUnit ? input : MedicalScalarValueIdentityLibrary.computedTomographyHounsfieldDescriptor(provenance: nil)
    let pipeline = try ScalarValuePipeline(inputDomain: input, outputDomain: output, transform: .affine(.init(calibration)))
    return try .init(field: .init(sourceVolume: volume), coordinateSpaceIdentity: identity(4),
      convention: ras ? .rightAnteriorSuperior : .leftPosteriorSuperior, valuePipeline: pipeline)
  }
}
