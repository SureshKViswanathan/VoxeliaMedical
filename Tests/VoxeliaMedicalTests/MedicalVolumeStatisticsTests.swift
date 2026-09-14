// SPDX-License-Identifier: MIT
#if !arch(arm64)
  #error("Tests require ARM64.")
#endif
#if !(os(macOS) || os(iOS) || os(tvOS) || os(visionOS))
  #error("Tests require an Apple operating system.")
#endif

import Testing
import VoxeliaCore
import VoxeliaImaging
import VoxeliaMedical
import VoxeliaSpatial

@Suite("Source-bound Medical population statistics", .serialized)
struct MedicalVolumeStatisticsTests {
  @Test("whole source uses interpreted pipeline once, preserving its domain")
  func wholeSource() throws {
    let source = try source()
    let plan = try plan(source)
    let result = try plan.summarize()
    let statistics = try #require(result.numerical.statistics)
    #expect(statistics.sampleCount == 4 && statistics.minimum == -20 && statistics.maximum == 10)
    #expect(statistics.mean == -5)
    #expect(abs(statistics.populationStandardDeviation - 125.0.squareRoot()) < 1e-12)
    #expect(result.outputValueDomain == source.valuePipeline.outputDomain)
    #expect(result.assessedVoxelCount == nil && result.segmentIdentity == nil)
    #expect(result.reference == MedicalSegmentationReference(source: source))
    #expect(result.planIdentity == plan.contentIdentity && result.numerical.requestIdentity == plan.request.contentIdentity)
    #expect(try source.field.volume.calibratedValue(x: 0, y: 0, z: 0) == 1998)
  }

  @Test("positive membership, assessment and numerical exclusion stay independent")
  func segmentStatistics() throws {
    let source = try source(exclusion: .init(inclusiveLowerBound: 2, upperBound: 2))
    let segment = try segment(source, bits: 6, assessment: 7)
    let result = try plan(source, segment: segment).summarize()
    #expect(result.assessedVoxelCount == 3 && result.segmentIdentity == segment.contentIdentity)
    #expect(result.numerical.selectedVoxelCount == 2 && result.numerical.excludedVoxelCount == 1)
    #expect(result.numerical.statistics?.sampleCount == 1 && result.numerical.statistics?.mean == 0)
    #expect(result.numerical.statistics?.populationStandardDeviation == 0)
    #expect(try segment.mask.storage.byte(at: 0) == 6)
    #expect(try source.field.volume.storedInteger(x: 1, y: 0, z: 0) == 2)
  }

  @Test("empty selection and wholly excluded selection retain distinct counts and domain")
  func emptyPopulations() throws {
    let source = try source(exclusion: .init(inclusiveLowerBound: 1, upperBound: 4))
    for bits in [UInt8(0), UInt8(15)] {
      let selected = try segment(source, bits: bits)
      let result = try plan(source, segment: selected).summarize()
      #expect(result.numerical.statistics == nil)
      #expect(result.numerical.selectedVoxelCount == selected.mask.selectedVoxelCount)
      #expect(result.numerical.excludedVoxelCount == selected.mask.selectedVoxelCount)
      #expect(result.outputValueDomain == source.valuePipeline.outputDomain)
    }
    #expect(throws: MedicalVolumeStatisticsRefusal.emptyPopulation) {
      try MedicalVolumeAlgorithms.summarize(source.field.volume)
    }
  }

  @Test("summary convenience delegates calibration and exclusion while preserving component refusal")
  func summaryDelegation() throws {
    let source = try source(exclusion: .init(inclusiveLowerBound: 1, upperBound: 2))
    let result = try MedicalVolumeAlgorithms.summarize(source.field.volume)
    #expect(result.sampleCount == 2 && result.minimum == 3996 && result.maximum == 4995)
    #expect(result.mean == 4495.5 && result.populationStandardDeviation == 499.5)
    for component in [-1, 1] {
      #expect(throws: MedicalContractError.scalarComponentRequired) {
        try MedicalVolumeAlgorithms.summarize(source.field.volume, component: component)
      }
    }
  }

  @Test("foreign source, patient space and full convention refuse despite matching dimensions")
  func sourceApplicability() throws {
    let source = try source()
    let segment = try segment(source, bits: 6)
    let foreign = try self.source(tag: 9)
    #expect(throws: MedicalSegmentationRefusal.sourceMismatch) { try plan(foreign, segment: segment) }
    let space = try MedicalReformatSource(field: source.field, coordinateSpaceIdentity: identity(8),
      convention: source.convention, valuePipeline: source.valuePipeline)
    #expect(throws: MedicalSegmentationRefusal.coordinateSpaceMismatch) { try plan(space, segment: segment) }
    let convention = try MedicalReformatSource(field: source.field, coordinateSpaceIdentity: source.coordinateSpaceIdentity,
      convention: .rightAnteriorSuperior, valuePipeline: source.valuePipeline)
    #expect(throws: MedicalSegmentationRefusal.coordinateConventionMismatch) { try plan(convention, segment: segment) }
  }

  @Test("domain mismatch and insufficient complete-grid work budget refuse before execution")
  func domainAndBudget() throws {
    let source = try source()
    let domain = source.valuePipeline.outputDomain
    let unitless = try ScalarValueDomainDescriptor(identity: domain.identity, unit: nil, provenance: domain.provenance)
    #expect(throws: MedicalVolumeStatisticsRefusal.valueDomainMismatch) {
      try MedicalVolumeStatisticsPlan(source: source, valueDomain: unitless, budget: .init(maximumVoxelCount: 4))
    }
    #expect(throws: ScalarVolumeStatisticsError.budgetExceeded) {
      try plan(source, segment: segment(source, bits: 0), maximum: 3)
    }
  }

  @Test("identity includes assessment while successful budget and descriptive results stay stable")
  func identity() throws {
    let source = try source()
    let complete = try segment(source, bits: 6)
    let partial = try segment(source, bits: 6, assessment: 7)
    let first = try plan(source, segment: complete)
    let generous = try plan(source, segment: complete, maximum: 100)
    let other = try plan(source, segment: partial)
    #expect(first.contentIdentity == generous.contentIdentity)
    #expect(first.contentIdentity != other.contentIdentity)
    #expect(first.request.contentIdentity == other.request.contentIdentity)
    #expect(try first.summarize().numerical == generous.summarize().numerical)
    #expect(try first.summarize().numerical.statistics == other.summarize().numerical.statistics)
  }

  @Test("cancellation returns no partial source-bound result")
  func cancellation() async throws {
    let plan = try plan(source())
    let result = await Task {
      unsafe withUnsafeCurrentTask { unsafe $0?.cancel() }
      do { _ = try plan.summarize(); return false }
      catch is CancellationError { return true }
      catch { return false }
    }.value
    #expect(result)
  }

  private func plan(_ source: MedicalReformatSource, segment: MedicalBinarySegment? = nil, maximum: Int = 4) throws
    -> MedicalVolumeStatisticsPlan {
    try .init(source: source, valueDomain: source.valuePipeline.outputDomain,
      segment: segment, budget: .init(maximumVoxelCount: maximum))
  }

  private func segment(_ source: MedicalReformatSource, bits: UInt8, assessment: UInt8? = nil) throws -> MedicalBinarySegment {
    func mask(_ value: UInt8) throws -> BinaryVoxelMask {
      try .init(packedBits: .init(copying: [value], budget: .init(maximumBytes: 1)),
        geometry: source.field.volume.geometry, sourceIdentity: source.field.volume.sourceIdentity)
    }
    let coverage: MedicalSegmentationCoverage
    if let assessment { coverage = .assessedVoxels(try mask(assessment)) } else { coverage = .completeSource }
    return try .init(identifier: .init("region"), reference: .init(source: source), source: source,
      mask: mask(bits), coverage: coverage, provenanceIdentity: identity(5), maximumValidationBytes: 1)
  }

  private func identity(_ tag: UInt8) throws -> VoxeliaOpaqueIdentity {
    try .init(domain: .init("voxelia.tests.medical-statistics.v1"), canonicalPayload: [tag])
  }

  private func source(tag: UInt8 = 1, exclusion: ScalarStoredValueExclusion = .none) throws -> MedicalReformatSource {
    let geometry = try VoxelCenterGeometry(dimensions: .init(x: 4, y: 1, z: 1), origin: .init(x: -2, y: 7, z: 13),
      xDirection: .init(x: 1, y: 0, z: 0), yDirection: .init(x: 0, y: 1, z: 0), zDirection: .init(x: 0, y: 0, z: 1),
      spacing: .init(x: 2, y: 3, z: 4))
    let volume = try NativeScalarVolume(storage: .init(adopting: [1, 2, 3, 4], budget: .init(maximumBytes: 4)),
      layout: .init(dimensions: geometry.dimensions, encoding: .unsignedInteger8, components: [.scalar]),
      byteOrder: .littleEndian, significantBits: .fullWidth(for: .unsignedInteger8),
      calibration: .init(slope: 999, intercept: 999), polarity: .lowValuesBright,
      geometry: geometry, sourceIdentity: identity(tag), storedValueExclusion: exclusion)
    let raw = try ScalarValueDomainDescriptor(identity: .init(opaqueIdentity: identity(3)), unit: nil, provenance: nil)
    let calibrated = try ScalarValueDomainDescriptor(identity: MedicalScalarValueIdentityLibrary.computedTomographyHounsfieldDomain,
      unit: MedicalScalarValueIdentityLibrary.hounsfieldUnit, provenance: nil)
    return try .init(field: .init(sourceVolume: volume), coordinateSpaceIdentity: identity(2),
      convention: .leftPosteriorSuperior, valuePipeline: .init(inputDomain: raw, outputDomain: calibrated,
        transform: .affine(.init(scale: 10, offset: -30))))
  }
}
