// SPDX-License-Identifier: MIT
import Testing
import VoxeliaCore
import VoxeliaImaging
import VoxeliaMedical
import VoxeliaRendering
import VoxeliaStorage

@Suite("Medical source-bound segmentation plane plans")
struct MedicalSegmentationPlanePlanTests {
  @Test("categorical projection remains explicit across MIP, MinIP and average slabs")
  func projection() throws {
    let source = try source()
    let segmentation = try segments(source)
    for mode in [MedicalReformatMode.maximumIntensity, .minimumIntensity, .averageIntensity] {
      let reformat = try reformat(source, mode: mode)
      let plans = try MedicalSegmentationPlaneProjection.allCases.map {
        try plan(segmentation, reformat, projection: $0)
      }
      #expect(Set(plans.map(\.contentIdentity)).count == 3)
      #expect(plans[0].masking.depth.sampleCount == 1 && plans[0].masking.depth.firstOffset == 0)
      #expect(plans[1].masking.depth == reformat.slab.depth && plans[1].masking.reduction == .any)
      #expect(plans[2].masking.depth == reformat.slab.depth && plans[2].masking.reduction == .all)
      let samplers = try plans.map { try RenderPlaneMaskingSampler(masking: $0.masking, grid: reformat.request.grid) }
      // Positive membership exists only on the middle of the three source planes.
      #expect(try samplers[0].appearance(column: 0, row: 0) != nil)
      #expect(try samplers[1].appearance(column: 0, row: 0) != nil)
      #expect(try samplers[2].appearance(column: 0, row: 0) == nil)
    }
  }

  @Test("source identity, patient space and convention all bind the plan before selection")
  func applicability() throws {
    let segmentation = try segments(source())
    let wrong = [
      (try source(tag: 9), MedicalSegmentationRefusal.sourceMismatch),
      (try source(space: 9), .coordinateSpaceMismatch),
      (try source(ras: true), .coordinateConventionMismatch),
    ]
    for (source, error) in wrong {
      #expect(throws: error) { try plan(segmentation, reformat(source)) }
    }
  }

  @Test("overlap style order changes appearance while canonical packed data is reused")
  func orderAndAssessment() throws {
    let source = try source(), segmentation = try segments(source, two: true)
    let reformat = try reformat(source)
    let appearances = try [appearance("segment.a", red: true), appearance("segment.b", red: false)]
    let first = try plan(segmentation, reformat, appearances: appearances)
    let second = try plan(segmentation, reformat, appearances: appearances.reversed())
    #expect(first.masking.selection.data.contentIdentity == second.masking.selection.data.contentIdentity)
    #expect(first.contentIdentity != second.contentIdentity)
    let sample = try RenderPlaneMaskingSampler(masking: first.masking, grid: reformat.request.grid)
    #expect(try sample.appearance(column: 0, row: 0) == appearances[1].color)
    #expect(first.assessments.map(\.assessedVoxelCount) == [1, 3])
    #expect(first.assessments.map(\.coversCompleteSource) == [false, true])
    #expect(try segmentation.segments[0].membership(atWorldPoint: .init(x: 0, y: 0, z: 0),
      reference: segmentation.reference) == .unassessed)
    let isolated = try plan(segmentation, reformat, appearances: [], isolated: .init("segment.a"))
    #expect(isolated.masking.selection.appearances.isEmpty)
    #expect(isolated.masking.selection.visibilityMaskIndex == 0 && !isolated.masking.selection.visibleOutsideMask)
  }

  @Test("empty, duplicate, unknown and over-budget selection refuses explicitly")
  func selectionAdmission() throws {
    let source = try source(), segmentation = try segments(source, two: true), reformat = try reformat(source)
    #expect(throws: MedicalSegmentationPlaneRefusal.emptySelection) { try plan(segmentation, reformat, appearances: []) }
    let first = try appearance("segment.a", red: true)
    #expect(throws: MedicalSegmentationPlaneRefusal.duplicateAppearance) {
      try plan(segmentation, reformat, appearances: [first, first])
    }
    #expect(throws: MedicalSegmentationPlaneRefusal.unknownSegment) {
      try plan(segmentation, reformat, appearances: [appearance("segment.missing", red: true)])
    }
    #expect(throws: MedicalSegmentationRefusal.segmentLimitExceeded) {
      try plan(segmentation, reformat, appearances: [first], isolated: .init("segment.b"), maximum: 1)
    }
    #expect(throws: MedicalSegmentationRefusal.invalidLimits) { try plan(segmentation, reformat, maximum: -1) }
    #expect(throws: (any Error).self) { try plan(segmentation, reformat, bytes: 0) }
    #expect(try plan(segmentation, reformat, maximum: 1, bytes: 1).masking.selection.data.packedByteCount == 1)
  }

  @Test("pre-cancelled planning never changes the admitted original membership or coverage")
  func cancellation() async throws {
    let source = try source(), segmentation = try segments(source), reformat = try reformat(source)
    let result = await Task {
      unsafe withUnsafeCurrentTask { unsafe $0?.cancel() }
      do { _ = try plan(segmentation, reformat); return false }
      catch is CancellationError { return true }
      catch { return false }
    }.value
    #expect(result && segmentation.segments[0].mask.selectedVoxelCount == 1)
    #expect(segmentation.segments[0].assessedVoxelCount == 1)
  }

  private func plan(_ segmentation: MedicalSegmentation, _ reformat: MedicalReformatPlan,
    projection: MedicalSegmentationPlaneProjection = .referencePlane,
    appearances: [MedicalSegmentAppearance]? = nil, isolated: MedicalSemanticIdentifier? = nil,
    maximum: Int = 2, bytes: Int = 2) throws -> MedicalSegmentationPlanePlan {
    try .init(segmentation: segmentation, reformat: reformat, projection: projection,
      appearances: appearances ?? [appearance("segment.a", red: true)], isolatedSegment: isolated,
      maximumSelectedSegments: maximum, maximumPackedBytes: bytes)
  }

  private func appearance(_ name: String, red: Bool) throws -> MedicalSegmentAppearance {
    try .init(identifier: .init(name), color: .init(red: red ? 1 : 0, green: 0, blue: red ? 0 : 1, opacity: 0.5))
  }

  private func segments(_ source: MedicalReformatSource, two: Bool = false) throws -> MedicalSegmentation {
    let mask = try BinaryVoxelMask(packedBits: .init(copying: [2], budget: .init(maximumBytes: 1)),
      geometry: source.field.volume.geometry, sourceIdentity: identity(8))
    let first = try MedicalBinarySegment(identifier: .init("segment.a"), reference: .init(source: source),
      source: source, mask: mask, coverage: .assessedVoxels(mask), provenanceIdentity: identity(10), maximumValidationBytes: 1)
    var segments = [first]
    if two {
      segments.append(try .init(identifier: .init("segment.b"), reference: .init(source: source), source: source,
        mask: mask, coverage: .completeSource, provenanceIdentity: identity(11), maximumValidationBytes: 0))
    }
    return try .init(source: source, segments: segments, maximumSegments: 2, maximumRetainedMaskBytes: 3)
  }

  private func reformat(_ source: MedicalReformatSource, mode: MedicalReformatMode = .maximumIntensity)
    throws -> MedicalReformatPlan {
    let prescription = try MedicalPlanePrescription.radiological(.axial, firstCenter: .init(x: 0, y: 0, z: 1),
      columns: 1, rows: 1, columnSpacingMM: 1, rowSpacingMM: 1,
      coordinateSpaceIdentity: source.coordinateSpaceIdentity, convention: source.convention)
    return try .init(source: source, prescription: prescription,
      slab: .init(mode: mode, thicknessMM: 2, maximumSampleSpacingMM: 1, maximumSamples: 3), interpolation: .linear)
  }

  private func identity(_ tag: UInt8) throws -> VoxeliaOpaqueIdentity {
    try .init(domain: .init("voxelia.test.medical-plane-segmentation.v1"), canonicalPayload: [tag])
  }

  private func source(tag: UInt8 = 1, space: UInt8 = 2, ras: Bool = false) throws -> MedicalReformatSource {
    let dimensions = try VolumeDimensions(x: 1, y: 1, z: 3)
    let volume = try NativeScalarVolume(storage: .init(copying: [10, 20, 30], budget: .init(maximumBytes: 3)),
      layout: .init(dimensions: dimensions, encoding: .unsignedInteger8, components: [.scalar]),
      byteOrder: .littleEndian, significantBits: .fullWidth(for: .unsignedInteger8), calibration: .identity,
      polarity: .lowValuesDark, geometry: .init(dimensions: dimensions, origin: .init(x: 0, y: 0, z: 0),
        xDirection: .init(x: 1, y: 0, z: 0), yDirection: .init(x: 0, y: 1, z: 0), zDirection: .init(x: 0, y: 0, z: 1),
        spacing: .init(x: 1, y: 1, z: 1)), sourceIdentity: identity(tag))
    let domain = try ScalarValueDomainDescriptor(identity: .init(opaqueIdentity: identity(3)), unit: nil, provenance: nil)
    return try .init(field: .init(sourceVolume: volume), coordinateSpaceIdentity: identity(space),
      convention: ras ? .rightAnteriorSuperior : .leftPosteriorSuperior,
      valuePipeline: .init(inputDomain: domain, outputDomain: domain, transform: .identity))
  }
}
