// SPDX-License-Identifier: MIT
import Testing
import VoxeliaCore
import VoxeliaImaging
import VoxeliaMedical
import VoxeliaSpatial

@Suite("Source-bound Medical ray profiles", .serialized)
struct MedicalRayProfileTests {
  @Test("source pipeline and exact prescribed depth produce calibrated samples and source-bound extrema")
  func samplesAndExtrema() throws {
    let source = try source()
    for (mode, expectedIndex, expectedValue, expectedZ) in [
      (MedicalReformatMode.maximumIntensity, 0, 80.0, 7.0), (.minimumIntensity, 4, 40, 15)
    ] {
      let plan = try plan(source, mode: mode)
      let result = try plan.profile()
      #expect(result.numerical.samples.map { $0?.value } == [80, 70, 60, 50, 40])
      #expect(result.outputValueDomain == source.valuePipeline.outputDomain)
      #expect(result.numerical.sourceFieldIdentity == source.field.fieldIdentity)
      #expect(result.planIdentity == plan.contentIdentity && result.numerical.requestIdentity == plan.request.contentIdentity)
      let extremum = try result.extremum()
      #expect(extremum.depthIndex == expectedIndex && extremum.value == expectedValue && extremum.coverage == 1)
      #expect(extremum.outputValueDomain == source.valuePipeline.outputDomain)
      #expect(try extremum.location.position == .init(x: -3, y: 5, z: expectedZ))
      #expect(extremum.offsetMM == expectedZ - 11)
      #expect(extremum.location.sourceFieldIdentity == source.field.fieldIdentity)
      #expect(extremum.location.coordinateSpaceIdentity == source.coordinateSpaceIdentity)
      #expect(extremum.location.convention == source.convention)
      #expect(extremum.profileIdentity == result.numerical.contentIdentity && extremum.planIdentity == plan.contentIdentity)
      #expect(result.slab == plan.slab && result.prescription == plan.prescription)
      // Source's separate calibration is deliberately incompatible with the interpreted pipeline.
      #expect(try source.field.volume.calibratedValue(x: 0, y: 0, z: 0) == 10989)
    }
  }

  @Test("partial interpolation and excluded depths remain explicit; first extrema do not move the source slab")
  func exclusions() throws {
    let source = try source(exclusion: .init(inclusiveLowerBound: 20, upperBound: 20))
    let plan = try plan(source, mode: .minimumIntensity)
    let result = try plan.profile()
    #expect(result.numerical.samples.map { $0?.value } == [80, 80, nil, 40, 40])
    #expect(result.numerical.samples.map { $0?.coverage } == [1, 0.5, nil, 0.5, 1])
    #expect(result.numerical.unavailableSampleCount == 1 && result.numerical.partiallyCoveredSampleCount == 2)
    let extremum = try result.extremum()
    #expect(extremum.depthIndex == 3 && extremum.offsetMM == 2 && extremum.coverage == 0.5)
    #expect(extremum.location.position.z == 13)
    #expect(result.prescription.grid.frame.origin.z == 11 && result.slab.thicknessMM == 8)
    let entirelyExcluded = try self.source(exclusion: .init(inclusiveLowerBound: 10, upperBound: 30))
    let empty = try self.plan(entirelyExcluded).profile()
    #expect(empty.numerical.statistics == nil && empty.numerical.unavailableSampleCount == 5)
    #expect(throws: MedicalRayProfileRefusal.noIncludedSamples) { try empty.extremum() }
    let outside = try self.plan(source, shift: 40).profile()
    #expect(outside.numerical.samples == [nil, nil, nil, nil, nil])
    #expect(throws: MedicalRayProfileRefusal.noIncludedSamples) { try outside.extremum() }
  }

  @Test("slice requests refuse and average profiles cannot invent one source depth")
  func applicability() throws {
    let source = try source()
    #expect(throws: MedicalRayProfileRefusal.projectionRequired) {
      try MedicalRayProfilePlan(source: source, prescription: prescription(source),
        slab: .init(mode: .slice, thicknessMM: 0, maximumSampleSpacingMM: 1, maximumSamples: 1),
        column: 0, row: 0, interpolation: .linear, budget: budget())
    }
    let average = try plan(source, mode: .averageIntensity).profile()
    #expect(average.numerical.statistics?.mean == 60 && average.numerical.statistics?.sampleCount == 5)
    #expect(throws: MedicalRayProfileRefusal.meanHasNoUniqueExtremum) { try average.extremum() }
    let thin = try MedicalRayProfilePlan(source: source, prescription: prescription(source),
      slab: .init(mode: .maximumIntensity, thicknessMM: 0, maximumSampleSpacingMM: 1, maximumSamples: 1),
      column: 0, row: 0, interpolation: .nearest, budget: budget()).profile()
    #expect(thin.numerical.samples.count == 1 && thin.numerical.samples[0]?.value == 60)
    #expect(try thin.extremum().offsetMM == 0)
  }

  @Test("Medical source space and full convention must match; unknown units stay unknown")
  func sourceMeaning() throws {
    let source = try source()
    let original = try prescription(source)
    let wrongSpace = MedicalPlanePrescription(grid: original.grid, coordinateSpaceIdentity: try identity(99),
      convention: original.convention)
    #expect(throws: MedicalReformatRefusal.coordinateSpaceMismatch) {
      try MedicalRayProfilePlan(source: source, prescription: wrongSpace, slab: slab(.maximumIntensity),
        column: 0, row: 0, interpolation: .linear, budget: budget())
    }
    let wrongConvention = try MedicalPlanePrescription(grid: original.grid, coordinateSpaceIdentity: original.coordinateSpaceIdentity,
      convention: .rightAnteriorSuperior)
    #expect(throws: MedicalReformatRefusal.coordinateConventionMismatch) {
      try MedicalRayProfilePlan(source: source, prescription: wrongConvention, slab: slab(.maximumIntensity),
        column: 0, row: 0, interpolation: .linear, budget: budget())
    }
    let unknown = try self.source(knownUnit: false)
    let profile = try plan(unknown).profile()
    #expect(profile.outputValueDomain == unknown.valuePipeline.outputDomain && profile.outputValueDomain.unit == nil)
    #expect(try profile.extremum().outputValueDomain == unknown.valuePipeline.outputDomain)
    #expect(try profile.outputValueDomain.identity != MedicalScalarValueIdentityLibrary.computedTomographyHounsfieldDomain)
    #expect(profile.numerical.samples.map { $0?.value } == [80, 70, 60, 50, 40])
  }

  @Test("extremum location reuses linked-plane navigation and refuses a foreign source")
  func navigation() throws {
    let source = try source()
    let result = try plan(source, mode: .minimumIntensity).profile()
    let location = try result.extremum().location
    let geometry = try MedicalImageGeometry(source: source)
    let projected = try geometry.project(location, onto: result.prescription)
    #expect(projected.pixel == .zero)
    let stack = try MedicalReferencePlaneStack(source: source, orientation: .axial,
      sampling: .init(maximumInPlaneSpacingMM: 2, maximumThroughPlaneSpacingMM: 4,
        maximumColumns: 20, maximumRows: 20, maximumPlanes: 20))
    let index = try geometry.nearestPlaneIndex(to: location, in: stack)
    #expect(index == stack.geometry.planeCount - 1)
    let foreign = try MedicalImageGeometry(source: self.source(tag: 9))
    #expect(throws: MedicalImageGeometryRefusal.sourceMismatch) { try foreign.project(location, onto: result.prescription) }
  }

  @Test("profile keeps shared projection sampling while descriptive mean stays distinct from AIP")
  func projectionAgreement() throws {
    let source = try source(exclusion: .init(inclusiveLowerBound: 20, upperBound: 20))
    let prescription = try prescription(source, shift: 2)
    let slab = try MedicalSlabPrescription(mode: .averageIntensity, thicknessMM: 8, maximumSampleSpacingMM: 4, maximumSamples: 3)
    let ray = try MedicalRayProfilePlan(source: source, prescription: prescription, slab: slab,
      column: 0, row: 0, interpolation: .linear, budget: budget())
    let profile = try ray.profile()
    #expect(profile.numerical.samples.map { $0?.value } == [80, 40, 40])
    #expect(profile.numerical.samples.map { $0?.coverage } == [0.5, 0.5, 1])
    let reformat = try MedicalReformatPlan(source: source, prescription: prescription, slab: slab, interpolation: .linear)
    let projection = try ScalarGridSampling.execute(reformat.request, budget: budget())
    #expect(projection.samples[0]?.value == 50)
    #expect(abs(try #require(profile.numerical.statistics?.mean) - 160.0 / 3) < 1e-12)
    #expect(ray.request.grid == reformat.request.grid && ray.request.depth == reformat.request.depth)
    #expect(ray.request.interpolation == reformat.request.interpolation)
  }

  @Test("planning preflights the full ray and successful budgets do not alter identities")
  func budgetsAndIdentities() throws {
    let source = try source()
    let plan = try plan(source)
    let result = try plan.profile()
    let bytes = 5 * MemoryLayout<ScalarSample?>.stride
    for (outputBytes, count, field, required, maximum) in [
      (bytes - 1, 5, ScalarSamplingBudgetField.outputBytes, bytes, bytes - 1),
      (bytes, 4, .sampleCount, 5, 4)
    ] {
      #expect(throws: ImagingContractError.samplingBudgetExceeded(field: field, required: required, maximum: maximum)) {
        try MedicalRayProfilePlan(source: source, prescription: prescription(source), slab: slab(.maximumIntensity),
          column: 0, row: 0, interpolation: .linear,
          budget: .init(maximumOutputBytes: outputBytes, maximumSampleCount: count))
      }
    }
    let larger = try MedicalRayProfilePlan(source: source, prescription: prescription(source), slab: slab(.maximumIntensity),
      column: 0, row: 0, interpolation: .linear, budget: .init(maximumOutputBytes: 10000, maximumSampleCount: 1000))
    #expect(larger.contentIdentity == plan.contentIdentity)
    for _ in 0..<100 { #expect(try larger.profile().numerical == result.numerical) }
    #expect(try self.plan(source, mode: .minimumIntensity).contentIdentity != plan.contentIdentity)
    #expect(try self.plan(source, shift: 1).contentIdentity != plan.contentIdentity)
    #expect(try self.plan(self.source(tag: 2)).contentIdentity != plan.contentIdentity)
    #expect(try self.plan(self.source(knownUnit: false)).contentIdentity != plan.contentIdentity)
  }

  @Test("cancelled planning and execution publish no profile or location")
  func cancellation() async throws {
    let source = try source()
    let plan = try plan(source)
    let gate = MedicalRayStartGate()
    let task = Task {
      await gate.wait()
      #expect(throws: CancellationError.self) { try self.plan(source) }
      return try plan.profile()
    }
    task.cancel()
    await gate.open()
    await #expect(throws: CancellationError.self) { try await task.value }
  }

  private func budget() throws -> ScalarGridSamplingBudget {
    try .init(maximumOutputBytes: 4096, maximumSampleCount: 100)
  }
  private func slab(_ mode: MedicalReformatMode) throws -> MedicalSlabPrescription {
    try .init(mode: mode, thicknessMM: 8, maximumSampleSpacingMM: 2, maximumSamples: 5)
  }
  private func prescription(_ source: MedicalReformatSource, shift: Double = 0) throws -> MedicalPlanePrescription {
    try .radiological(.axial, firstCenter: .init(x: -3, y: 5, z: 11 + shift), columns: 1, rows: 1,
      columnSpacingMM: 2, rowSpacingMM: 3, coordinateSpaceIdentity: source.coordinateSpaceIdentity, convention: source.convention)
  }
  private func plan(_ source: MedicalReformatSource, mode: MedicalReformatMode = .maximumIntensity,
    shift: Double = 0) throws -> MedicalRayProfilePlan {
    try .init(source: source, prescription: prescription(source, shift: shift), slab: slab(mode),
      column: 0, row: 0, interpolation: .linear, budget: budget())
  }
  private func identity(_ value: UInt8) throws -> VoxeliaOpaqueIdentity {
    try .init(domain: .init("voxelia.tests.medical-ray-profile.v1"), canonicalPayload: [value])
  }
  private func source(tag: UInt8 = 1, knownUnit: Bool = true,
    exclusion: ScalarStoredValueExclusion = .none) throws -> MedicalReformatSource {
    let geometry = try VoxelCenterGeometry(dimensions: .init(x: 1, y: 1, z: 3), origin: .init(x: -3, y: 5, z: 7),
      xDirection: .init(x: 1, y: 0, z: 0), yDirection: .init(x: 0, y: 1, z: 0), zDirection: .init(x: 0, y: 0, z: 1),
      spacing: .init(x: 2, y: 3, z: 4))
    let volume = try NativeScalarVolume(storage: .init(adopting: [UInt8(10), 20, 30], budget: .init(maximumBytes: 3)),
      layout: .init(dimensions: geometry.dimensions, encoding: .unsignedInteger8, components: [.scalar]),
      byteOrder: .littleEndian, significantBits: .fullWidth(for: .unsignedInteger8),
      calibration: .init(slope: 999, intercept: 999), polarity: .lowValuesBright, geometry: geometry,
      sourceIdentity: identity(tag), storedValueExclusion: exclusion)
    let input = try ScalarValueDomainDescriptor(identity: .init(opaqueIdentity: identity(20)), unit: nil, provenance: nil)
    let output = try knownUnit ? MedicalScalarValueIdentityLibrary.computedTomographyHounsfieldDescriptor(provenance: nil) : input
    return try .init(field: .init(sourceVolume: volume), coordinateSpaceIdentity: identity(30),
      convention: .leftPosteriorSuperior, valuePipeline: .init(inputDomain: input, outputDomain: output,
        transform: .affine(.init(scale: -2, offset: 100))))
  }
}

private actor MedicalRayStartGate {
  private var ready = false
  private var waiter: CheckedContinuation<Void, Never>?
  func wait() async {
    if ready { return }
    await withCheckedContinuation { waiter = $0 }
  }
  func open() { ready = true; waiter?.resume(); waiter = nil }
}
