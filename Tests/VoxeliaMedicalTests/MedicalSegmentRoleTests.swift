// SPDX-License-Identifier: MIT

import Testing
import VoxeliaCore
import VoxeliaImaging
import VoxeliaMedical
import VoxeliaSpatial
import VoxeliaStorage

struct MedicalSegmentRoleTests {
  @Test("explicit background changes identity, not membership or assessment")
  func meaning() throws {
    let source = try source()
    let region = try segment(source)
    let background = try segment(source, role: .background)
    #expect(region.role == .region && background.role == .background)
    #expect(region.contentIdentity != background.contentIdentity)
    #expect(region.mask.fieldIdentity == background.mask.fieldIdentity)
    #expect(region.coverage == background.coverage)
    #expect(region.retainedMaskBytes == background.retainedMaskBytes)
    #expect(try background.membership(atWorldPoint: .init(x: 0, y: 0, z: 0),
      reference: background.reference) == .included)
    let first = try MedicalSegmentation(source: source, segments: [region],
      maximumSegments: 1, maximumRetainedMaskBytes: 2)
    let second = try MedicalSegmentation(source: source, segments: [background],
      maximumSegments: 1, maximumRetainedMaskBytes: 2)
    #expect(first.contentIdentity != second.contentIdentity)
  }

  @Test("region identity remains the exact historical encoding")
  func compatibility() throws {
    let region = try segment(source())
    var encoder = CanonicalDigestEncoder(domain: try VoxeliaDigestDomain("voxelia.medical.binary-segment.v1"))
    encoder.append(region.identifier.rawValue)
    encoder.append(region.reference.sourceFieldIdentity)
    encoder.append(region.reference.coordinateSpaceIdentity.digest)
    let convention = region.reference.convention
    encoder.append(convention.identifier.rawValue)
    for direction in [convention.positiveX, convention.positiveY, convention.positiveZ] {
      encoder.append(direction.rawValue)
    }
    encoder.append(region.mask.fieldIdentity)
    encoder.append(region.provenanceIdentity.digest)
    encoder.append("assessed-voxels")
    guard case let .assessedVoxels(coverage) = region.coverage else {
      Issue.record("fixture must have explicit coverage")
      return
    }
    encoder.append(coverage.fieldIdentity)
    #expect(region.contentIdentity == encoder.finalize())
  }

  @Test("editing and plane copying preserve explicit background role")
  func derivation() throws {
    let source = try source()
    let original = try segment(source, role: .background)
    let edited = try MedicalSegmentationEditingPlan(source: source, segment: original,
      edits: [.init(voxel: .init(x: 1, y: 0, z: 0), included: true)],
      provenanceIdentity: identity(8), maximumEdits: 1,
      maximumAdditionalMaskBytes: 2, maximumRetainedMaskBytes: 2).execute()
    #expect(edited.role == .background && edited.mask.selectedVoxelCount == 2)
    let copied = try MedicalSegmentationPlaneCopyPlan(source: source, segment: original,
      request: .init(axis: .z, sourceIndex: 0, destinationIndices: [1]),
      provenanceIdentity: identity(9), maximumPlanes: 1, maximumVoxelAssignments: 4,
      maximumAdditionalMaskBytes: 3, maximumRetainedMaskBytes: 2).execute()
    #expect(copied.role == .background && copied.mask.selectedVoxelCount == 2)
    #expect(copied.assessedVoxelCount == original.assessedVoxelCount)
    guard case let .assessedVoxels(coverage) = copied.coverage,
      case let .assessedVoxels(priorCoverage) = original.coverage else {
      Issue.record("copy must retain explicit assessment")
      return
    }
    #expect(try coverage.storage.byte(at: 0) == 15)
    #expect(coverage.contentIdentity == priorCoverage.contentIdentity)
    #expect(coverage.fieldIdentity != priorCoverage.fieldIdentity)
    #expect(original.role == .background && original.mask.selectedVoxelCount == 1)
  }

  private func segment(_ source: MedicalReformatSource, role: MedicalSegmentRole = .region) throws -> MedicalBinarySegment {
    let mask = try BinaryVoxelMask(packedBits: .init(adopting: [1], budget: .init(maximumBytes: 1)),
      geometry: source.field.volume.geometry, sourceIdentity: identity(4))
    let coverage = try BinaryVoxelMask(packedBits: .init(adopting: [15], budget: .init(maximumBytes: 1)),
      geometry: source.field.volume.geometry, sourceIdentity: identity(5))
    return try .init(identifier: .init("segment.synthetic"), reference: .init(source: source), source: source,
      mask: mask, coverage: .assessedVoxels(coverage), provenanceIdentity: identity(6),
      maximumValidationBytes: 1, role: role)
  }

  private func source() throws -> MedicalReformatSource {
    let grid = try VoxelCenterGeometry(dimensions: .init(x: 2, y: 1, z: 2), origin: .init(x: 0, y: 0, z: 0),
      xDirection: .init(x: 1, y: 0, z: 0), yDirection: .init(x: 0, y: 1, z: 0),
      zDirection: .init(x: 0, y: 0, z: 1), spacing: .init(x: 1, y: 1, z: 1))
    let volume = try NativeScalarVolume(storage: .init(adopting: [10, 20, 30, 40], budget: .init(maximumBytes: 4)),
      layout: .init(dimensions: grid.dimensions, encoding: .unsignedInteger8, components: [.scalar]),
      byteOrder: .littleEndian, significantBits: .fullWidth(for: .unsignedInteger8), calibration: .identity,
      polarity: .lowValuesDark, geometry: grid, sourceIdentity: identity(1))
    let domain = try ScalarValueDomainDescriptor(identity: .init(opaqueIdentity: identity(3)), unit: nil, provenance: nil)
    return try .init(field: .init(sourceVolume: volume), coordinateSpaceIdentity: identity(2),
      convention: .leftPosteriorSuperior, valuePipeline: .init(inputDomain: domain, outputDomain: domain, transform: .identity))
  }

  private func identity(_ value: UInt8) throws -> VoxeliaOpaqueIdentity {
    try .init(domain: VoxeliaDigestDomain("voxelia.test.segment-role.v1"), canonicalPayload: [value])
  }
}
