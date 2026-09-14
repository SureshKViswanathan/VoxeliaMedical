// SPDX-License-Identifier: MIT
import Testing
import VoxeliaCore
import VoxeliaImaging
import VoxeliaMedical
import VoxeliaSpatial
import VoxeliaStorage

@MainActor
@Suite("Medical source-bound centerline extraction")
struct MedicalCenterlineExtractionTests {
  @Test("anisotropic reflected straight tubes retain source centres and physical length")
  func straightTube() throws {
    for reflected in [false, true] {
      let source = try source(size: .init(7, 7, 10), spacing: .init(2, 3, 4), reflected: reflected)
      let segment = try segment(source) { abs($0 % 7 - 3) <= 2 && abs(($0 / 7) % 7 - 3) <= 2 }
      let intent = try intent(source, start: .init(3, 3, 0), end: .init(3, 3, 9))
      let plan = try MedicalCenterlineExtractionPlan(source: source, segment: segment, intent: intent, budget: budget())
      let result = try plan.extract()
      #expect(result.locations.count == 10 && result.centerline.path.length == 36)
      #expect(result.weightedCost == 36)
      #expect(result.centerline.sourceFieldIdentity == source.field.fieldIdentity)
      #expect(result.centerline.coordinateSpaceIdentity == source.coordinateSpaceIdentity)
      #expect(result.segmentIdentity == segment.contentIdentity)
      #expect(result.startVoxel == .init(x: 3, y: 3, z: 0) && result.endVoxel == .init(x: 3, y: 3, z: 9))
      for z in 0..<10 {
        #expect(result.locations[z].position == (try .init(x: reflected ? -6 : 6, y: 9, z: Double(z * 4))))
      }
    }
  }

  @Test("weighted graph cost is distinct from length and picked endpoints remain in provenance")
  func provenanceAndCost() throws {
    let source = try source()
    let segment = try segment(source) { $0 > 0 }
    let original = try intent(source, start: .init(1.1, 0, 0), end: .init(4, 0, 0))
    let shifted = try intent(source, start: .init(1.2, 0, 0), end: .init(4, 0, 0))
    let a = try MedicalCenterlineExtractionPlan(source: source, segment: segment, intent: original, budget: budget()).extract()
    let b = try MedicalCenterlineExtractionPlan(source: source, segment: segment, intent: shifted, budget: budget()).extract()
    #expect(a.centerline.path.length == 3 && a.weightedCost == 6)
    #expect(a.centerline == b.centerline && a.weightedPathIdentity == b.weightedPathIdentity)
    #expect(a.contentIdentity != b.contentIdentity)
    #expect(a.intent.start == original.start && a.locations[0].position != original.start.position)
  }

  @Test("exact world seed admission rejects below-midpoint background and same selected voxel")
  func seeds() throws {
    let source = try source(spacing: .init(3, 1, 1), origin: .init(x: -1, y: 0, z: 0))
    let segment = try segment(source) { $0 > 0 }
    let end = try location(source, index: .init(4, 0, 0))
    let below = try location(source, point: .init(x: Double(0.5).nextDown, y: 0, z: 0))
    let exact = try location(source, point: .init(x: 0.5, y: 0, z: 0))
    #expect(throws: MedicalCenterlineExtractionRefusal.excludedSeed) {
      try MedicalCenterlineExtractionPlan(source: source, segment: segment,
        intent: .init(start: below, end: end, connectivity: .faces, distancePreference: 4), budget: budget())
    }
    let plan = try MedicalCenterlineExtractionPlan(source: source, segment: segment,
      intent: .init(start: exact, end: end, connectivity: .faces, distancePreference: 4), budget: budget())
    #expect(plan.startVoxel == .init(x: 1, y: 0, z: 0))
    #expect(throws: MedicalCenterlineExtractionRefusal.coincidentSeeds) {
      try MedicalCenterlineExtractionPlan(source: source, segment: segment,
        intent: self.intent(source, start: .init(1.1, 0, 0), end: .init(1.2, 0, 0)), budget: budget())
    }
    #expect(throws: WeightedVoxelPathRefusal.invalidPreference) {
      try MedicalCenterlineExtractionIntent(start: exact, end: end, connectivity: .full, distancePreference: .nan)
    }
  }

  @Test("unassessed voxels are not walls; full assessment permits extraction and full membership refuses")
  func assessment() throws {
    let source = try source()
    let intent = try intent(source, start: .init(1, 0, 0), end: .init(4, 0, 0))
    let partial = try segment(source, coverage: .assessedVoxels(mask(source) { $0 > 0 })) { $0 > 0 }
    #expect(throws: MedicalCenterlineExtractionRefusal.incompleteAssessment) {
      try MedicalCenterlineExtractionPlan(source: source, segment: partial, intent: intent, budget: budget())
    }
    let complete = try segment(source, coverage: .assessedVoxels(mask(source) { _ in true })) { $0 > 0 }
    #expect(try MedicalCenterlineExtractionPlan(source: source, segment: complete, intent: intent,
      budget: budget()).extract().locations.count == 4)
    let full = try segment(source) { _ in true }
    #expect(throws: BinaryMaskDistanceRefusal.noBackground) {
      try MedicalCenterlineExtractionPlan(source: source, segment: full, intent: intent, budget: budget())
    }
    let disconnected = try segment(source) { $0 == 1 || $0 == 4 }
    let plan = try MedicalCenterlineExtractionPlan(source: source, segment: disconnected, intent: intent, budget: budget())
    #expect(throws: WeightedVoxelPathRefusal.noPath) { try plan.extract() }
  }

  @Test("foreign source, coordinate space and convention fail applicability")
  func applicability() throws {
    let source = try source()
    let segment = try segment(source) { $0 > 0 }
    let intent = try intent(source, start: .init(1, 0, 0), end: .init(4, 0, 0))
    let foreign = try self.source(tag: 9)
    #expect(throws: MedicalSegmentationRefusal.sourceMismatch) {
      try MedicalCenterlineExtractionPlan(source: foreign, segment: segment, intent: intent, budget: budget())
    }
    let space = try MedicalReformatSource(field: source.field, coordinateSpaceIdentity: identity(9),
      convention: source.convention, valuePipeline: source.valuePipeline)
    #expect(throws: MedicalSegmentationRefusal.coordinateSpaceMismatch) {
      try MedicalCenterlineExtractionPlan(source: space, segment: segment, intent: intent, budget: budget())
    }
    let convention = try MedicalReformatSource(field: source.field, coordinateSpaceIdentity: source.coordinateSpaceIdentity,
      convention: .rightAnteriorSuperior, valuePipeline: source.valuePipeline)
    #expect(throws: MedicalSegmentationRefusal.coordinateConventionMismatch) {
      try MedicalCenterlineExtractionPlan(source: convention, segment: segment, intent: intent, budget: budget())
    }
    let foreignIntent = try self.intent(foreign, start: .init(1, 0, 0), end: .init(4, 0, 0))
    #expect(throws: MedicalImageGeometryRefusal.sourceMismatch) {
      try MedicalCenterlineExtractionPlan(source: source, segment: segment, intent: foreignIntent, budget: budget())
    }
  }

  @Test("combined peak payload is admitted before execution and does not change result identity")
  func payloadAndRepeats() throws {
    let source = try source()
    let segment = try segment(source) { $0 > 0 }
    let intent = try intent(source, start: .init(1, 0, 0), end: .init(4, 0, 0))
    let plan = try MedicalCenterlineExtractionPlan(source: source, segment: segment, intent: intent, budget: budget())
    let peak = plan.footprint.peakArrayPayloadBytes
    #expect(peak == max(plan.footprint.distancePhaseBytes, max(plan.footprint.pathPhaseBytes, plan.footprint.conversionPhaseBytes)))
    #expect(throws: MedicalCenterlineExtractionRefusal.payloadLimitExceeded) {
      try MedicalCenterlineExtractionPlan(source: source, segment: segment, intent: intent, budget: budget(peak: peak - 1))
    }
    let exact = try MedicalCenterlineExtractionPlan(source: source, segment: segment, intent: intent, budget: budget(peak: peak))
    #expect(exact.contentIdentity == plan.contentIdentity)
    let first = try exact.extract()
    for _ in 0..<100 { #expect(try plan.extract().contentIdentity == first.contentIdentity) }
    let short = try MedicalCenterlineExtractionPlan(source: source, segment: segment, intent: intent, budget: budget(pathCount: 3))
    #expect(throws: WeightedVoxelPathRefusal.pathLimitExceeded) { try short.extract() }
    #expect(throws: MedicalCenterlineExtractionRefusal.invalidBudget) { try budget(pathCount: 1) }
    #expect(throws: MedicalCenterlineExtractionRefusal.invalidBudget) { try budget(peak: 0) }
  }

  @Test("cancelled planning and execution publish no suggestion")
  func cancellation() async throws {
    let source = try source()
    let segment = try segment(source) { $0 > 0 }
    let intent = try intent(source, start: .init(1, 0, 0), end: .init(4, 0, 0))
    let plan = try MedicalCenterlineExtractionPlan(source: source, segment: segment, intent: intent, budget: budget())
    let planning = Task { try MedicalCenterlineExtractionPlan(source: source, segment: segment, intent: intent, budget: budget()) }
    planning.cancel()
    await #expect(throws: CancellationError.self) { try await planning.value }
    let extraction = Task { try plan.extract() }
    extraction.cancel()
    await #expect(throws: CancellationError.self) { try await extraction.value }
  }

  private func budget(peak: Int = 100_000_000, pathCount: Int = 4096) throws -> MedicalCenterlineExtractionBudget {
    try .init(distance: .init(maximumVoxelCount: 1_000_000, maximumOutputBytes: 16_000_000,
      maximumWorkingBytes: 1_000_000, maximumPredicateCount: 100_000_000),
      path: .init(maximumVoxelCount: 1_000_000, maximumOutputBytes: 1_000_000, maximumWorkingBytes: 32_000_000,
        maximumFrontierCount: 1_000_000, maximumPathCount: pathCount, maximumNeighborCount: 26_000_000,
        maximumHeapComparisonCount: 2_000_000_000), maximumArrayPayloadBytes: peak)
  }

  private func intent(_ source: MedicalReformatSource, start: SIMD3<Double>, end: SIMD3<Double>) throws
    -> MedicalCenterlineExtractionIntent {
    try .init(start: location(source, index: start), end: location(source, index: end),
      connectivity: .faces, distancePreference: 4)
  }

  private func location(_ source: MedicalReformatSource, index: SIMD3<Double>) throws -> MedicalImageLocation {
    let geometry = source.field.volume.geometry, frame = geometry.frame
    return try location(source, point: .init(
      x: frame.origin.x + frame.xAxis.x * index.x * geometry.spacing.x,
      y: frame.origin.y + index.y * geometry.spacing.y,
      z: frame.origin.z + index.z * geometry.spacing.z))
  }

  private func location(_ source: MedicalReformatSource, point: FinitePoint3D) throws -> MedicalImageLocation {
    let frame = source.field.volume.geometry.frame
    let grid = try ScalarSamplingGrid(frame: .init(origin: point, xAxis: frame.xAxis, yAxis: frame.yAxis, zAxis: frame.zAxis),
      columns: 1, rows: 1, columnSpacing: 1, rowSpacing: 1)
    return try MedicalImageGeometry(source: source).centerPlaneLocation(at: .init(x: 0, y: 0),
      in: .init(grid: grid, coordinateSpaceIdentity: source.coordinateSpaceIdentity, convention: source.convention))
  }

  private func segment(_ source: MedicalReformatSource, coverage: MedicalSegmentationCoverage = .completeSource,
    selected: (Int) -> Bool) throws -> MedicalBinarySegment {
    try .init(identifier: .init("segment.synthetic-tube"), reference: .init(source: source), source: source,
      mask: mask(source, selected: selected), coverage: coverage, provenanceIdentity: identity(5), maximumValidationBytes: 1_000_000)
  }

  private func mask(_ source: MedicalReformatSource, selected: (Int) -> Bool) throws -> BinaryVoxelMask {
    let geometry = source.field.volume.geometry
    var bits = [UInt8](repeating: 0, count: BinaryVoxelMask.packedByteCount(for: geometry.dimensions))
    for index in 0..<geometry.dimensions.voxelCount where selected(index) { bits[index / 8] |= UInt8(1) << (index % 8) }
    return try .init(packedBits: .init(adopting: bits, budget: .init(maximumBytes: bits.count)), geometry: geometry,
      sourceIdentity: identity(4))
  }

  private func identity(_ tag: UInt8) throws -> VoxeliaOpaqueIdentity {
    try .init(domain: .init("voxelia.validation.medical-extraction"), canonicalPayload: [tag])
  }

  private func source(size: SIMD3<Int> = .init(5, 1, 1), spacing: SIMD3<Double> = .init(1, 1, 1),
    reflected: Bool = false, origin: FinitePoint3D? = nil, tag: UInt8 = 1) throws -> MedicalReformatSource {
    let dimensions = try VolumeDimensions(x: size.x, y: size.y, z: size.z)
    let bytes = [UInt8](repeating: 42, count: dimensions.voxelCount)
    let volume = try NativeScalarVolume(storage: .init(adopting: bytes, budget: .init(maximumBytes: bytes.count)),
      layout: .init(dimensions: dimensions, encoding: .unsignedInteger8, components: [.scalar]), byteOrder: .littleEndian,
      significantBits: .fullWidth(for: .unsignedInteger8), calibration: .identity, polarity: .lowValuesDark,
      geometry: .init(dimensions: dimensions, origin: origin ?? .init(x: 0, y: 0, z: 0),
        xDirection: .init(x: reflected ? -1 : 1, y: 0, z: 0), yDirection: .init(x: 0, y: 1, z: 0),
        zDirection: .init(x: 0, y: 0, z: 1), spacing: .init(x: spacing.x, y: spacing.y, z: spacing.z)), sourceIdentity: identity(tag))
    let domain = try ScalarValueDomainDescriptor(identity: .init(opaqueIdentity: identity(3)), unit: nil, provenance: nil)
    return try .init(field: .init(sourceVolume: volume), coordinateSpaceIdentity: identity(2), convention: .leftPosteriorSuperior,
      valuePipeline: .init(inputDomain: domain, outputDomain: domain, transform: .identity))
  }
}
