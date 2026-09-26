// SPDX-License-Identifier: MIT
#if !arch(arm64)
  #error("VoxeliaMedical supports ARM64 only.")
#endif
#if !(os(macOS) || os(iOS) || os(tvOS) || os(visionOS))
  #error("VoxeliaMedical supports only Apple operating systems.")
#endif
import Testing
import VoxeliaCore
import VoxeliaImaging
import VoxeliaMedical
import VoxeliaRendering
import VoxeliaSpatial
import VoxeliaStorage

struct MedicalFractionalEditingTests {
  @Test("both meanings retain exact values, independent coverage and ordered provenance",
    arguments: [MedicalFractionalSegmentationMeaning.probability, .occupancy])
  func values(meaning: MedicalFractionalSegmentationMeaning) throws {
    let (source, segment) = try fixture(meaning)
    let edits = [edit(1, 0), edit(1, 41)]
    let prepared = try plan(source, segment, edits)
    #expect(prepared.additionalPayloadBytes == 3 && prepared.retainedPayloadBytes == 4)
    let result = try prepared.execute()
    #expect(result.meaning == meaning && result.maximum == 100 && result.coverage == segment.coverage)
    #expect(result.identifier == segment.identifier && result.reference == segment.reference)
    #expect(try result.numerators.storedInteger(x: 1, y: 0, z: 0) == 41)
    #expect(try segment.numerators.storedInteger(x: 1, y: 0, z: 0) == 37)
    #expect(try result.sample(atWorldPoint: .init(x: 2, y: 0, z: 0), reference: result.reference) == .unassessed)
    #expect(try plan(source, segment, edits, retained: 99, additional: 99, validation: 99)
      .execute().contentIdentity == result.contentIdentity)
    let alternate = try plan(source, segment, [edit(1, 41)]).execute()
    #expect(alternate.numerators.contentIdentity == result.numerators.contentIdentity)
    #expect(alternate.contentIdentity != result.contentIdentity)
    #expect(try plan(source, segment, [], additional: 0).execute().numerators == segment.numerators)
  }

  @Test("unknown is not assessed zero; assessment changes require explicit coverage")
  func assessment() throws {
    let (source, segment) = try fixture(.probability)
    for value: UInt8 in [0, 37] {
      #expect(throws: MedicalSegmentationRefusal.selectionOutsideCoverage) {
        try plan(source, segment, [edit(2, value)])
      }
    }
    let expanded = try plan(source, segment, [edit(2, 0)], coverage: .completeSource).execute()
    #expect(expanded.assessedVoxelCount == 3 && expanded.retainedPayloadBytes == 3)
    guard case .assessed(let value) = try expanded.sample(atWorldPoint: .init(x: 2, y: 0, z: 0),
      reference: expanded.reference) else { Issue.record("explicit assessed zero lost"); return }
    #expect(value.numerator == 0 && value.maximum == 100)
  }

  @Test("range, work, payload and source mismatches refuse before publication")
  func refusals() throws {
    let (source, segment) = try fixture(.occupancy)
    #expect(throws: MedicalFractionalSegmentationRefusal.numeratorExceedsMaximum) {
      try plan(source, segment, [edit(1, 101)])
    }
    #expect(throws: MedicalFractionalSegmentationRefusal.retainedPayloadLimitExceeded) {
      try plan(source, segment, [], retained: 3)
    }
    #expect(throws: MedicalSegmentationEditingRefusal.additionalStorageLimitExceeded) {
      try plan(source, segment, [edit(1, 50)], additional: 2)
    }
    #expect(throws: ScalarVolumeStatisticsError.budgetExceeded) {
      try plan(source, segment, [], validation: 2)
    }
    #expect(throws: MedicalSegmentationRefusal.sourceMismatch) {
      try plan(fixture(.occupancy, sourceTag: 9).0, segment, [])
    }
  }

  @Test("cancelled preparation refuses")
  func cancellation() async throws {
    let (source, segment) = try fixture(.occupancy)
    let task = Task {
      unsafe withUnsafeCurrentTask { unsafe $0?.cancel() }
      return try plan(source, segment, [])
    }
    await #expect(throws: CancellationError.self) { try await task.value }
  }

  private func edit(_ x: Int, _ value: UInt8) -> VoxelByteEdit {
    .init(voxel: .init(x: x, y: 0, z: 0), value: value)
  }

  @Test("copy moves assessment and exact fractions together for both meanings",
    arguments: [MedicalFractionalSegmentationMeaning.probability, .occupancy])
  func copying(meaning: MedicalFractionalSegmentationMeaning) throws {
    let (source, segment) = try fixture(meaning)
    let known = try copyPlan(source, segment, from: 1, to: [2]).execute()
    #expect(known.assessedVoxelCount == 3 && known.meaning == meaning && known.maximum == 100)
    #expect(try known.numerators.storedInteger(x: 2, y: 0, z: 0) == 37)
    let unknown = try copyPlan(source, segment, from: 2, to: [1]).execute()
    #expect(unknown.assessedVoxelCount == 1)
    #expect(try unknown.numerators.storedInteger(x: 1, y: 0, z: 0) == 80)
    #expect(try unknown.sample(atWorldPoint: .init(x: 1, y: 0, z: 0), reference: unknown.reference) == .unassessed)
    #expect(try segment.numerators.storedInteger(x: 1, y: 0, z: 0) == 37 && segment.assessedVoxelCount == 2)
    let prepared = try copyPlan(source, segment, from: 0, to: [1])
    #expect(prepared.retainedPayloadBytes == 4 && prepared.additionalPayloadBytes == 4)
    let zero = try prepared.execute()
    guard case .assessed(let value) = try zero.sample(atWorldPoint: .init(x: 1, y: 0, z: 0),
      reference: zero.reference) else { Issue.record("copied assessed zero lost"); return }
    #expect(value.numerator == 0)
    let complete = try plan(source, segment, [], coverage: .completeSource).execute()
    let completeCopy = try copyPlan(source, complete, from: 0, to: [2], additional: 3, work: 1)
    #expect(completeCopy.additionalPayloadBytes == 3 && completeCopy.retainedPayloadBytes == 3)
    #expect(try completeCopy.execute().coverage == .completeSource)
    let empty = try copyPlan(source, segment, from: 0, to: [], additional: 0, work: 0)
    let emptyResult = try empty.execute()
    #expect(empty.additionalPayloadBytes == 0 && emptyResult.numerators == segment.numerators)
  }

  @Test("copy admits combined payload and work, binds source, and observes cancellation")
  func copyRefusals() async throws {
    let (source, segment) = try fixture(.probability)
    #expect(throws: MedicalSegmentationEditingRefusal.additionalStorageLimitExceeded) {
      try copyPlan(source, segment, from: 0, to: [1], additional: 3)
    }
    #expect(throws: ScalarBytePlaneCopyError.assignmentLimitExceeded) {
      try copyPlan(source, segment, from: 0, to: [1], work: 1).execute()
    }
    #expect(throws: MedicalSegmentationRefusal.sourceMismatch) {
      try copyPlan(fixture(.probability, sourceTag: 9).0, segment, from: 0, to: [1])
    }
    let prepared = try copyPlan(source, segment, from: 0, to: [1])
    let task = Task {
      unsafe withUnsafeCurrentTask { unsafe $0?.cancel() }
      return try prepared.execute()
    }
    await #expect(throws: CancellationError.self) { try await task.value }
  }

  private func copyPlan(_ source: MedicalReformatSource, _ segment: MedicalFractionalSegment,
    from index: Int, to destinations: [Int], additional: Int = 4, work: Int = 2)
    throws -> MedicalFractionalSegmentationPlaneCopyPlan {
    try .init(source: source, segment: segment,
      request: .init(axis: .x, sourceIndex: index, destinationIndices: destinations),
      provenanceIdentity: identity(8), maximumPlanes: 3, maximumVoxelAssignments: work,
      maximumAdditionalPayloadBytes: additional, maximumRetainedPayloadBytes: 4, maximumValidationVoxels: 3)
  }
  private func identity(_ tag: UInt8) throws -> VoxeliaOpaqueIdentity {
    try .init(domain: .init("voxelia.test.fractional-edit.v1"), canonicalPayload: [tag])
  }
  private func plan(_ source: MedicalReformatSource, _ segment: MedicalFractionalSegment,
    _ edits: [VoxelByteEdit], coverage: MedicalSegmentationCoverage? = nil,
    retained: Int = 4, additional: Int = 3, validation: Int = 3) throws -> MedicalFractionalSegmentationEditingPlan {
    try .init(source: source, segment: segment, edits: edits, coverage: coverage,
      provenanceIdentity: identity(7), maximumEdits: 10, maximumAdditionalPayloadBytes: additional,
      maximumRetainedPayloadBytes: retained, maximumValidationVoxels: validation)
  }
  private func fixture(_ meaning: MedicalFractionalSegmentationMeaning, sourceTag: UInt8 = 1)
    throws -> (MedicalReformatSource, MedicalFractionalSegment) {
    let geometry = try VoxelCenterGeometry(dimensions: .init(x: 3, y: 1, z: 1),
      origin: .init(x: 0, y: 0, z: 0), xDirection: .init(x: 1, y: 0, z: 0),
      yDirection: .init(x: 0, y: 1, z: 0), zDirection: .init(x: 0, y: 0, z: 1), spacing: .init(x: 1, y: 1, z: 1))
    let volume = try NativeScalarVolume(storage: .init(adopting: [0, 37, 80], budget: .init(maximumBytes: 3)),
      layout: .init(dimensions: geometry.dimensions, encoding: .unsignedInteger8, components: [.scalar]),
      byteOrder: .littleEndian, significantBits: .fullWidth(for: .unsignedInteger8), calibration: .identity,
      polarity: .lowValuesDark, geometry: geometry, sourceIdentity: identity(sourceTag))
    let domain = try ScalarValueDomainDescriptor(identity: .init(opaqueIdentity: identity(2)), unit: nil, provenance: nil)
    let source = try MedicalReformatSource(field: .init(sourceVolume: volume), coordinateSpaceIdentity: identity(3),
      convention: .leftPosteriorSuperior, valuePipeline: .init(inputDomain: domain, outputDomain: domain, transform: .identity))
    let mask = try BinaryVoxelMask(packedBits: .init(adopting: [3], budget: .init(maximumBytes: 1)),
      geometry: geometry, sourceIdentity: identity(4))
    let segment = try MedicalFractionalSegment(identifier: .init("segment.edit"), reference: .init(source: source),
      source: source, numerators: volume, coverage: .assessedVoxels(mask), meaning: meaning, maximum: 100,
      provenanceIdentity: identity(5), maximumRetainedPayloadBytes: 4, maximumValidationVoxels: 3)
    return (source, segment)
  }
}
