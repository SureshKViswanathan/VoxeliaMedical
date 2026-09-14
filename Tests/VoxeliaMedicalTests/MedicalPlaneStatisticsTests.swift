// SPDX-License-Identifier: MIT
import Testing
import VoxeliaCore
import VoxeliaImaging
import VoxeliaMedical
import VoxeliaSpatial

@Suite("Source-bound Medical plane-region statistics", .serialized)
struct MedicalPlaneStatisticsTests {
  @Test("MPR uses the interpreted source once; prescribed area differs from counted samples")
  func reformat() throws {
    let source = try source()
    let region = try region(source)
    let plan = try plan(source, region: region)
    let result = try plan.summarize()
    let stats = try #require(result.numerical.statistics)
    #expect(stats.sampleCount == 5 && stats.minimum == -6 && stats.maximum == 6)
    #expect(abs(stats.mean) < 1e-12)
    #expect(stats.populationStandardDeviation == 4)
    #expect(result.sampling == .reconstructedPlaneCentres)
    #expect(result.outputValueDomain == source.valuePipeline.outputDomain)
    #expect(result.planIdentity == plan.contentIdentity && result.region.contentIdentity == region.contentIdentity)
    #expect(result.numerical.requestIdentity == plan.request.contentIdentity)
    let area = try region.area(standardUncertaintySquareMM: 0.25)
    #expect(abs(area.measurement.value - Double.pi * 6) < 1e-12)
    #expect(area.measurement.unit == .squareMillimeter && area.measurement.standardUncertainty == 0.25)
    #expect(area.regionIdentity == region.contentIdentity && area.calibration == .sourceDeclared)
    #expect(try source.field.volume.calibratedValue(x: 0, y: 0, z: 0) == 1998)
  }

  @Test("original frame statistics do not acquire metric evidence from display aspect or storage spacing")
  func nativeFrame() throws {
    let frame = try frame()
    let region = try MedicalPlaneRegion(source: frame, shape: shape())
    let plan = try MedicalPlaneStatisticsPlan(source: frame, region: region,
      valueDomain: frame.valuePipeline.outputDomain, budget: budget())
    let result = try plan.summarize()
    #expect(result.sampling == .originalImagePixelCentres && plan.request.interpolation == .nearest)
    #expect(result.numerical.statistics?.sampleCount == 5)
    #expect(abs(try #require(result.numerical.statistics).mean) < 1e-12)
    #expect(throws: MedicalImageFrameRefusal.metricGeometryUnavailable) { try region.area(standardUncertaintySquareMM: 0) }
    let changed = try MedicalImageFrameSource(frame: frame.frame, valuePipeline: frame.valuePipeline, displayPixelAspectRatio: 19)
    let other = try MedicalPlaneRegion(source: changed, shape: shape())
    #expect(region.contentIdentity == other.contentIdentity)
    #expect(try MedicalPlaneStatisticsPlan(source: changed, region: region,
      valueDomain: changed.valuePipeline.outputDomain, budget: budget()).summarize().numerical == result.numerical)
  }

  @Test("frame metric area keeps explicit calibration and uncertainty; full geometry is source-bound")
  func frameArea() throws {
    let frame = try frame(metric: .init(rowMillimetres: 0.75, columnMillimetres: 0.5, calibration: .referenceObjectCalibration))
    let region = try MedicalPlaneRegion(source: frame, shape: shape())
    let area = try region.area(standardUncertaintySquareMM: 0.125)
    #expect(abs(area.measurement.value - Double.pi * 0.375) < 1e-12)
    #expect(area.calibration == .referenceObjectCalibration && area.measurement.standardUncertainty == 0.125)
    #expect(throws: MedicalContractError.negativeUncertainty) { try region.area(standardUncertaintySquareMM: -1) }
    #expect(throws: MedicalContractError.nonFiniteMeasurement) { try region.area(standardUncertaintySquareMM: .nan) }
    let missing = try self.frame()
    #expect(throws: MedicalPlaneStatisticsRefusal.sourceMismatch) {
      try MedicalPlaneStatisticsPlan(source: missing, region: region,
        valueDomain: missing.valuePipeline.outputDomain, budget: budget())
    }
    let foreign = try self.frame(tag: 9)
    #expect(throws: MedicalPlaneStatisticsRefusal.sourceMismatch) {
      try MedicalPlaneStatisticsPlan(source: foreign, region: region,
        valueDomain: foreign.valuePipeline.outputDomain, budget: budget())
    }
  }

  @Test("source, coordinate space, complete convention and requested domain must match")
  func applicability() throws {
    let source = try source()
    let region = try region(source)
    #expect(throws: MedicalSegmentationRefusal.sourceMismatch) { try plan(self.source(tag: 9), region: region) }
    let space = try MedicalReformatSource(field: source.field, coordinateSpaceIdentity: identity(9),
      convention: source.convention, valuePipeline: source.valuePipeline)
    #expect(throws: MedicalSegmentationRefusal.coordinateSpaceMismatch) { try plan(space, region: region) }
    let convention = try MedicalReformatSource(field: source.field, coordinateSpaceIdentity: source.coordinateSpaceIdentity,
      convention: .rightAnteriorSuperior, valuePipeline: source.valuePipeline)
    #expect(throws: MedicalSegmentationRefusal.coordinateConventionMismatch) { try plan(convention, region: region) }
    let prescription = try prescription(source)
    #expect(throws: MedicalReformatRefusal.coordinateSpaceMismatch) {
      try MedicalPlaneRegion(source: space, prescription: prescription, shape: shape())
    }
    #expect(throws: MedicalReformatRefusal.coordinateConventionMismatch) {
      try MedicalPlaneRegion(source: convention, prescription: prescription, shape: shape())
    }
    #expect(throws: MedicalPlaneStatisticsRefusal.valueDomainMismatch) {
      try MedicalPlaneStatisticsPlan(source: source, region: region, slab: slab(), interpolation: .nearest,
        valueDomain: source.valuePipeline.inputDomain, budget: budget())
    }
    let frame = try frame()
    let frameRegion = try MedicalPlaneRegion(source: frame, shape: shape())
    #expect(throws: MedicalPlaneStatisticsRefusal.valueDomainMismatch) {
      try MedicalPlaneStatisticsPlan(source: frame, region: frameRegion,
        valueDomain: frame.valuePipeline.inputDomain, budget: budget())
    }
    #expect(throws: MedicalPlaneStatisticsRefusal.sourceMismatch) { try plan(source, region: frameRegion) }
    #expect(throws: MedicalPlaneStatisticsRefusal.sourceMismatch) {
      try MedicalPlaneStatisticsPlan(source: frame, region: region,
        valueDomain: frame.valuePipeline.outputDomain, budget: budget())
    }
  }

  @Test("slab projection is not reinterpreted as quantitative single-plane membership")
  func depth() throws {
    let source = try source()
    for mode in [MedicalReformatMode.maximumIntensity, .minimumIntensity, .averageIntensity] {
      for thickness in [0.0, 4.0] {
        #expect(throws: MedicalPlaneStatisticsRefusal.projectedDepthUnsupported) {
          try MedicalPlaneStatisticsPlan(source: source, region: region(source),
            slab: .init(mode: mode, thicknessMM: thickness, maximumSampleSpacingMM: 2, maximumSamples: 3),
            interpolation: .nearest, valueDomain: source.valuePipeline.outputDomain, budget: budget())
        }
      }
    }
  }

  @Test("exclusion, empty membership and reconstructed coverage preserve distinct meanings")
  func coverage() throws {
    let source = try source(exclusion: .init(inclusiveLowerBound: 5, upperBound: 5))
    let direct = try plan(source, region: region(source)).summarize()
    #expect(direct.numerical.selectedSampleCount == 5 && direct.numerical.unavailableSampleCount == 1)
    #expect(direct.numerical.statistics?.mean == 0 && direct.numerical.statistics?.sampleCount == 4)
    let shifted = try MedicalPlaneRegion(source: source, prescription: prescription(source, shift: 1), shape: shape())
    let result = try plan(source, region: shifted, interpolation: .linear).summarize()
    #expect(result.numerical.partiallyCoveredSampleCount == 2 && result.numerical.includedCoverage == 4)
    #expect(abs((result.numerical.statistics?.mean ?? -100) - 0.8) < 1e-12)
    #expect(try shifted.area(standardUncertaintySquareMM: 0).measurement.value == Double.pi * 6)
    let empty = try MedicalPlaneRegion(source: source, prescription: prescription(source),
      shape: .ellipse(center: .init(x: 100, y: 100), radiusColumn: 1, radiusRow: 1))
    let noSamples = try plan(source, region: empty).summarize()
    #expect(noSamples.numerical.statistics == nil && noSamples.numerical.selectedSampleCount == 0)
    #expect(noSamples.numerical.regionExtendsBeyondGrid)
    #expect(try empty.area(standardUncertaintySquareMM: 0).measurement.value > 0)
    let excluded = try self.source(exclusion: .init(inclusiveLowerBound: 1, upperBound: 9))
    let noValues = try plan(excluded, region: region(excluded)).summarize()
    #expect(noValues.numerical.statistics == nil && noValues.numerical.unavailableSampleCount == 5)
  }

  @Test("complete-grid budget precedes work even for an empty region; identities exclude successful budgets")
  func budgetAndIdentity() throws {
    let source = try source()
    let region = try region(source)
    let plan = try plan(source, region: region)
    #expect(throws: ScalarPlaneStatisticsError.budgetExceeded) {
      try MedicalPlaneStatisticsPlan(source: source, region: region, slab: slab(), interpolation: .nearest,
        valueDomain: source.valuePipeline.outputDomain, budget: .init(maximumSampleCount: 8, maximumBoundaryTestCount: 9))
    }
    #expect(throws: ScalarPlaneStatisticsError.budgetExceeded) {
      try MedicalPlaneStatisticsPlan(source: source, region: region, slab: slab(), interpolation: .nearest,
        valueDomain: source.valuePipeline.outputDomain, budget: .init(maximumSampleCount: 9, maximumBoundaryTestCount: 8))
    }
    let large = try MedicalPlaneStatisticsPlan(source: source, region: region, slab: slab(), interpolation: .nearest,
      valueDomain: source.valuePipeline.outputDomain, budget: .init(maximumSampleCount: 100, maximumBoundaryTestCount: 100))
    #expect(plan.contentIdentity == large.contentIdentity)
    for _ in 0..<100 { #expect(try plan.summarize().numerical == large.summarize().numerical) }
    #expect(try self.plan(source, region: region, interpolation: .linear).contentIdentity != plan.contentIdentity)
  }

  @Test("cancelled planning and execution publish no completed statistics")
  func cancellation() async throws {
    let source = try source()
    let region = try region(source)
    let plan = try plan(source, region: region)
    let gate = StatisticsStartGate()
    let operation = Task {
      await gate.wait()
      #expect(throws: CancellationError.self) { try self.plan(source, region: region) }
      return try plan.summarize()
    }
    operation.cancel()
    await gate.open()
    await #expect(throws: CancellationError.self) { try await operation.value }
  }

  @Test("polygon area and centre counts stay independent; unknown singleton extent refuses area")
  func polygonAndSingleton() throws {
    let source = try source()
    let polygon = try PlanarSampleRegion.polygon(.init(vertices: [
      .init(x: 0, y: 0), .init(x: 2, y: 0), .init(x: 2, y: 2), .init(x: 0, y: 2)], maximumVertexCount: 4, boundaryTolerance: 0))
    let region = try MedicalPlaneRegion(source: source, prescription: prescription(source), shape: polygon)
    let result = try MedicalPlaneStatisticsPlan(source: source, region: region, slab: slab(), interpolation: .nearest,
      valueDomain: source.valuePipeline.outputDomain, budget: .init(maximumSampleCount: 9, maximumBoundaryTestCount: 36))
      .summarize()
    #expect(result.numerical.statistics?.sampleCount == 9 && result.numerical.statistics?.mean == 0)
    #expect(try region.area(standardUncertaintySquareMM: 0).measurement.value == 24)
    #expect(region.contentIdentity != (try self.region(source)).contentIdentity)
    let singleton = try frame(rows: 1, metric: .init(rowMillimetres: 0, columnMillimetres: 1, calibration: .sourceDeclared))
    let oneRow = try MedicalPlaneRegion(source: singleton, shape: polygon)
    #expect(throws: MedicalImageFrameRefusal.singletonExtentUnknown) { try oneRow.area(standardUncertaintySquareMM: 0) }
    let numbers = try MedicalPlaneStatisticsPlan(source: singleton, region: oneRow,
      valueDomain: singleton.valuePipeline.outputDomain,
      budget: .init(maximumSampleCount: 3, maximumBoundaryTestCount: 12)).summarize()
    #expect(numbers.numerical.statistics?.sampleCount == 3)
  }

  private func shape() throws -> PlanarSampleRegion {
    try .ellipse(center: .init(x: 1, y: 1), radiusColumn: 1, radiusRow: 1)
  }
  private func budget() throws -> ScalarPlaneStatisticsBudget {
    try .init(maximumSampleCount: 9, maximumBoundaryTestCount: 9)
  }
  private func slab() throws -> MedicalSlabPrescription {
    try .init(mode: .slice, thicknessMM: 0, maximumSampleSpacingMM: 1, maximumSamples: 1)
  }
  private func prescription(_ source: MedicalReformatSource, shift: Double = 0) throws -> MedicalPlanePrescription {
    let frame = source.field.volume.geometry.frame
    return try .init(grid: .init(frame: .init(origin: .init(x: frame.origin.x + shift,
      y: frame.origin.y, z: frame.origin.z), xAxis: frame.xAxis, yAxis: frame.yAxis, zAxis: frame.zAxis),
      columns: 3, rows: 3, columnSpacing: 2, rowSpacing: 3),
      coordinateSpaceIdentity: source.coordinateSpaceIdentity, convention: source.convention)
  }
  private func region(_ source: MedicalReformatSource) throws -> MedicalPlaneRegion {
    try .init(source: source, prescription: prescription(source), shape: shape())
  }
  private func plan(_ source: MedicalReformatSource, region: MedicalPlaneRegion,
    interpolation: ScalarInterpolation = .nearest) throws -> MedicalPlaneStatisticsPlan {
    try .init(source: source, region: region, slab: slab(), interpolation: interpolation,
      valueDomain: source.valuePipeline.outputDomain, budget: budget())
  }
  private func identity(_ value: UInt8) throws -> VoxeliaOpaqueIdentity {
    try .init(domain: .init("voxelia.tests.medical-plane-statistics.v1"), canonicalPayload: [value])
  }
  private func source(tag: UInt8 = 1, exclusion: ScalarStoredValueExclusion = .none, rows: Int = 3) throws -> MedicalReformatSource {
    let geometry = try VoxelCenterGeometry(dimensions: .init(x: 3, y: rows, z: 1), origin: .init(x: -2, y: 7, z: 13),
      xDirection: .init(x: 1, y: 0, z: 0), yDirection: .init(x: 0, y: 1, z: 0), zDirection: .init(x: 0, y: 0, z: 1),
      spacing: .init(x: 2, y: 3, z: 4))
    let volume = try NativeScalarVolume(storage: .init(adopting: Array(UInt8(1)...UInt8(3 * rows)),
      budget: .init(maximumBytes: 9)), layout: .init(dimensions: geometry.dimensions,
      encoding: .unsignedInteger8, components: [.scalar]), byteOrder: .littleEndian,
      significantBits: .fullWidth(for: .unsignedInteger8), calibration: .init(slope: 999, intercept: 999),
      polarity: .lowValuesBright, geometry: geometry, sourceIdentity: identity(tag), storedValueExclusion: exclusion)
    let input = try ScalarValueDomainDescriptor(identity: .init(opaqueIdentity: identity(2)), unit: nil, provenance: nil)
    return try .init(field: .init(sourceVolume: volume), coordinateSpaceIdentity: identity(3),
      convention: .leftPosteriorSuperior, valuePipeline: .init(inputDomain: input,
        outputDomain: MedicalScalarValueIdentityLibrary.computedTomographyHounsfieldDescriptor(provenance: nil),
        transform: .affine(.init(scale: 2, offset: -10))))
  }
  private func frame(tag: UInt8 = 1, rows: Int = 3, metric: MedicalImagePixelSpacing? = nil) throws -> MedicalImageFrameSource {
    let source = try source(tag: tag, rows: rows)
    return try .init(frame: .init(identity: identity(tag), plane: .init(field: source.field, zIndex: 0)),
      valuePipeline: source.valuePipeline, displayPixelAspectRatio: 5, pixelSpacing: metric)
  }
}

private actor StatisticsStartGate {
  var opened = false
  var continuation: CheckedContinuation<Void, Never>?
  func wait() async {
    if opened { return }
    await withCheckedContinuation { continuation = $0 }
  }
  func open() {
    opened = true
    continuation?.resume()
    continuation = nil
  }
}
