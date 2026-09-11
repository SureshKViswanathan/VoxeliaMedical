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

@Suite("Original-source Medical segmentation generation", .serialized)
struct MedicalSegmentationGenerationTests {
  @Test("threshold uses declared calibrated values and keeps excluded input unassessed")
  func threshold() throws {
    let source = try source(exclusion: .init(inclusiveLowerBound: 10, upperBound: 10))
    let plan = try plan(source, .threshold(.init(lowerBound: -100, upperBound: 0)))
    let segment = try plan.generate()
    #expect(plan.outputBytes == 2 && plan.workingBytes == 1)
    #expect(try segment.mask.storage.byte(at: 0) == 6)
    #expect(segment.reference == MedicalSegmentationReference(source: source))
    #expect(segment.mask.geometry == source.field.volume.geometry)
    #expect(segment.assessedVoxelCount == 3 && segment.retainedMaskBytes == 2)
    #expect(try segment.membership(atWorldPoint: .init(x: 11, y: -7, z: 3), reference: segment.reference) == .unassessed)
    let volume = try segment.volume(standardUncertaintyCubicMM: 0)
    #expect(volume.measurement.value == 48 && !volume.coversCompleteSource)
    #expect(try source.field.volume.storedInteger(x: 0, y: 0, z: 0) == 10)
    #expect(try source.field.volume.calibratedValue(x: 0, y: 0, z: 0) == 10989)
  }

  @Test("numerical domain mismatch refuses without inventing Hounsfield meaning")
  func domainMismatch() throws {
    let source = try source()
    let sourceDomain = source.valuePipeline.outputDomain
    let domains = try [
      ScalarValueDomainDescriptor(identity: sourceDomain.identity, unit: nil, provenance: sourceDomain.provenance),
      ScalarValueDomainDescriptor(identity: .init(opaqueIdentity: identity(99)),
        unit: sourceDomain.unit, provenance: sourceDomain.provenance),
    ]
    for domain in domains {
      let intent = try MedicalSegmentationGenerationIntent(identifier: .init("generated"),
        selection: .threshold(.init(lowerBound: -100, upperBound: 0)), valueDomain: domain,
        provenanceIdentity: identity(5))
      #expect(throws: MedicalSegmentationGenerationRefusal.valueDomainMismatch) {
        try MedicalSegmentationGenerationPlan(source: source, intent: intent, budget: budget())
      }
    }
  }

  @Test("both seeded modes refuse excluded input while an included seed outside threshold is empty")
  func seeds() throws {
    let source = try source(exclusion: .init(inclusiveLowerBound: 10, upperBound: 10))
    let interval = try ScalarSelectionInterval(lowerBound: -100, upperBound: 0)
    for selection in [ScalarVoxelSelection.connectedThreshold(interval,
      seed: .init(x: 0, y: 0, z: 0), connectivity: .faces),
      .seedTolerance(100, seed: .init(x: 0, y: 0, z: 0), connectivity: .faces)] {
      let plan = try plan(source, selection)
      #expect(throws: MedicalSegmentationGenerationRefusal.excludedSeed) { try plan.generate() }
    }
    let empty = try plan(source, .connectedThreshold(interval,
      seed: .init(x: 3, y: 0, z: 0), connectivity: .faces)).generate()
    #expect(empty.mask.selectedVoxelCount == 0 && empty.assessedVoxelCount == 3)
    let grown = try plan(source, .seedTolerance(100, seed: .init(x: 1, y: 0, z: 0), connectivity: .faces)).generate()
    #expect(try grown.mask.storage.byte(at: 0) == 6)
  }

  @Test("Medical validation scratch and Core generation payload are admitted together")
  func budgets() throws {
    let source = try source()
    let threshold = ScalarVoxelSelection.threshold(try .init(lowerBound: nil, upperBound: nil))
    #expect(throws: MedicalSegmentationRefusal.invalidLimits) {
      try plan(source, threshold, budget: budget(working: 0))
    }
    #expect(throws: ScalarMaskGenerationError.budgetExceeded) {
      try plan(source, threshold, budget: budget(output: 1))
    }
    let exact = try plan(source, threshold, budget: budget(output: 2, working: 1, frontier: 0))
    #expect(try exact.generate().retainedMaskBytes == 2)
    let connected = ScalarVoxelSelection.connectedThreshold(try .init(lowerBound: nil, upperBound: nil),
      seed: .init(x: 0, y: 0, z: 0), connectivity: .faces)
    #expect(throws: ScalarMaskGenerationError.budgetExceeded) {
      try plan(source, connected, budget: budget(working: 8, frontier: 1))
    }
    let bounded = try plan(source, connected, budget: budget(working: 9, frontier: 1))
    #expect(bounded.workingBytes == 9 && bounded.outputBytes == 2)
    #expect(try bounded.generate().mask.selectedVoxelCount == 4)
  }

  @Test("generation binds original source, space, convention and provenance without active display state")
  func identities() throws {
    let source = try source()
    let selection = ScalarVoxelSelection.threshold(try .init(lowerBound: -100, upperBound: 0))
    let original = try plan(source, selection)
    let generous = try plan(source, selection, budget: budget(working: 999, frontier: 99))
    #expect(original.contentIdentity == generous.contentIdentity)
    #expect(try original.generate().contentIdentity == generous.generate().contentIdentity)
    let foreign = try self.source(tag: 20)
    let different = try plan(foreign, selection)
    #expect(original.contentIdentity != different.contentIdentity)
    let segment = try original.generate()
    #expect(throws: MedicalSegmentationRefusal.sourceMismatch) {
      try segment.membership(atWorldPoint: .init(x: 13, y: -7, z: 3), reference: .init(source: foreign))
    }
    let anotherSpace = try MedicalReformatSource(field: source.field, coordinateSpaceIdentity: identity(9),
      convention: source.convention, valuePipeline: source.valuePipeline)
    #expect(try plan(anotherSpace, selection).contentIdentity != original.contentIdentity)
    let convention = try MedicalReformatSource(field: source.field, coordinateSpaceIdentity: source.coordinateSpaceIdentity,
      convention: .rightAnteriorSuperior, valuePipeline: source.valuePipeline)
    #expect(try plan(convention, selection).contentIdentity != original.contentIdentity)
    #expect(try plan(source, selection, provenance: 7).contentIdentity != original.contentIdentity)
  }

  @Test("generated segments enter the existing multi-segment Medical display plan")
  func sharedDisplay() throws {
    let source = try source()
    let first = try plan(source, .threshold(.init(lowerBound: -100, upperBound: -100)), name: "first").generate()
    let second = try plan(source, .threshold(.init(lowerBound: 0, upperBound: 0)), name: "second").generate()
    let segmentation = try MedicalSegmentation(source: source, segments: [first, second],
      maximumSegments: 2, maximumRetainedMaskBytes: 4)
    let inside = try MedicalSegmentationDisplayPlan(segmentation: segmentation, source: source, appearances: [],
      visibility: .inside([first.identifier, second.identifier]), maximumSelectedSegments: 2,
      maximumPackedBytes: 3, maximumWorkingBytes: 1)
    #expect(inside.masking.data.packedByteCount == 3 && inside.derivedMaskBytes == 1)
    #expect(inside.assessments.allSatisfy { $0.assessedVoxelCount == 4 })
  }

  @Test("cancelled generation returns no segment")
  func cancellation() async throws {
    let plan = try plan(source(), .threshold(.init(lowerBound: nil, upperBound: nil)))
    let result = await Task {
      unsafe withUnsafeCurrentTask { unsafe $0?.cancel() }
      do { _ = try plan.generate(); return false }
      catch is CancellationError { return true }
      catch { return false }
    }.value
    #expect(result)
  }

  private func plan(_ source: MedicalReformatSource, _ selection: ScalarVoxelSelection,
    budget: ScalarMaskGenerationBudget? = nil, name: String = "generated", provenance: UInt8 = 5) throws
    -> MedicalSegmentationGenerationPlan {
    try .init(source: source, intent: .init(identifier: .init(name), selection: selection,
      valueDomain: source.valuePipeline.outputDomain, provenanceIdentity: identity(provenance)),
      budget: budget ?? self.budget())
  }

  private func budget(output: Int = 2, working: Int = 100, frontier: Int = 4) throws -> ScalarMaskGenerationBudget {
    try .init(maximumVoxelCount: 4, maximumOutputBytes: output,
      maximumWorkingBytes: working, maximumFrontierCount: frontier)
  }

  private func identity(_ tag: UInt8) throws -> VoxeliaOpaqueIdentity {
    try .init(domain: .init("voxelia.tests.generated-segment.v1"), canonicalPayload: [tag])
  }

  private func source(tag: UInt8 = 1, exclusion: ScalarStoredValueExclusion = .none) throws -> MedicalReformatSource {
    let geometry = try VoxelCenterGeometry(dimensions: .init(x: 4, y: 1, z: 1), origin: .init(x: 11, y: -7, z: 3),
      xDirection: .init(x: 1, y: 0, z: 0), yDirection: .init(x: 0, y: 1, z: 0), zDirection: .init(x: 0, y: 0, z: 1),
      spacing: .init(x: 2, y: 3, z: 4))
    let volume = try NativeScalarVolume(storage: .init(adopting: [10, 20, 30, 40], budget: .init(maximumBytes: 4)),
      layout: .init(dimensions: geometry.dimensions, encoding: .unsignedInteger8, components: [.scalar]),
      byteOrder: .littleEndian, significantBits: .fullWidth(for: .unsignedInteger8),
      calibration: .init(slope: 999, intercept: 999), polarity: .lowValuesBright,
      geometry: geometry, sourceIdentity: identity(tag), storedValueExclusion: exclusion)
    let raw = try ScalarValueDomainDescriptor(identity: .init(opaqueIdentity: identity(3)), unit: nil, provenance: nil)
    let calibrated = try ScalarValueDomainDescriptor(identity: MedicalScalarValueIdentityLibrary.computedTomographyHounsfieldDomain,
      unit: MedicalScalarValueIdentityLibrary.hounsfieldUnit, provenance: nil)
    return try .init(field: .init(sourceVolume: volume), coordinateSpaceIdentity: identity(2),
      convention: .leftPosteriorSuperior, valuePipeline: .init(inputDomain: raw, outputDomain: calibrated,
        transform: .affine(.init(scale: 10, offset: -300))))
  }
}
