// SPDX-License-Identifier: MIT

import Testing
import VoxeliaCore
import VoxeliaImaging
import VoxeliaMedical
import VoxeliaRendering
import VoxeliaSpatial
import VoxeliaStorage

@Suite("Exact source-bound fractional segmentation")
struct MedicalFractionalSegmentationTests {
  @Test("Both meanings preserve nonendpoint values and independent assessment")
  func exactValues() throws {
    let source = try source()
    let volume = try volume([0, 37, 80])
    for meaning in [MedicalFractionalSegmentationMeaning.probability, .occupancy] {
      let segment = try segment(source: source, volume: volume, meaning: meaning)
      for (x, expected) in [(0.0, 0), (0.5, 37), (1.0, 37)] {
        let sample = try segment.sample(atWorldPoint: .init(x: x, y: 0, z: 0), reference: segment.reference)
        guard case let .assessed(value) = sample else {
          Issue.record("assessed exact value missing"); continue
        }
        #expect(value.numerator == expected && value.maximum == 100 && value.meaning == meaning)
      }
      #expect(try segment.sample(atWorldPoint: .init(x: 2, y: 0, z: 0),
        reference: segment.reference) == .unassessed)
      #expect(try segment.sample(atWorldPoint: .init(x: 3, y: 0, z: 0),
        reference: segment.reference) == .outsideSource)
      #expect(segment.assessedVoxelCount == 2 && segment.retainedPayloadBytes == 4)
      #expect(segment.numerators == volume)
    }
  }

  @Test("Meaning, maximum, values and assessment bind identity; ceilings do not")
  func identities() throws {
    let source = try source()
    let volume = try volume([0, 37, 80])
    let original = try segment(source: source, volume: volume)
    let repeated = try segment(source: source, volume: volume, retained: 20, work: 20)
    #expect(original.contentIdentity == repeated.contentIdentity)
    let changed = [
      try segment(source: source, volume: volume, meaning: .occupancy),
      try segment(source: source, volume: volume, maximum: 200),
      try segment(source: source, volume: self.volume([0, 38, 80])),
      try segment(source: source, volume: volume, bits: 7),
    ]
    for candidate in changed { #expect(original.contentIdentity != candidate.contentIdentity) }
    let empty = try segment(source: source, volume: volume, bits: 0)
    #expect(empty.assessedVoxelCount == 0)
    #expect(try empty.sample(atWorldPoint: .init(x: 0, y: 0, z: 0),
      reference: empty.reference) == .unassessed)
  }

  @Test("Source, coordinates, representation, range and budgets refuse")
  func refusals() throws {
    let source = try source()
    let volume = try volume([0, 37, 80])
    let reference = MedicalSegmentationReference(source: source)
    let badReferences = [
      MedicalSegmentationReference(source: try self.source(tag: 9)),
      MedicalSegmentationReference(sourceFieldIdentity: reference.sourceFieldIdentity,
        coordinateSpaceIdentity: try identity(9), convention: reference.convention),
      MedicalSegmentationReference(sourceFieldIdentity: reference.sourceFieldIdentity,
        coordinateSpaceIdentity: reference.coordinateSpaceIdentity, convention: try .rightAnteriorSuperior),
    ]
    for bad in badReferences {
      #expect(throws: (any Error).self) { try segment(source: source, volume: volume, reference: bad) }
      let admitted = try segment(source: source, volume: volume)
      #expect(throws: (any Error).self) {
        try admitted.sample(atWorldPoint: .init(x: 0, y: 0, z: 0), reference: bad)
      }
    }
    for maximum: UInt16 in [0, 256, 36] {
      #expect(throws: (any Error).self) { try segment(source: source, volume: volume, maximum: maximum) }
    }
    #expect(throws: MedicalFractionalSegmentationRefusal.retainedPayloadLimitExceeded) {
      try segment(source: source, volume: volume, retained: 3)
    }
    #expect(throws: ScalarVolumeStatisticsError.budgetExceeded) {
      try segment(source: source, volume: volume, work: 2)
    }
    #expect(throws: MedicalSegmentationRefusal.invalidLimits) {
      try segment(source: source, volume: volume, work: -1)
    }
    #expect(throws: MedicalFractionalSegmentationRefusal.unsupportedNumeratorRepresentation) {
      try segment(source: source, volume: self.volume([0, 1, 2], calibration: .init(slope: 2, intercept: 0)))
    }
    #expect(throws: MedicalSegmentationRefusal.geometryMismatch) {
      try segment(source: source, volume: self.volume([0, 1, 2], origin: 1))
    }
  }

  @Test("Complete assessment preserves the full numerator range and edge support")
  func completeCoverage() throws {
    let source = try source()
    let segment = try MedicalFractionalSegment(identifier: .init("segment.complete"),
      reference: .init(source: source), source: source, numerators: volume([0, 128, 255]),
      coverage: .completeSource, meaning: .occupancy, maximum: 255,
      provenanceIdentity: identity(6), maximumRetainedPayloadBytes: 3, maximumValidationVoxels: 3)
    #expect(segment.assessedVoxelCount == 3 && segment.retainedPayloadBytes == 3)
    let sample = try segment.sample(atWorldPoint: .init(x: 2.5, y: 0, z: 0), reference: segment.reference)
    guard case let .assessed(value) = sample else {
      Issue.record("complete coverage lost edge value"); return
    }
    #expect(value.numerator == 255 && value.maximum == 255)
  }

  @Test("Cancellation precedes admission")
  func cancellation() async throws {
    let source = try source()
    let volume = try volume([0, 37, 80])
    let cancelled = await Task {
      unsafe withUnsafeCurrentTask { unsafe $0?.cancel() }
      do { _ = try segment(source: source, volume: volume); return false }
      catch is CancellationError { return true }
      catch { return false }
    }.value
    #expect(cancelled)
  }

  private func segment(source: MedicalReformatSource, volume: NativeScalarVolume,
    meaning: MedicalFractionalSegmentationMeaning = .probability, maximum: UInt16 = 100,
    bits: UInt8 = 3, retained: Int = 4, work: Int = 3,
    reference: MedicalSegmentationReference? = nil,
    name: String = "segment.fractional") throws -> MedicalFractionalSegment {
    let mask = try BinaryVoxelMask(packedBits: .init(adopting: [bits], budget: .init(maximumBytes: 1)),
      geometry: source.field.volume.geometry, sourceIdentity: identity(5))
    return try .init(identifier: .init(name), reference: reference ?? .init(source: source),
      source: source, numerators: volume, coverage: .assessedVoxels(mask), meaning: meaning,
      maximum: maximum, provenanceIdentity: identity(6),
      maximumRetainedPayloadBytes: retained, maximumValidationVoxels: work)
  }

  @Test("Independent overlapping fractions retain deterministic bounded set identity")
  func multipleSegments() throws {
    let source = try source()
    let first = try segment(source: source, volume: volume([0, 37, 80]), name: "segment.a")
    let second = try segment(source: source, volume: volume([10, 70, 0]), meaning: .occupancy,
      maximum: 200, bits: 7, name: "segment.b")
    let forward = try MedicalFractionalSegmentation(source: source, segments: [first, second],
      maximumSegments: 2, maximumRetainedPayloadBytes: 8)
    let reverse = try MedicalFractionalSegmentation(source: source, segments: [second, first],
      maximumSegments: 3, maximumRetainedPayloadBytes: 12)
    #expect(forward.contentIdentity == reverse.contentIdentity)
    #expect(forward.retainedPayloadBytes == 8)
    #expect(forward.segments.map(\.identifier.rawValue) == ["segment.a", "segment.b"])
    for (index, numerator) in [(0, 37), (1, 70)] {
      let sample = try forward.segments[index].sample(atWorldPoint: .init(x: 1, y: 0, z: 0),
        reference: forward.reference)
      guard case let .assessed(value) = sample else { Issue.record("overlap lost"); continue }
      #expect(value.numerator == numerator)
    }
    #expect(throws: MedicalSegmentationRefusal.duplicateSegmentIdentifier) {
      try MedicalFractionalSegmentation(source: source, segments: [first, first],
        maximumSegments: 2, maximumRetainedPayloadBytes: 8)
    }
    #expect(throws: MedicalSegmentationRefusal.segmentLimitExceeded) {
      try MedicalFractionalSegmentation(source: source, segments: [first, second],
        maximumSegments: 1, maximumRetainedPayloadBytes: 8)
    }
    #expect(throws: MedicalFractionalSegmentationRefusal.retainedPayloadLimitExceeded) {
      try MedicalFractionalSegmentation(source: source, segments: [first, second],
        maximumSegments: 2, maximumRetainedPayloadBytes: 7)
    }
    #expect(throws: MedicalSegmentationRefusal.sourceMismatch) {
      try MedicalFractionalSegmentation(source: self.source(tag: 9), segments: [first],
        maximumSegments: 1, maximumRetainedPayloadBytes: 4)
    }
    let empty = try MedicalFractionalSegmentation(source: source, segments: [],
      maximumSegments: 0, maximumRetainedPayloadBytes: 0)
    #expect(empty.segments.isEmpty && empty.retainedPayloadBytes == 0)
    #expect(empty.contentIdentity != forward.contentIdentity)
  }

  private func identity(_ tag: UInt8) throws -> VoxeliaOpaqueIdentity {
    try .init(domain: .init("voxelia.test.fractional-medical.v1"), canonicalPayload: [tag])
  }

  @Test("Reference-plane planning preserves exact values and gates unknown samples")
  func referencePlane() throws {
    let source = try source()
    let segment = try segment(source: source, volume: volume([0, 37, 100]))
    func reformat(_ source: MedicalReformatSource, mode: MedicalReformatMode) throws -> MedicalReformatPlan {
      let grid = try ScalarSamplingGrid(frame: source.field.volume.geometry.frame,
        columns: 3, rows: 1, columnSpacing: 1, rowSpacing: 1)
      return try .init(source: source, prescription: .init(grid: grid,
        coordinateSpaceIdentity: source.coordinateSpaceIdentity, convention: source.convention),
        slab: .init(mode: mode, thicknessMM: 2, maximumSampleSpacingMM: 1, maximumSamples: 3),
        interpolation: .linear)
    }
    var identities = Set<VoxeliaDigest>()
    for mode in [MedicalReformatMode.maximumIntensity, .minimumIntensity, .averageIntensity] {
      let plan = try MedicalFractionalReferencePlanePlan(segment: segment,
        reformat: reformat(source, mode: mode), maximumRetainedPayloadBytes: 4)
      identities.insert(plan.contentIdentity)
      #expect(plan.maximum == 100 && plan.meaning == .probability)
      #expect(plan.segmentIdentity == segment.contentIdentity && plan.retainedPayloadBytes == 4)
      #expect(plan.sampling.interpolation == .nearest && plan.sampling.values == .stored)
      #expect(plan.sampling.depth.sampleCount == 1 && plan.sampling.depth.firstOffset == 0)
      let masking = try #require(plan.masking)
      let admission = try RenderPlaneMaskingSampler(masking: masking, grid: plan.sampling.grid)
      #expect(try admission.allows(column: 0, row: 0))
      #expect(try admission.allows(column: 1, row: 0))
      #expect(try !admission.allows(column: 2, row: 0))
      let sampler = try ScalarVolumeSampler(volume: plan.sampling.field.volume)
      #expect(try sampler.sample(atWorldPoint: .init(x: 1, y: 0, z: 0),
        interpolation: plan.sampling.interpolation, values: plan.sampling.values)?.value == 37)
    }
    #expect(identities.count == 1) // Background intensity slab cannot change this reference plane.
    #expect(throws: MedicalSegmentationRefusal.sourceMismatch) {
      try MedicalFractionalReferencePlanePlan(segment: segment,
        reformat: reformat(self.source(tag: 9), mode: .maximumIntensity), maximumRetainedPayloadBytes: 4)
    }
    #expect(throws: MedicalFractionalSegmentationRefusal.retainedPayloadLimitExceeded) {
      try MedicalFractionalReferencePlanePlan(segment: segment,
        reformat: reformat(source, mode: .maximumIntensity), maximumRetainedPayloadBytes: 3)
    }
  }

  @Test("Fractional statistics exclude unknown placeholders and preserve interpretation")
  func statistics() throws {
    let source = try source()
    for meaning in [MedicalFractionalSegmentationMeaning.probability, .occupancy] {
      let segment = try segment(source: source, volume: volume([0, 37, 100]), meaning: meaning)
      let result = try segment.statistics(maximumVoxelCount: 3)
      #expect(result.reference == segment.reference && result.segmentIdentity == segment.contentIdentity)
      #expect(result.meaning == meaning && result.maximum == 100)
      #expect(result.assessedVoxelCount == 2 && result.sourceVoxelCount == 3)
      #expect(result.numerical.selectedVoxelCount == 2 && result.numerical.excludedVoxelCount == 0)
      #expect(result.numerical.statistics?.sampleCount == 2)
      #expect(result.numerical.statistics?.minimum == 0 && result.numerical.statistics?.maximum == 37)
      #expect(result.numerical.statistics?.mean == 18.5)
      #expect(result.numerical.statistics?.populationStandardDeviation == 18.5)
      #expect(result.numerical.footprint.additionalSamplePayloadBytes == 0)
      #expect(throws: ScalarVolumeStatisticsError.budgetExceeded) {
        try segment.statistics(maximumVoxelCount: 2)
      }
      #expect(throws: ScalarVolumeStatisticsError.invalidBudget) {
        try segment.statistics(maximumVoxelCount: -1)
      }
    }
    let empty = try segment(source: source, volume: volume([0, 37, 100]), bits: 0)
    let absent = try empty.statistics(maximumVoxelCount: 3)
    #expect(absent.numerical.statistics == nil && absent.assessedVoxelCount == 0)
    let zero = try segment(source: source, volume: volume([0, 0, 100]))
    let assessedZero = try zero.statistics(maximumVoxelCount: 3)
    #expect(assessedZero.numerical.statistics?.mean == 0 && assessedZero.assessedVoxelCount == 2)
  }

  @Test("Statistics cancellation preserves admitted fractional samples")
  func statisticsCancellation() async throws {
    let segment = try segment(source: source(), volume: volume([0, 37, 100]))
    let cancelled = await Task {
      unsafe withUnsafeCurrentTask { unsafe $0?.cancel() }
      do { _ = try segment.statistics(maximumVoxelCount: 3); return false }
      catch is CancellationError { return true }
      catch { return false }
    }.value
    #expect(cancelled)
    #expect(try segment.numerators.storedInteger(x: 1, y: 0, z: 0) == 37)
  }

  private func volume(_ bytes: [UInt8], tag: UInt8 = 1,
    calibration: LinearCalibration = .identity, origin: Double = 0) throws -> NativeScalarVolume {
    let geometry = try VoxelCenterGeometry(dimensions: .init(x: 3, y: 1, z: 1),
      origin: .init(x: origin, y: 0, z: 0), xDirection: .init(x: 1, y: 0, z: 0),
      yDirection: .init(x: 0, y: 1, z: 0), zDirection: .init(x: 0, y: 0, z: 1),
      spacing: .init(x: 1, y: 1, z: 1))
    return try .init(storage: .init(adopting: bytes, budget: .init(maximumBytes: 3)),
      layout: .init(dimensions: geometry.dimensions, encoding: .unsignedInteger8, components: [.scalar]),
      byteOrder: .littleEndian, significantBits: .fullWidth(for: .unsignedInteger8),
      calibration: calibration, polarity: .lowValuesDark, geometry: geometry, sourceIdentity: identity(tag))
  }

  private func source(tag: UInt8 = 1) throws -> MedicalReformatSource {
    let domain = try ScalarValueDomainDescriptor(identity: .init(opaqueIdentity: identity(3)), unit: nil, provenance: nil)
    return try .init(field: .init(sourceVolume: volume([11, 12, 13], tag: tag)),
      coordinateSpaceIdentity: identity(2), convention: .leftPosteriorSuperior,
      valuePipeline: .init(inputDomain: domain, outputDomain: domain, transform: .identity))
  }
}
