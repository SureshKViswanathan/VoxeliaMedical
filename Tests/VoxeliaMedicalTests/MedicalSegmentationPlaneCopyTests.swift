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
import VoxeliaSpatial
import VoxeliaStorage

struct MedicalSegmentationPlaneCopyTests {
  @Test("same-source copy propagates explicit positive and unknown assessment independently")
  func assessment() throws {
    let source = try source()
    let original = try segment(source, assessed: 3)
    let positive = try plan(source, original, from: 0, to: [2]).execute()
    #expect(try positive.mask.storage.byte(at: 0) == 5)
    #expect(positive.assessedVoxelCount == 3)
    #expect(try positive.membership(atWorldPoint: .init(x: 2, y: 0, z: 0),
      reference: positive.reference) == .included)
    let unknown = try plan(source, original, from: 2, to: [0]).execute()
    #expect(unknown.mask.selectedVoxelCount == 0)
    #expect(unknown.assessedVoxelCount == 1)
    #expect(try unknown.membership(atWorldPoint: .init(x: 0, y: 0, z: 0),
      reference: unknown.reference) == .unassessed)
    let excluded = try plan(source, original, from: 1, to: [0]).execute()
    #expect(excluded.mask.selectedVoxelCount == 0)
    #expect(excluded.assessedVoxelCount == 2)
    #expect(try excluded.membership(atWorldPoint: .init(x: 0, y: 0, z: 0),
      reference: excluded.reference) == .excluded)
    #expect(try original.mask.storage.byte(at: 0) == 1)
    #expect(original.assessedVoxelCount == 2)
    #expect(try source.field.volume.storedInteger(x: 0, y: 0, z: 0) == 10)
  }

  @Test("aggregate work and peak payload account for both mask roles and subset validation")
  func budgets() throws {
    let source = try source()
    let partial = try segment(source, assessed: 3)
    let admitted = try plan(source, partial, from: 0, to: [2])
    #expect(admitted.additionalMaskBytes == 3 && admitted.retainedMaskBytes == 2)
    #expect(throws: MedicalSegmentationEditingRefusal.additionalStorageLimitExceeded) {
      try plan(source, partial, from: 0, to: [2], additional: 2)
    }
    #expect(throws: BinaryMaskPlaneCopyError.assignmentLimitExceeded) {
      try plan(source, partial, from: 0, to: [2], work: 1).execute()
    }
    #expect(throws: MedicalSegmentationRefusal.retainedMaskLimitExceeded) {
      try plan(source, partial, from: 0, to: [2], retained: 1)
    }
    let complete = try segment(source)
    let single = try plan(source, complete, from: 0, to: [2], additional: 1, retained: 1, work: 1)
    #expect(single.additionalMaskBytes == 1)
    #expect(try single.execute().assessedVoxelCount == 4)
    let empty = try plan(source, partial, from: 0, to: [], additional: 1, work: 0)
    #expect(empty.additionalMaskBytes == 1)
    #expect(try empty.execute().mask == partial.mask)
  }

  @Test("foreign source and geometry intent refuse without publishing")
  func refusals() throws {
    let source = try source()
    let original = try segment(source)
    #expect(throws: MedicalSegmentationRefusal.sourceMismatch) {
      try plan(self.source(tag: 9), original, from: 0, to: [2])
    }
    #expect(throws: BinaryMaskPlaneCopyError.planeOutsideGeometry) {
      try plan(source, original, from: 0, to: [4]).execute()
    }
    #expect(throws: MedicalSegmentationRefusal.invalidLimits) {
      try plan(source, original, from: 0, to: [2], work: -1)
    }
    #expect(throws: BinaryMaskPlaneCopyError.planeLimitExceeded) {
      try plan(source, original, from: 0, to: [1, 2, 3, 0])
    }
  }

  @Test("provenance binds predecessor and attribution without budget dependence")
  func provenance() throws {
    let source = try source()
    let original = try segment(source)
    let first = try plan(source, original, from: 0, to: [2]).execute()
    let roomy = try plan(source, original, from: 0, to: [2], additional: 100, retained: 100, work: 100).execute()
    let attributed = try plan(source, original, from: 0, to: [2], attribution: 8).execute()
    #expect(first.contentIdentity == roomy.contentIdentity)
    #expect(first.contentIdentity != attributed.contentIdentity)
    #expect(first.identifier == original.identifier && first.reference == original.reference)
  }

  @Test("cancelled prepared copy cannot publish")
  func cancellation() async throws {
    let source = try source()
    let original = try segment(source, assessed: 3)
    let prepared = try plan(source, original, from: 0, to: [2])
    let task = Task {
      while !Task.isCancelled { await Task.yield() }
      return try prepared.execute()
    }
    task.cancel()
    do { _ = try await task.value; Issue.record("cancelled copy published") }
    catch is CancellationError {}
    #expect(original.assessedVoxelCount == 2)
  }

  private func plan(_ source: MedicalReformatSource, _ segment: MedicalBinarySegment,
    from: Int, to: [Int], additional: Int = 3, retained: Int = 2, work: Int = 2,
    attribution: UInt8 = 5) throws -> MedicalSegmentationPlaneCopyPlan {
    try .init(source: source, segment: segment,
      request: .init(axis: .x, sourceIndex: from, destinationIndices: to),
      provenanceIdentity: identity(attribution), maximumPlanes: 3, maximumVoxelAssignments: work,
      maximumAdditionalMaskBytes: additional, maximumRetainedMaskBytes: retained)
  }

  private func identity(_ tag: UInt8) throws -> VoxeliaOpaqueIdentity {
    try .init(domain: .init("voxelia.test.medical-plane-copy.v1"), canonicalPayload: [tag])
  }

  private func mask(_ bits: UInt8, _ source: MedicalReformatSource) throws -> BinaryVoxelMask {
    try .init(packedBits: .init(adopting: [bits], budget: .init(maximumBytes: 1)),
      geometry: source.field.volume.geometry, sourceIdentity: identity(4))
  }

  private func segment(_ source: MedicalReformatSource, assessed: UInt8? = nil) throws -> MedicalBinarySegment {
    try .init(identifier: .init("synthetic.segment"), reference: .init(source: source), source: source,
      mask: mask(1, source), coverage: assessed.map { .assessedVoxels(try mask($0, source)) } ?? .completeSource,
      provenanceIdentity: identity(3), maximumValidationBytes: 1)
  }

  private func source(tag: UInt8 = 1) throws -> MedicalReformatSource {
    let geometry = try VoxelCenterGeometry(dimensions: .init(x: 4, y: 1, z: 1),
      origin: .init(x: 0, y: 0, z: 0), xDirection: .init(x: 1, y: 0, z: 0),
      yDirection: .init(x: 0, y: 1, z: 0), zDirection: .init(x: 0, y: 0, z: 1), spacing: .init(x: 1, y: 1, z: 1))
    let volume = try NativeScalarVolume(storage: .init(adopting: [10, 20, 30, 40], budget: .init(maximumBytes: 4)),
      layout: .init(dimensions: geometry.dimensions, encoding: .unsignedInteger8, components: [.scalar]),
      byteOrder: .littleEndian, significantBits: .fullWidth(for: .unsignedInteger8), calibration: .identity,
      polarity: .lowValuesDark, geometry: geometry, sourceIdentity: identity(tag))
    let domain = try ScalarValueDomainDescriptor(identity: .init(opaqueIdentity: identity(2)), unit: nil, provenance: nil)
    return try .init(field: .init(sourceVolume: volume), coordinateSpaceIdentity: identity(2),
      convention: .leftPosteriorSuperior, valuePipeline: .init(inputDomain: domain, outputDomain: domain, transform: .identity))
  }
}
