// SPDX-License-Identifier: MIT

import Testing
import VoxeliaCore
import VoxeliaImaging
import VoxeliaMedical
import VoxeliaSpatial
import VoxeliaStorage

@Suite("Source-bound Medical binary segmentation")
struct MedicalSegmentationTests {
  @Test("Identical geometry never admits another source, space or convention")
  func applicability() throws {
    let source = try source()
    let foreign = try self.source(tag: 2)
    let mask = try mask(3, source: source)
    let reference = MedicalSegmentationReference(source: source)
    let cases: [(MedicalSegmentationReference, MedicalSegmentationRefusal)] = [
      (.init(source: foreign), .sourceMismatch),
      (.init(sourceFieldIdentity: reference.sourceFieldIdentity, coordinateSpaceIdentity: try identity(8),
        convention: reference.convention), .coordinateSpaceMismatch),
      (.init(sourceFieldIdentity: reference.sourceFieldIdentity, coordinateSpaceIdentity: reference.coordinateSpaceIdentity,
        convention: try .rightAnteriorSuperior), .coordinateConventionMismatch),
    ]
    for (wrong, refusal) in cases {
      #expect(throws: refusal) {
        try self.segment(source: source, mask: mask, reference: wrong)
      }
    }
    let segment = try segment(source: source, mask: mask)
    for (wrong, refusal) in cases {
      #expect(throws: refusal) {
        try segment.membership(atWorldPoint: .init(x: 0, y: 0, z: 0), reference: wrong)
      }
    }
    #expect(try source.field.volume.storedInteger(x: 0, y: 0, z: 0) == 10)
  }

  @Test("Source-grid admission checks origin, orientation, spacing and dimensions")
  func geometry() throws {
    let source = try source()
    let geometries = [
      try grid(origin: .init(x: 1, y: 0, z: 0)),
      try grid(reflected: true),
      try grid(spacing: .init(x: 2, y: 1, z: 1)),
      try grid(dimensions: .init(x: 2, y: 2, z: 1)),
    ]
    for geometry in geometries {
      let wrong = try mask(1, source: source, geometry: geometry)
      #expect(throws: MedicalSegmentationRefusal.geometryMismatch) {
        try segment(source: source, mask: wrong)
      }
      #expect(throws: MedicalSegmentationRefusal.geometryMismatch) {
        try segment(source: source, mask: mask(1, source: source), coverage: .assessedVoxels(wrong))
      }
    }
  }

  @Test("Coverage separates positive, negative, unassessed and outside-source samples")
  func coverage() throws {
    let source = try source()
    let segment = try segment(source: source, mask: mask(1, source: source),
      coverage: .assessedVoxels(mask(3, source: source)))
    let reference = MedicalSegmentationReference(source: source)
    for (x, expected) in [(-0.5, MedicalSegmentMembership.included), (0.5, .excluded),
      (1.5, .unassessed), (3.5, .outsideSource), (-0.50001, .outsideSource)] {
      #expect(try segment.membership(atWorldPoint: .init(x: x, y: 0, z: 0), reference: reference) == expected)
    }
    #expect(segment.assessedVoxelCount == 2 && segment.retainedMaskBytes == 2)
    #expect(throws: MedicalSegmentationRefusal.selectionOutsideCoverage) {
      try self.segment(source: source, mask: mask(4, source: source),
        coverage: .assessedVoxels(mask(3, source: source)))
    }
  }

  @Test("Empty coverage is unknown; an empty completely assessed segment is negative")
  func emptySegments() throws {
    let source = try source()
    let mask = try mask(0, source: source)
    let unknown = try segment(source: source, mask: mask, coverage: .assessedVoxels(mask))
    let negative = try segment(source: source, mask: mask)
    let point = try FinitePoint3D(x: 0, y: 0, z: 0)
    #expect(try unknown.membership(atWorldPoint: point, reference: unknown.reference) == .unassessed)
    #expect(try negative.membership(atWorldPoint: point, reference: negative.reference) == .excluded)
    #expect(unknown.contentIdentity != negative.contentIdentity)
    let volume = try unknown.volume(standardUncertaintyCubicMM: 0)
    #expect(volume.measurement.value == 0 && !volume.coversCompleteSource)
    #expect(try negative.volume(standardUncertaintyCubicMM: 0).coversCompleteSource)
  }

  @Test("Overlapping segments retain both memberships and stable order-independent set identity")
  func overlap() throws {
    let source = try source()
    let first = try segment(source: source, mask: mask(3, source: source), name: "segment.alpha")
    let second = try segment(source: source, mask: mask(6, source: source), name: "segment.beta")
    let forward = try MedicalSegmentation(source: source, segments: [first, second], maximumSegments: 2,
      maximumRetainedMaskBytes: 2)
    let reverse = try MedicalSegmentation(source: source, segments: [second, first], maximumSegments: 2,
      maximumRetainedMaskBytes: 2)
    #expect(forward.contentIdentity == reverse.contentIdentity)
    #expect(forward.segments.map(\.identifier.rawValue) == ["segment.alpha", "segment.beta"])
    for segment in forward.segments {
      #expect(try segment.membership(atWorldPoint: .init(x: 1, y: 0, z: 0), reference: forward.reference) == .included)
    }
    #expect(forward.retainedMaskBytes == 2)
    #expect(throws: MedicalSegmentationRefusal.duplicateSegmentIdentifier) {
      try MedicalSegmentation(source: source, segments: [first, first], maximumSegments: 2,
        maximumRetainedMaskBytes: 2)
    }
    let foreign = try self.source(tag: 2)
    #expect(throws: MedicalSegmentationRefusal.sourceMismatch) {
      try MedicalSegmentation(source: foreign, segments: [first], maximumSegments: 1,
        maximumRetainedMaskBytes: 1)
    }
  }

  @Test("Validation allocation, retained payload and segment counts have explicit limits")
  func budgets() throws {
    let source = try source()
    let mask = try mask(3, source: source)
    #expect(throws: StorageContractError.budgetExceeded(requested: 1, maximum: 0)) {
      try segment(source: source, mask: mask, coverage: .assessedVoxels(mask), validationBytes: 0)
    }
    #expect(throws: MedicalSegmentationRefusal.invalidLimits) {
      try segment(source: source, mask: mask, validationBytes: -1)
    }
    let admitted = try segment(source: source, mask: mask, validationBytes: 0)
    #expect(throws: MedicalSegmentationRefusal.segmentLimitExceeded) {
      try MedicalSegmentation(source: source, segments: [admitted], maximumSegments: 0,
        maximumRetainedMaskBytes: 1)
    }
    #expect(throws: MedicalSegmentationRefusal.retainedMaskLimitExceeded) {
      try MedicalSegmentation(source: source, segments: [admitted], maximumSegments: 1,
        maximumRetainedMaskBytes: 0)
    }
    #expect(throws: MedicalSegmentationRefusal.invalidLimits) {
      try MedicalSegmentation(source: source, segments: [], maximumSegments: -1,
        maximumRetainedMaskBytes: 0)
    }
    let empty = try MedicalSegmentation(source: source, segments: [], maximumSegments: 0,
      maximumRetainedMaskBytes: 0)
    #expect(empty.segments.isEmpty && empty.retainedMaskBytes == 0)
  }

  @Test("Discrete volume has physical units, assessment bounds and explicit uncertainty")
  func volume() throws {
    let source = try source(geometry: grid(reflected: true, spacing: .init(x: 2, y: 3, z: 4)))
    let segment = try segment(source: source, mask: mask(5, source: source),
      coverage: .assessedVoxels(mask(7, source: source)))
    let result = try segment.volume(standardUncertaintyCubicMM: 1.5)
    #expect(result.measurement.value == 48 && result.measurement.unit == .cubicMillimeter)
    #expect(result.measurement.standardUncertainty == 1.5 && result.segmentIdentity == segment.contentIdentity)
    #expect(result.selectedVoxelCount == 2 && result.assessedVoxelCount == 3 && result.sourceVoxelCount == 4)
    #expect(!result.coversCompleteSource)
    #expect(throws: MedicalContractError.negativeUncertainty) {
      try segment.volume(standardUncertaintyCubicMM: -1)
    }
    #expect(throws: MedicalContractError.nonFiniteMeasurement) {
      try segment.volume(standardUncertaintyCubicMM: .infinity)
    }
  }

  @Test("Segment identity binds identifier, coverage, provenance and original source")
  func identityBinding() throws {
    let source = try source()
    let mask = try mask(1, source: source)
    let original = try segment(source: source, mask: mask)
    #expect(try segment(source: source, mask: mask).contentIdentity == original.contentIdentity)
    let variants = [
      try segment(source: source, mask: mask, name: "segment.other"),
      try segment(source: source, mask: mask, provenance: 7),
      try segment(source: source, mask: mask, coverage: .assessedVoxels(self.mask(15, source: source))),
      try segment(source: self.source(tag: 2), mask: mask),
    ]
    #expect(Set(variants.map(\.contentIdentity)).count == variants.count)
    #expect(variants.allSatisfy { $0.contentIdentity != original.contentIdentity })
  }

  @Test("Cancellation refuses admission without changing source or input mask")
  func cancellation() async throws {
    let source = try source()
    let mask = try mask(3, source: source)
    let result = await Task {
      unsafe withUnsafeCurrentTask { unsafe $0?.cancel() }
      do {
        _ = try segment(source: source, mask: mask, coverage: .assessedVoxels(mask))
        return false
      } catch is CancellationError { return true }
      catch { return false }
    }.value
    #expect(result)
    #expect(mask.selectedVoxelCount == 2 && mask.storage.count == 1)
    #expect(try source.field.volume.storedInteger(x: 0, y: 0, z: 0) == 10)
  }

  private func segment(source: MedicalReformatSource, mask: BinaryVoxelMask,
    reference: MedicalSegmentationReference? = nil, coverage: MedicalSegmentationCoverage = .completeSource,
    name: String = "segment.synthetic", provenance: UInt8 = 5, validationBytes: Int = 1) throws -> MedicalBinarySegment {
    try MedicalBinarySegment(identifier: .init(name), reference: reference ?? .init(source: source),
      source: source, mask: mask, coverage: coverage, provenanceIdentity: identity(provenance),
      maximumValidationBytes: validationBytes)
  }

  private func identity(_ tag: UInt8) throws -> VoxeliaOpaqueIdentity {
    try VoxeliaOpaqueIdentity(domain: VoxeliaDigestDomain("voxelia.test.medical-segmentation.v1"), canonicalPayload: [tag])
  }

  private func grid(dimensions: VolumeDimensions? = nil, origin: FinitePoint3D? = nil,
    reflected: Bool = false, spacing: VoxelSpacing3D? = nil) throws -> VoxelCenterGeometry {
    try .init(dimensions: dimensions ?? .init(x: 4, y: 1, z: 1), origin: origin ?? .init(x: 0, y: 0, z: 0),
      xDirection: .init(x: reflected ? 0 : 1, y: reflected ? 1 : 0, z: 0),
      yDirection: .init(x: reflected ? 1 : 0, y: reflected ? 0 : 1, z: 0), zDirection: .init(x: 0, y: 0, z: 1),
      spacing: spacing ?? .init(x: 1, y: 1, z: 1))
  }

  private func mask(_ bits: UInt8, source: MedicalReformatSource,
    geometry: VoxelCenterGeometry? = nil) throws -> BinaryVoxelMask {
    try .init(packedBits: .init(adopting: [bits], budget: .init(maximumBytes: 1)),
      geometry: geometry ?? source.field.volume.geometry, sourceIdentity: identity(4))
  }

  private func source(tag: UInt8 = 1, geometry: VoxelCenterGeometry? = nil) throws -> MedicalReformatSource {
    let geometry = try geometry ?? grid()
    let volume = try NativeScalarVolume(storage: .init(adopting: [10, 20, 30, 40], budget: .init(maximumBytes: 4)),
      layout: .init(dimensions: geometry.dimensions, encoding: .unsignedInteger8, components: [.scalar]),
      byteOrder: .littleEndian, significantBits: .fullWidth(for: .unsignedInteger8), calibration: .identity,
      polarity: .lowValuesDark, geometry: geometry, sourceIdentity: identity(tag))
    let domain = try ScalarValueDomainDescriptor(identity: .init(opaqueIdentity: identity(3)), unit: nil, provenance: nil)
    return try .init(field: .init(sourceVolume: volume), coordinateSpaceIdentity: identity(2),
      convention: .leftPosteriorSuperior, valuePipeline: .init(inputDomain: domain, outputDomain: domain, transform: .identity))
  }
}
