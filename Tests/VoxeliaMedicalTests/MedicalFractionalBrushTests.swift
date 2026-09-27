// SPDX-License-Identifier: MIT
import Testing
import VoxeliaCore
import VoxeliaImaging
import VoxeliaMedical
import VoxeliaRendering
import VoxeliaSpatial
import VoxeliaStorage

struct MedicalFractionalBrushTests {
  @Test("fractional strokes preserve exact zero and nonzero intent for both meanings",
    arguments: [MedicalFractionalSegmentationMeaning.probability, .occupancy])
  func values(_ meaning: MedicalFractionalSegmentationMeaning) throws {
    let (source, segment) = try fixture(meaning)
    let prepared = try plan(source, segment)
    for numerator: UInt8 in [0, 37, 100] {
      let edits = try prepared.assignments(numerator: numerator)
      #expect(edits.map { $0.voxel.x } == [0, 1, 2])
      #expect(edits.allSatisfy { $0.value == numerator })
    }
    #expect(prepared.reference == segment.reference && prepared.segmentContentIdentity == segment.contentIdentity)
    #expect(prepared.retainedPathBytes == 2 * MemoryLayout<FinitePoint2D>.stride)
    #expect(try segment.numerators.storedInteger(x: 1, y: 0, z: 0) == 37)
  }

  @Test("unknown assessment, range, peak storage and projected depth refuse")
  func refusals() throws {
    let (source, segment) = try fixture(.probability, assessed: 3)
    let prepared = try plan(source, segment)
    for numerator: UInt8 in [0, 37] {
      #expect(throws: MedicalSegmentationRefusal.selectionOutsideCoverage) {
        try prepared.assignments(numerator: numerator)
      }
    }
    #expect(throws: MedicalFractionalSegmentationRefusal.numeratorExceedsMaximum) {
      try prepared.assignments(numerator: 101)
    }
    #expect(throws: MedicalSegmentationBrushRefusal.editStorageLimitExceeded) {
      try plan(source, segment, bytes: peak - 1)
    }
    #expect(throws: MedicalPlaneStatisticsRefusal.projectedDepthUnsupported) {
      try plan(source, segment, projected: true)
    }
  }

  @Test("cancelled stroke yields no draft")
  func cancellation() async throws {
    let (source, segment) = try fixture(.occupancy)
    let prepared = try plan(source, segment)
    let pending = Task {
      unsafe withUnsafeCurrentTask { unsafe $0?.cancel() }
      return try prepared.assignments(numerator: 37)
    }
    await #expect(throws: CancellationError.self) { try await pending.value }
  }

  @Test("foreign source, point domain and rasterization work limits refuse")
  func bindingAndWork() throws {
    let (source, segment) = try fixture(.occupancy)
    #expect(throws: MedicalSegmentationRefusal.sourceMismatch) {
      try plan(fixture(.occupancy, sourceTag: 9).0, segment)
    }
    #expect(throws: MedicalImageGeometryRefusal.outsidePlane) {
      try plan(source, segment, end: 3)
    }
    #expect(throws: (any Error).self) {
      try plan(source, segment, tests: 0).assignments(numerator: 37)
    }
  }

  private var peak: Int { 3 * (MemoryLayout<VoxelMembershipEdit>.stride + MemoryLayout<VoxelByteEdit>.stride) }
  private func plan(_ source: MedicalReformatSource, _ segment: MedicalFractionalSegment,
    bytes: Int? = nil, projected: Bool = false, end: Double = 2, tests: Int = 3) throws -> MedicalFractionalSegmentationBrushPlan {
    try .init(source: source, segment: segment,
      prescription: .init(grid: .init(frame: source.field.volume.geometry.frame,
        columns: 3, rows: 1, columnSpacing: 1, rowSpacing: 1),
        coordinateSpaceIdentity: source.coordinateSpaceIdentity, convention: source.convention),
      slab: .init(mode: projected ? .maximumIntensity : .slice, thicknessMM: projected ? 1 : 0,
        maximumSampleSpacingMM: 1, maximumSamples: 2),
      points: [.init(x: 0, y: 0), .init(x: end, y: 0)], radiusMM: 0.1, depthMM: 0,
      limits: .init(maximumPoints: 2, maximumTests: tests, maximumEdits: 3, maximumEditBytes: bytes ?? peak))
  }

  private func fixture(_ meaning: MedicalFractionalSegmentationMeaning, assessed: UInt8 = 7, sourceTag: UInt8 = 1) throws
    -> (MedicalReformatSource, MedicalFractionalSegment) {
    func identity(_ tag: UInt8) throws -> VoxeliaOpaqueIdentity {
      try .init(domain: .init("voxelia.synthetic.fractional-brush"), canonicalPayload: [tag])
    }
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
    let coverage = try BinaryVoxelMask(packedBits: .init(adopting: [assessed], budget: .init(maximumBytes: 1)),
      geometry: geometry, sourceIdentity: identity(4))
    return (source, try .init(identifier: .init("brush.segment"), reference: .init(source: source),
      source: source, numerators: volume, coverage: .assessedVoxels(coverage), meaning: meaning, maximum: 100,
      provenanceIdentity: identity(5), maximumRetainedPayloadBytes: 4, maximumValidationVoxels: 3))
  }
}
