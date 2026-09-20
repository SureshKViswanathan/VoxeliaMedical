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

struct MedicalSegmentationBrushTests {
  @Test("pixel spacing maps a continuous brush to original source voxels without changing samples")
  func planning() throws {
    let source = try source()
    let segment = try segment(source)
    let plan = try plan(source, segment)
    let edits = try plan.assignments(included: true)
    #expect(plan.retainedPathBytes == 2 * MemoryLayout<FinitePoint2D>.stride)
    #expect(edits.map { $0.voxel.x } == [0, 1, 2, 3])
    #expect(plan.reference == segment.reference && plan.segmentContentIdentity == segment.contentIdentity)
    let result = try MedicalSegmentationEditingPlan(source: source, segment: segment, edits: edits,
      provenanceIdentity: identity(7), maximumEdits: 4, maximumAdditionalMaskBytes: 1,
      maximumRetainedMaskBytes: 1).execute()
    #expect(result.mask.selectedVoxelCount == 4 && result.coverage == segment.coverage)
    #expect(segment.mask.selectedVoxelCount == 1)
    #expect(try source.field.volume.storedInteger(x: 3, y: 0, z: 0) == 40)
  }

  @Test("positive strokes cannot expand assessment; erasing leaves coverage unchanged")
  func coverage() throws {
    let source = try source()
    let segment = try segment(source, assessed: 3)
    let plan = try plan(source, segment)
    #expect(throws: MedicalSegmentationRefusal.selectionOutsideCoverage) { try plan.assignments(included: true) }
    let edits = try plan.assignments(included: false)
    #expect(edits.count == 4 && edits.allSatisfy { !$0.included })
    let result = try MedicalSegmentationEditingPlan(source: source, segment: segment, edits: edits,
      provenanceIdentity: identity(7), maximumEdits: 4, maximumAdditionalMaskBytes: 2,
      maximumRetainedMaskBytes: 2).execute()
    #expect(result.mask.selectedVoxelCount == 0 && result.coverage == segment.coverage)
    #expect(result.assessedVoxelCount == 2)
  }

  @Test("foreign sources, projection depth, out-of-plane points and edit payload limits refuse")
  func refusals() throws {
    let source = try source()
    let segment = try segment(source)
    #expect(throws: MedicalSegmentationRefusal.sourceMismatch) { try plan(self.source(tag: 9), segment) }
    #expect(throws: MedicalReformatRefusal.coordinateSpaceMismatch) {
      try plan(source, segment, space: identity(8))
    }
    #expect(throws: MedicalPlaneStatisticsRefusal.projectedDepthUnsupported) {
      try plan(source, segment, projected: true)
    }
    #expect(throws: MedicalImageGeometryRefusal.outsidePlane) {
      try plan(source, segment, points: [.init(x: 7, y: 0)])
    }
    #expect(throws: MedicalSegmentationBrushRefusal.invalidDepth) { try plan(source, segment, depth: .nan) }
    #expect(throws: MedicalSegmentationBrushRefusal.editStorageLimitExceeded) {
      try MedicalSegmentationBrushLimits(maximumPoints: 2, maximumTests: 4, maximumEdits: 4,
        maximumEditBytes: MemoryLayout<VoxelMembershipEdit>.stride * 4 - 1)
    }
    #expect(throws: MedicalSegmentationRefusal.invalidLimits) {
      try MedicalSegmentationBrushLimits(maximumPoints: 0, maximumTests: 4, maximumEdits: 4, maximumEditBytes: 1)
    }
  }

  @Test("path payload ceilings reject overflow and accept the representable boundary")
  func pathStorage() throws {
    let maximum = Int.max / MemoryLayout<FinitePoint2D>.stride
    let limits = try MedicalSegmentationBrushLimits(maximumPoints: maximum,
      maximumTests: 0, maximumEdits: 0, maximumEditBytes: 0)
    #expect(limits.maximumPoints == maximum)
    #expect(throws: MedicalSegmentationRefusal.invalidLimits) {
      try MedicalSegmentationBrushLimits(maximumPoints: maximum + 1,
        maximumTests: 0, maximumEdits: 0, maximumEditBytes: 0)
    }
    let source = try source()
    let singleton = try plan(source, segment(source), points: [.init(x: 0, y: 0)])
    #expect(singleton.retainedPathBytes == MemoryLayout<FinitePoint2D>.stride)
  }

  @Test("cancelled brush planning cannot publish assignments")
  func cancellation() async throws {
    let source = try source()
    let plan = try plan(source, segment(source))
    let pending = Task {
      while !Task.isCancelled { await Task.yield() }
      return try plan.assignments(included: true)
    }
    pending.cancel()
    await #expect(throws: CancellationError.self) { try await pending.value }
  }

  private func plan(_ source: MedicalReformatSource, _ segment: MedicalBinarySegment,
    space: VoxeliaOpaqueIdentity? = nil, projected: Bool = false,
    points: [FinitePoint2D]? = nil, depth: Double = 0) throws -> MedicalSegmentationBrushPlan {
    let grid = try ScalarSamplingGrid(frame: source.field.volume.geometry.frame,
      columns: 7, rows: 1, columnSpacing: 0.5, rowSpacing: 1)
    return try .init(source: source, segment: segment,
      prescription: .init(grid: grid, coordinateSpaceIdentity: space ?? source.coordinateSpaceIdentity,
        convention: source.convention),
      slab: .init(mode: projected ? .maximumIntensity : .slice, thicknessMM: projected ? 1 : 0,
        maximumSampleSpacingMM: 1, maximumSamples: 2),
      points: points ?? [.init(x: 0, y: 0), .init(x: 6, y: 0)], radiusMM: 0.1, depthMM: depth,
      limits: .init(maximumPoints: 2, maximumTests: 4, maximumEdits: 4,
        maximumEditBytes: MemoryLayout<VoxelMembershipEdit>.stride * 4))
  }

  private func identity(_ tag: UInt8) throws -> VoxeliaOpaqueIdentity {
    try .init(domain: .init("voxelia.synthetic.brush"), canonicalPayload: [tag])
  }

  private func segment(_ source: MedicalReformatSource, assessed: UInt8? = nil) throws -> MedicalBinarySegment {
    func mask(_ value: UInt8) throws -> BinaryVoxelMask {
      try .init(packedBits: .init(adopting: [value], budget: .init(maximumBytes: 1)),
        geometry: source.field.volume.geometry, sourceIdentity: identity(4))
    }
    return try .init(identifier: .init("synthetic.brush.segment"), reference: .init(source: source), source: source,
      mask: mask(1), coverage: assessed.map { .assessedVoxels(try mask($0)) } ?? .completeSource,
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
