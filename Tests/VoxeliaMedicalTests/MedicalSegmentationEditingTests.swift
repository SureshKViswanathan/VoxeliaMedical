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

struct MedicalSegmentationEditingTests {
  @Test("source-bound edits preserve original samples, coverage and independent membership")
  func editing() throws {
    let source = try source()
    let original = try segment(source, assessed: 3)
    let plan = try plan(source, original, edits: [edit(0, false), edit(1, true)])
    let result = try plan.execute()
    #expect(plan.retainedMaskBytes == 2 && plan.additionalMaskBytes == 2)
    #expect(result.identifier == original.identifier && result.reference == original.reference)
    #expect(result.coverage == original.coverage)
    #expect(try result.mask.storage.byte(at: 0) == 2)
    #expect(try original.mask.storage.byte(at: 0) == 1)
    #expect(try source.field.volume.storedInteger(x: 0, y: 0, z: 0) == 10)
    #expect(try result.membership(atWorldPoint: .init(x: 2, y: 0, z: 0), reference: result.reference) == .unassessed)
  }

  @Test("assessment expansion and contraction must be explicit and contain all positives")
  func assessment() throws {
    let source = try source()
    let original = try segment(source, assessed: 3)
    #expect(throws: MedicalSegmentationRefusal.selectionOutsideCoverage) {
      try plan(source, original, edits: [edit(2, true)]).execute()
    }
    let expanded = try plan(source, original, edits: [edit(2, true)],
      coverage: .assessedVoxels(mask(7, source))).execute()
    #expect(expanded.assessedVoxelCount == 3 && expanded.mask.selectedVoxelCount == 2)
    #expect(throws: MedicalSegmentationRefusal.selectionOutsideCoverage) {
      try plan(source, original, edits: [], coverage: .assessedVoxels(mask(0, source))).execute()
    }
    let cleared = try plan(source, original, edits: [edit(0, false)],
      coverage: .assessedVoxels(mask(0, source))).execute()
    #expect(cleared.assessedVoxelCount == 0 && cleared.mask.selectedVoxelCount == 0)
    let complete = try plan(source, original, edits: [], coverage: .completeSource)
    #expect(complete.additionalMaskBytes == 0 && complete.retainedMaskBytes == 1)
    #expect(try complete.execute().assessedVoxelCount == 4)
  }

  @Test("foreign source, insufficient peak/retained limits and invalid edits refuse")
  func refusals() throws {
    let source = try source()
    let original = try segment(source, assessed: 3)
    #expect(throws: MedicalSegmentationRefusal.sourceMismatch) {
      try plan(self.source(tag: 9), original, edits: [])
    }
    let foreignSpace = try MedicalReformatSource(field: source.field, coordinateSpaceIdentity: identity(9),
      convention: source.convention, valuePipeline: source.valuePipeline)
    #expect(throws: MedicalSegmentationRefusal.coordinateSpaceMismatch) {
      try plan(foreignSpace, original, edits: [])
    }
    let foreignConvention = try MedicalReformatSource(field: source.field,
      coordinateSpaceIdentity: source.coordinateSpaceIdentity, convention: .rightAnteriorSuperior,
      valuePipeline: source.valuePipeline)
    #expect(throws: MedicalSegmentationRefusal.coordinateConventionMismatch) {
      try plan(foreignConvention, original, edits: [])
    }
    #expect(throws: MedicalSegmentationEditingRefusal.additionalStorageLimitExceeded) {
      try plan(source, original, edits: [edit(1, true)], additional: 1)
    }
    #expect(throws: MedicalSegmentationRefusal.retainedMaskLimitExceeded) {
      try plan(source, original, edits: [], retained: 1)
    }
    #expect(throws: MedicalSegmentationRefusal.invalidLimits) {
      try plan(source, original, edits: [], additional: -1)
    }
    #expect(throws: BinaryMaskEditingError.editLimitExceeded) {
      try plan(source, original, edits: [edit(0, false)], limit: 0)
    }
    #expect(throws: BinaryMaskEditingError.voxelOutsideGeometry) {
      try plan(source, original, edits: [edit(4, true)]).execute()
    }
    #expect(try plan(source, original, edits: [], additional: 1).additionalMaskBytes == 1)
    #expect(throws: MedicalSegmentationEditingRefusal.additionalStorageLimitExceeded) {
      try plan(source, original, edits: [], additional: 0)
    }
    #expect(try original.mask.storage.byte(at: 0) == 1)
  }

  @Test("edit provenance binds predecessor and caller but not budget ceilings")
  func provenance() throws {
    let source = try source()
    let original = try segment(source)
    let first = try plan(source, original, edits: [edit(1, true)]).execute()
    let roomy = try plan(source, original, edits: [edit(1, true)], additional: 100, retained: 100).execute()
    let attributed = try plan(source, original, edits: [edit(1, true)], provenance: 8).execute()
    let successor = try plan(source, first, edits: [edit(1, true)]).execute()
    #expect(first.contentIdentity == roomy.contentIdentity)
    #expect(attributed.contentIdentity != first.contentIdentity)
    #expect(successor.provenanceIdentity != first.provenanceIdentity)
    #expect(first.mask.contentIdentity == successor.mask.contentIdentity)
  }

  @Test("cancelled prepared work never publishes a revised segment")
  func cancellation() async throws {
    let source = try source()
    let original = try segment(source)
    let plan = try plan(source, original, edits: [edit(0, false)])
    let task = Task {
      while !Task.isCancelled { await Task.yield() }
      return try plan.execute()
    }
    task.cancel()
    do {
      _ = try await task.value
      Issue.record("cancelled edit published")
    } catch is CancellationError {
      #expect(original.mask.selectedVoxelCount == 1)
    }
  }

  private func plan(_ source: MedicalReformatSource, _ segment: MedicalBinarySegment,
    edits: [VoxelMembershipEdit], coverage: MedicalSegmentationCoverage? = nil,
    additional: Int = 2, retained: Int = 2, limit: Int = 10, provenance: UInt8 = 5) throws
    -> MedicalSegmentationEditingPlan {
    try .init(source: source, segment: segment, edits: edits, coverage: coverage,
      provenanceIdentity: identity(provenance), maximumEdits: limit,
      maximumAdditionalMaskBytes: additional, maximumRetainedMaskBytes: retained)
  }

  private func edit(_ x: Int, _ included: Bool) -> VoxelMembershipEdit {
    .init(voxel: .init(x: x, y: 0, z: 0), included: included)
  }

  private func identity(_ tag: UInt8) throws -> VoxeliaOpaqueIdentity {
    try .init(domain: .init("voxelia.test.medical-edit.v1"), canonicalPayload: [tag])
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
